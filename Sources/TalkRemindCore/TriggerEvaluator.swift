import Foundation

/// Pure decision function: given a run, its context, the rolling history
/// and current settings, decide whether to nudge and in what style — or
/// stay silent and say why.
///
/// No system calls, no Date(), no side effects. This is what the Rückspiel-
/// Simulator (bauplan §4) replays unchanged over stored `typing_runs` rows,
/// so it must never drift from what actually runs live.
public enum TriggerEvaluator {

    /// F-BLK: checked in this exact order; the first match wins and is the
    /// reported reason. F-TRG: the positive trigger conditions checked
    /// after all blocks clear.
    public static func evaluate(
        run: TypingRun,
        context: Context,
        history: NudgeHistory,
        settings: Settings,
        now: Date
    ) -> TriggerDecision {

        // F-BLK-1
        if settings.globallyPaused || settings.quietHoursActive {
            return .silent(reason: .globallyPausedOrQuietHours)
        }
        // F-BLK-2 — hard, no setting overrides this.
        if context.secureInputActive {
            return .silent(reason: .secureInput)
        }
        // F-BLK-3
        if context.isExemptApp || settings.exemptBundleIDs.contains(context.bundleID) {
            return .silent(reason: .exemptApp)
        }
        // F-BLK-4a — dictation cooldown
        if let lastDictation = history.lastDictationAt[context.bundleID] {
            let cooldown = TimeInterval(settings.dictationCooldownMinutes * 60)
            if now.timeIntervalSince(lastDictation) < cooldown {
                return .silent(reason: .dictationCooldown)
            }
        }
        // F-BLK-4b — correction window (F-DICT-5)
        if run.isCorrectionAfterPaste {
            return .silent(reason: .correctionWindow)
        }
        if let lastPaste = history.lastPasteAt[context.bundleID],
           run.startedAt.timeIntervalSince(lastPaste) < settings.correctionWindowSeconds,
           run.startedAt >= lastPaste {
            return .silent(reason: .correctionWindow)
        }
        // F-BLK-5
        if context.microphoneHeldByConferenceApp || context.presentationOrScreenShareActive {
            return .silent(reason: .conferenceOrPresentation)
        }
        // F-BLK-6
        if context.systemMuted && settings.muteWhenSystemMuted {
            return .silent(reason: .systemMutedAndQuiet)
        }

        // F-TRG-4 — a run can trigger at most once.
        if run.nudgeShownInThisRun {
            return .silent(reason: .alreadyNudgedInRun)
        }

        // F-TRG-1.3 — must be "live", not a retroactive nudge after the fact.
        let recency = now.timeIntervalSince(run.lastCharAt)
        if recency > settings.lastCharRecencySeconds {
            return .silent(reason: .notRecentEnough)
        }

        // F-TRG-3 — single-line fields need double the threshold.
        let effectiveThreshold = run.fieldKind == .field
            ? settings.sensitivity.charThreshold * 2
            : settings.sensitivity.charThreshold

        let meetsMainTrigger = run.charCount >= effectiveThreshold && run.duration >= settings.sensitivity.minDuration

        guard meetsMainTrigger else {
            return .silent(reason: .belowThreshold)
        }

        // F-BLK-7 — frequency caps, checked only once we know we'd otherwise fire.
        if let capReason = checkFrequencyCaps(context: context, history: history, settings: settings, now: now) {
            return .silent(reason: capReason)
        }

        // F-BLK-8 — habituation damping halves effective frequency; modeled
        // here as an additional minimum-gap multiplier already folded into
        // checkFrequencyCaps via `history.frequencyDamped`.

        // F-BLK-9 — target already met: still nudge, but caller must clamp
        // the style to `.subtle` (F-ADP-2). We signal that via style choice.
        if let share = history.todayDictationShare, share >= settings.targetDictationShare {
            return .nudge(style: .subtle, forcedBySlowWriter: false)
        }

        return .nudge(style: settings.style, forcedBySlowWriter: false)
    }

    /// F-TRG-2: the slow-writer trigger, evaluated independently of the
    /// main run-based trigger. Callers run this on a 5-minute rolling
    /// window of accumulated human characters per app.
    public static func evaluateSlowWriter(
        accumulatedChars: Int,
        accumulatedActiveSeconds: TimeInterval,
        context: Context,
        history: NudgeHistory,
        settings: Settings,
        lastSlowWriterNudgeAt: Date?,
        now: Date
    ) -> TriggerDecision {
        if settings.globallyPaused || settings.quietHoursActive {
            return .silent(reason: .globallyPausedOrQuietHours)
        }
        if context.secureInputActive {
            return .silent(reason: .secureInput)
        }
        if context.isExemptApp || settings.exemptBundleIDs.contains(context.bundleID) {
            return .silent(reason: .exemptApp)
        }
        if context.microphoneHeldByConferenceApp || context.presentationOrScreenShareActive {
            return .silent(reason: .conferenceOrPresentation)
        }
        if context.systemMuted && settings.muteWhenSystemMuted {
            return .silent(reason: .systemMutedAndQuiet)
        }
        // At most once per app per hour (F-TRG-2).
        if let last = lastSlowWriterNudgeAt, now.timeIntervalSince(last) < 3600 {
            return .silent(reason: .frequencyCap)
        }
        guard accumulatedActiveSeconds >= settings.sensitivity.slowWriterDuration, accumulatedChars >= 60 else {
            return .silent(reason: .belowThreshold)
        }
        // Always `.subtle`, regardless of configured style — see erkennungsdynamik §4.2.
        return .nudge(style: .subtle, forcedBySlowWriter: true)
    }

    private static func checkFrequencyCaps(
        context: Context,
        history: NudgeHistory,
        settings: Settings,
        now: Date
    ) -> BlockReason? {
        let effectiveGapMinutes = history.frequencyDamped
            ? settings.sensitivity.minGapMinutes * 2
            : settings.sensitivity.minGapMinutes
        let minGap = TimeInterval(effectiveGapMinutes * 60)

        if let mostRecent = history.recentNudges.map(\.at).max(),
           now.timeIntervalSince(mostRecent) < minGap {
            return .frequencyCap
        }

        let todayStart = Calendar.current.startOfDay(for: now)
        let todayCount = history.recentNudges.filter { $0.at >= todayStart }.count
        if todayCount >= settings.sensitivity.dailyCap {
            return .frequencyCap
        }

        let hourAgo = now.addingTimeInterval(-3600)
        let perAppCount = history.recentNudges.filter { $0.bundleID == context.bundleID && $0.at >= hourAgo }.count
        if perAppCount >= 2 {
            return .frequencyCap
        }

        return nil
    }
}
