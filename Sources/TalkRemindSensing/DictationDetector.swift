import Foundation
import TalkRemindCore

/// Fuses Tier 2 (synthetic paste) and Tier 3 (mic occupancy) from
/// erkennungsdynamik.md §3 into a single `DictationEvent` stream. Tier 1
/// (character-count jump) was removed: it couldn't distinguish real
/// dictation from a focus/field switch, a text-expansion snippet, or a
/// manual paste — all three produce the identical signal (characters
/// appear without matching keystrokes), and it doesn't observe the
/// microphone or a resolvable paste source. Confirmed live: a single
/// Outlook focus change once logged as an 854-word "dictation" that never
/// happened. Tier 3 alone correctly caught real dictation in later
/// testing, so Tier 1 stayed off rather than getting further false-positive
/// guards bolted onto it.
public final class DictationDetector {
    private let catalog: DictationAppsCatalog
    private let audioProbe: AudioProbe
    /// V13 bootstrap constant for estimating words from a Tier-3 mic-open
    /// duration. ~140 wpm, the same literature default the onboarding
    /// success message uses. Replaced in effect once real "dictated"
    /// speed_samples accumulate — this only ever seeds the very first
    /// samples.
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
            // V13: estimated from mic-open duration × assumed speaking
            // rate. The duration travels with the event so RunCoordinator
            // can log a real (words, seconds) speed sample instead of a
            // words-only guess.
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
}
