import Foundation
import TalkRemindCore

/// Fuses the three detection tiers from erkennungsdynamik.md §3 into a
/// single `DictationEvent` stream. This is the piece Etappe 1 exists to
/// validate — its output populates `docs/detection-matrix.md`.
public final class DictationDetector {
    private let catalog: DictationAppsCatalog
    private let audioProbe: AudioProbe
    private var averageWordLength: Double = 5.7 // F-DICT-3 default; refined from speed_samples over time

    /// Tracks which known dictation apps are currently holding audio input,
    /// so Tier 3 can report onset/offset rather than a noisy poll result.
    private var activeAudioDictationApps: Set<String> = []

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
        }

        let newlyStopped = activeAudioDictationApps.subtracting(knownDictationApps)
        for app in newlyStopped {
            TLog.notice(.dictation, "tier-3 mic-occupancy dictation event (offset)", fields: [
                "targetBundleID": targetBundleID, "sourceApp": app
            ])
            let event = DictationEvent(
                at: now,
                targetBundleID: targetBundleID,
                sourceApp: app,
                estimatedWords: 0, // no reliable duration-based estimate wired up yet — see docs/PROGRESS.md
                tier: .tier3MicOccupancy,
                confidence: 0.4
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
