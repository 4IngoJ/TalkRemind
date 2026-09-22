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

        // F-BLK-1 (V7: pausedUntil replaces the old plain bool)
        if let pausedUntil = settings.pausedUntil, now < pausedUntil {
            return .silent(reason: .paused)
        }
        if settings.quietHours.isActive(at: now) {
            return .silent(reason: .quietHours)
        }
        // V5 — per-app snooze ("in dieser App heute/nie mehr").
        if let snoozedUntil = settings.snoozedUntil[context.bundleID], now < snoozedUntil {
            return .silent(reason: .appSnoozed)
        }
        // F-BLK-2 — hard, no setting overrides this.
        if context.secureInputActive {
            return .silent(reason: .secureInput)
        }
        // F-BLK-3
        if context.isExemptApp || settings.exemptBundleIDs.contains(context.bundleID) {
            return .silent(reason: .exemptApp)
        }
        // V15 — per-app override can fully disable a nudge for this app.
        let override = settings.override(for: context.bundleID)
        if override?.disabled == true {
            return .silent(reason: .appDisabledByOverride)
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

        // V15 — an app override can swap in a different sensitivity preset.
        let effectiveSensitivity = override?.preset?.defaults ?? settings.sensitivity

        // F-TRG-3 — single-line fields need double the threshold.
        var effectiveThreshold = Double(effectiveSensitivity.charThreshold)
        if run.fieldKind == .field {
            effectiveThreshold *= 2
        }
        // V11 — AI-chat prompts get a lower bar than everything else,
        // applied after the single-line doubling so a one-line prompt box
        // still benefits from it.
        if context.isAIChatContext {
            effectiveThreshold *= settings.aiChatThresholdMultiplier
        }

        let meetsMainTrigger = Double(run.charCount) >= effectiveThreshold && run.duration >= effectiveSensitivity.minDuration

        guard meetsMainTrigger else {
            return .silent(reason: .belowThreshold)
        }

        // F-BLK-7 — frequency caps, checked only once we know we'd otherwise fire.
        if let capReason = checkFrequencyCaps(context: context, history: history, settings: settings, sensitivity: effectiveSensitivity, now: now) {
            return .silent(reason: capReason)
        }

        // F-BLK-8 — habituation damping halves effective frequency; modeled
        // here as an additional minimum-gap multiplier already folded into
        // checkFrequencyCaps via `history.frequencyDamped`.

        // V15 — an app override can swap in a different style.
        let effectiveStyle = override?.style ?? settings.style

        // F-BLK-9 — target already met: still nudge, but caller must clamp
        // the style to `.subtle` (F-ADP-2). We signal that via style choice.
        if let share = history.todayDictationShare, share >= settings.targetDictationShare {
            return .nudge(style: .subtle, forcedBySlowWriter: false)
        }

        return .nudge(style: effectiveStyle, forcedBySlowWriter: false)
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
        if let pausedUntil = settings.pausedUntil, now < pausedUntil {
            return .silent(reason: .paused)
        }
        if settings.quietHours.isActive(at: now) {
            return .silent(reason: .quietHours)
        }
        if let snoozedUntil = settings.snoozedUntil[context.bundleID], now < snoozedUntil {
            return .silent(reason: .appSnoozed)
        }
        if context.secureInputActive {
            return .silent(reason: .secureInput)
        }
        if context.isExemptApp || settings.exemptBundleIDs.contains(context.bundleID) {
            return .silent(reason: .exemptApp)
        }
        if settings.override(for: context.bundleID)?.disabled == true {
            return .silent(reason: .appDisabledByOverride)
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
        sensitivity: SensitivitySettings,
        now: Date
    ) -> BlockReason? {
        let effectiveGapMinutes = history.frequencyDamped
            ? sensitivity.minGapMinutes * 2
            : sensitivity.minGapMinutes
        let minGap = TimeInterval(effectiveGapMinutes * 60)

        if let mostRecent = history.recentNudges.map(\.at).max(),
           now.timeIntervalSince(mostRecent) < minGap {
            return .frequencyCap
        }

        let todayStart = Calendar.current.startOfDay(for: now)
        let todayCount = history.recentNudges.filter { $0.at >= todayStart }.count
        if todayCount >= sensitivity.dailyCap {
            return .frequencyCap
        }

        let hourAgo = now.addingTimeInterval(-3600)
        let perAppCount = history.recentNudges.filter { $0.bundleID == context.bundleID && $0.at >= hourAgo }.count
        if perAppCount >= sensitivity.maxNudgesPerAppPerHour {
            return .frequencyCap
        }

        return nil
    }
}
