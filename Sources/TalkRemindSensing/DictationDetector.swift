import Foundation
import TalkRemindCore

/// Fuses the three detection tiers from erkennungsdynamik.md §3 into a
/// single `DictationEvent` stream. This is the piece Etappe 1 exists to
/// validate — its output populates `docs/detection-matrix.md`.
public final class DictationDetector {
    private let catalog: DictationAppsCatalog
    private let audioProbe: AudioProbe
    private var averageWordLength: Double = 5.7 // F-DICT-3 default; refined from speed_samples over time
    /// V13 bootstrap constant for estimating words from a Tier-3 mic-open
    /// duration when no Tier-1 char-count jump coincides with it. ~140 wpm,
    /// the same literature default the onboarding success message uses.
    /// Replaced in effect once real "dictated" speed_samples accumulate —
    /// this only ever seeds the very first samples.
    private let assumedSpeakingWordsPerSecond = 2.3

    /// Tracks which known dictation apps are currently holding audio input,
    /// so Tier 3 can report onset/offset rather than a noisy poll result.
    private var activeAudioDictationApps: Set<String> = []
    /// Onset timestamp per app currently holding audio input, so Tier 3
    /// can report a real observed duration at offset (V13).
    private var audioOnsetAt: [String: Date] = [:]

    public var onDictationDetected: ((DictationEvent) -> Void)?

    public init(catalog: DictationAppsCatalog, audioProbe: AudioProbe = AudioProbe()) {
        self.catalog = catalog
        self.audioProbe = audioProbe
    }

    /// Call on the CharCountProbe cadence (bauplan §3.2: 500ms active / 2s idle).
    /// Tier 1: a character-count jump with no corresponding human keystrokes.
    public func evaluateCharCountJump(targetBundleID: String, jumpSize: Int, now: Date) {
        guard jumpSize > 25 else { return }
        let words = max(1, Int(Double(jumpSize) / averageWordLength))
        let event = DictationEvent(
            at: now,
            targetBundleID: targetBundleID,
            sourceApp: "unknown", // Tier 1 can't identify which dictation app — only that a paste-like jump occurred
            estimatedWords: words,
            tier: .tier1CharCountJump,
            confidence: 0.95
        )
        TLog.notice(.dictation, "tier-1 char-count jump detected", fields: [
            "targetBundleID": targetBundleID, "jumpSize": String(jumpSize), "estimatedWords": String(words)
        ])
        onDictationDetected?(event)
    }

    /// Tier 2: a synthetic Cmd+V whose originating PID resolves to a known
    /// dictation app's bundle ID.
    public func evaluateSyntheticPaste(targetBundleID: String, injectingPID: Int32, resolvedBundleID: String?, now: Date) {
        guard let sourceBundleID = resolvedBundleID, catalog.isKnownDictationApp(sourceBundleID) else { return }
        let event = DictationEvent(
            at: now,
            targetBundleID: targetBundleID,
            sourceApp: sourceBundleID,
            estimatedWords: 0, // unknown without a char-count baseline; refined by caller if available
            tier: .tier2SyntheticPaste,
            confidence: 0.75
        )
        TLog.notice(.dictation, "tier-2 synthetic paste detected", fields: [
            "targetBundleID": targetBundleID, "sourceApp": sourceBundleID
        ])
        onDictationDetected?(event)
    }

    /// Tier 3: poll CoreAudio for input-holding processes and diff against
    /// the previous poll to find onset. Call on a 1s cadence during an
    /// active run, 5s otherwise (bauplan §3.3).
    public func pollAudioOccupancy(targetBundleID: String, now: Date) {
        let inputProcesses = audioProbe.currentInputProcesses()
        if !inputProcesses.isEmpty {
            TLog.debug(.audio, "processes currently holding audio input", fields: [
                "apps": inputProcesses.compactMap(\.bundleID).joined(separator: ",")
            ])
        }
        let runningInputApps = Set(inputProcesses.compactMap { $0.bundleID })
        let knownDictationApps = runningInputApps.filter { catalog.isKnownDictationApp($0) }

        let newlyStarted = knownDictationApps.subtracting(activeAudioDictationApps)
        for app in newlyStarted {
            TLog.info(.audio, "dictation app began holding audio input", fields: ["app": app])
            audioOnsetAt[app] = now
        }

        let newlyStopped = activeAudioDictationApps.subtracting(knownDictationApps)
        for app in newlyStopped {
            let duration = audioOnsetAt[app].map { now.timeIntervalSince($0) } ?? 0
            audioOnsetAt[app] = nil
            // V13: a Tier-1 char-count jump gives an exact word count; if
            // none fired for this app in this same window, fall back to
            // the duration-based estimate. Either way the observed
            // duration travels with the event so RunCoordinator can log a
            // real (words, seconds) speed sample instead of a words-only guess.
            let words = max(1, Int((duration * assumedSpeakingWordsPerSecond).rounded()))
            TLog.notice(.dictation, "tier-3 mic-occupancy dictation event (offset)", fields: [
                "targetBundleID": targetBundleID, "sourceApp": app, "durationSeconds": String(format: "%.1f", duration), "estimatedWords": String(words)
            ])
            let event = DictationEvent(
                at: now,
                targetBundleID: targetBundleID,
                sourceApp: app,
                estimatedWords: words,
                tier: .tier3MicOccupancy,
                confidence: 0.4,
                durationSeconds: duration
            )
            onDictationDetected?(event)
        }

        activeAudioDictationApps = knownDictationApps
    }

    public func updateAverageWordLength(_ length: Double) {
        guard length > 1 && length < 20 else { return } // sanity bound against bad samples
        averageWordLength = length
    }
}
