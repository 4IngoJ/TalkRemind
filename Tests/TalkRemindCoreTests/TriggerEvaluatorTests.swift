import XCTest
@testable import TalkRemindCore

final class TriggerEvaluatorTests: XCTestCase {
    let bundleID = "com.example.TestApp"

    func makeRun(charCount: Int, startedAt: Date, lastCharAt: Date, fieldKind: FieldKind = .area, nudged: Bool = false, correction: Bool = false) -> TypingRun {
        TypingRun(bundleID: bundleID, startedAt: startedAt, lastCharAt: lastCharAt, charCount: charCount,
                  fieldKind: fieldKind, state: .active, nudgeShownInThisRun: nudged, isCorrectionAfterPaste: correction)
    }

    // MARK: F-BLK order and hard rules

    func testSecureInputBlocksEvenWhenEverythingElseWouldTrigger() {
        let now = Date()
        let run = makeRun(charCount: 999, startedAt: now.addingTimeInterval(-30), lastCharAt: now)
        let context = Context(bundleID: bundleID, secureInputActive: true)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .secureInput))
    }

    func testExemptAppBlocksRegardlessOfCharCount() {
        let now = Date()
        let run = makeRun(charCount: 999, startedAt: now.addingTimeInterval(-30), lastCharAt: now)
        let context = Context(bundleID: "com.apple.Terminal")
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .exemptApp))
    }

    func testGloballyPausedBlocksFirst() {
        let now = Date()
        let run = makeRun(charCount: 999, startedAt: now.addingTimeInterval(-30), lastCharAt: now)
        var settings = Settings.default
        settings.pausedUntil = now.addingTimeInterval(3600)
        let context = Context(bundleID: bundleID, secureInputActive: true) // even with secure input, paused wins as first check
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .silent(reason: .paused))
    }

    // MARK: F-TRG main trigger

    func testBelowThresholdStaysSilent() {
        let now = Date()
        let run = makeRun(charCount: 50, startedAt: now.addingTimeInterval(-10), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .belowThreshold))
    }

    func testMeetingThresholdAndDurationTriggersNudge() {
        let now = Date()
        let run = makeRun(charCount: 200, startedAt: now.addingTimeInterval(-6), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    func testMeetsCharThresholdButNotDurationStaysBelow() {
        let now = Date()
        // 200 chars in 2s — meets char threshold but not the 5s min duration.
        let run = makeRun(charCount: 200, startedAt: now.addingTimeInterval(-2), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .belowThreshold))
    }

    func testNotRecentEnoughBlocksRetroactiveNudge() {
        let now = Date()
        // Run finished 5 seconds ago (lastCharAt in the past) — too stale per F-TRG-1.3.
        let run = makeRun(charCount: 200, startedAt: now.addingTimeInterval(-10), lastCharAt: now.addingTimeInterval(-5))
        let context = Context(bundleID: bundleID)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .notRecentEnough))
    }

    func testSingleLineFieldDoublesThreshold() {
        let now = Date()
        // 250 chars clears the normal 200 threshold but not the doubled 400 for single-line fields.
        let run = makeRun(charCount: 250, startedAt: now.addingTimeInterval(-6), lastCharAt: now, fieldKind: .field)
        let context = Context(bundleID: bundleID, fieldKind: .field)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .belowThreshold))
    }

    func testAlreadyNudgedInRunBlocksASecondNudge() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now, nudged: true)
        let context = Context(bundleID: bundleID)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .alreadyNudgedInRun))
    }

    // MARK: F-DICT cooldown / correction window

    func testDictationCooldownBlocksNudge() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        var history = NudgeHistory()
        history.lastDictationAt[bundleID] = now.addingTimeInterval(-60) // 1 minute ago, cooldown is 10 min
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .dictationCooldown))
    }

    func testDictationCooldownExpiresAfterConfiguredMinutes() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        var history = NudgeHistory()
        history.lastDictationAt[bundleID] = now.addingTimeInterval(-601) // just past 10 minutes
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: .default, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    func testCorrectionAfterPasteFlagBlocksNudge() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now, correction: true)
        let context = Context(bundleID: bundleID)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .correctionWindow))
    }

    // MARK: F-BLK-5/6 meetings and mute

    func testConferenceAppHoldingMicBlocksNudge() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID, microphoneHeldByConferenceApp: true)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .conferenceOrPresentation))
    }

    func testSystemMutedBlocksWhenSettingEnabled() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID, systemMuted: true)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .systemMutedAndQuiet))
    }

    func testSystemMutedDoesNotBlockWhenSettingDisabled() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID, systemMuted: true)
        var settings = Settings.default
        settings.muteWhenSystemMuted = false
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    // MARK: F-BLK-7 frequency caps

    func testMinimumGapBlocksASecondNudgeTooSoon() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        var history = NudgeHistory()
        history.recentNudges = [NudgeRecord(at: now.addingTimeInterval(-60), bundleID: bundleID, style: .notable)] // 1 min ago, gap is 10 min
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .frequencyCap))
    }

    func testDailyCapBlocksFurtherNudges() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        var history = NudgeHistory()
        let todayStart = Calendar.current.startOfDay(for: now)
        history.recentNudges = (0..<8).map { i in
            NudgeRecord(at: todayStart.addingTimeInterval(TimeInterval(i) * 1800), bundleID: "com.other.App\(i)", style: .notable)
        }
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .frequencyCap))
    }

    func testPerAppHourlyCapBlocksThirdNudgeInSameApp() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        var history = NudgeHistory()
        history.recentNudges = [
            NudgeRecord(at: now.addingTimeInterval(-1800), bundleID: bundleID, style: .notable),
            NudgeRecord(at: now.addingTimeInterval(-900), bundleID: bundleID, style: .notable)
        ]
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .frequencyCap))
    }

    func testHabituationDampingDoublesTheMinimumGap() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        var history = NudgeHistory()
        history.frequencyDamped = true
        // 15 minutes ago clears the normal 10-min gap but not the damped 20-min gap.
        history.recentNudges = [NudgeRecord(at: now.addingTimeInterval(-900), bundleID: bundleID, style: .notable)]
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .frequencyCap))
    }

    // MARK: F-BLK-9 target met -> clamp to subtle

    func testTargetMetClampsStyleToSubtle() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        let context = Context(bundleID: bundleID)
        var history = NudgeHistory()
        history.todayDictationShare = 0.75 // above default target of 0.6
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: .default, now: now)
        XCTAssertEqual(decision, .nudge(style: .subtle, forcedBySlowWriter: false))
    }

    // MARK: F-TRG-2 slow writer

    func testSlowWriterTriggersSubtleRegardlessOfConfiguredStyle() {
        let now = Date()
        let context = Context(bundleID: bundleID)
        var settings = Settings.default
        settings.style = .screenBlock // even with a loud configured style...
        let decision = TriggerEvaluator.evaluateSlowWriter(
            accumulatedChars: 100, accumulatedActiveSeconds: 130,
            context: context, history: NudgeHistory(), settings: settings,
            lastSlowWriterNudgeAt: nil, now: now
        )
        XCTAssertEqual(decision, .nudge(style: .subtle, forcedBySlowWriter: true)) // ...slow-writer trigger is always subtle
    }

    func testSlowWriterRespectsOncePerAppPerHour() {
        let now = Date()
        let context = Context(bundleID: bundleID)
        let decision = TriggerEvaluator.evaluateSlowWriter(
            accumulatedChars: 100, accumulatedActiveSeconds: 130,
            context: context, history: NudgeHistory(), settings: .default,
            lastSlowWriterNudgeAt: now.addingTimeInterval(-1800), now: now
        )
        XCTAssertEqual(decision, .silent(reason: .frequencyCap))
    }

    func testSlowWriterBelowCharFloorStaysSilent() {
        let now = Date()
        let context = Context(bundleID: bundleID)
        let decision = TriggerEvaluator.evaluateSlowWriter(
            accumulatedChars: 40, accumulatedActiveSeconds: 130, // duration OK but chars < 60
            context: context, history: NudgeHistory(), settings: .default,
            lastSlowWriterNudgeAt: nil, now: now
        )
        XCTAssertEqual(decision, .silent(reason: .belowThreshold))
    }

    // MARK: V3 quiet hours

    func testQuietHoursBlocksDuringTheWindow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(bySettingHour: 23, minute: 0, second: 0, of: Date())!
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.quietHours = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60) // wraps midnight
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .silent(reason: .quietHours))
    }

    func testQuietHoursDoesNotBlockOutsideTheWindow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.quietHours = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    func testDisabledQuietHoursNeverBlock() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(bySettingHour: 23, minute: 0, second: 0, of: Date())!
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.quietHours = QuietHours(enabled: false, startMinute: 22 * 60, endMinute: 7 * 60)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    // MARK: V5 per-app snooze

    func testAppSnoozedUntilFutureBlocksNudge() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.snoozedUntil[bundleID] = now.addingTimeInterval(1800)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .silent(reason: .appSnoozed))
    }

    func testAppSnoozeExpiresAfterItsDate() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.snoozedUntil[bundleID] = now.addingTimeInterval(-1)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    func testAppSnoozeDoesNotAffectOtherApps() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.snoozedUntil["com.other.App"] = now.addingTimeInterval(1800)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    // MARK: V11 AI-chat threshold

    func testAIChatContextLowersTheThreshold() {
        let now = Date()
        // 120 chars fails the normal 200 threshold but clears 200*0.5=100.
        let run = makeRun(charCount: 120, startedAt: now.addingTimeInterval(-6), lastCharAt: now)
        let context = Context(bundleID: bundleID, isAIChatContext: true)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    func testNonAIChatContextKeepsTheNormalThreshold() {
        let now = Date()
        let run = makeRun(charCount: 120, startedAt: now.addingTimeInterval(-6), lastCharAt: now)
        let context = Context(bundleID: bundleID, isAIChatContext: false)
        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: NudgeHistory(), settings: .default, now: now)
        XCTAssertEqual(decision, .silent(reason: .belowThreshold))
    }

    // MARK: V15 per-app overrides

    func testPerAppOverrideCanDisableAnAppEntirely() {
        let now = Date()
        let run = makeRun(charCount: 999, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.perAppOverrides[bundleID] = AppOverride(disabled: true)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .silent(reason: .appDisabledByOverride))
    }

    func testPerAppOverrideCanSwapTheStyle() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.style = .notable
        settings.perAppOverrides[bundleID] = AppOverride(style: .subtle)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .nudge(style: .subtle, forcedBySlowWriter: false))
    }

    func testPerAppOverrideCanSwapTheSensitivityPreset() {
        let now = Date()
        // 80 chars fails the global "normal" threshold (200) but clears "strict" (60).
        let run = makeRun(charCount: 80, startedAt: now.addingTimeInterval(-4), lastCharAt: now)
        var settings = Settings.default
        settings.perAppOverrides[bundleID] = AppOverride(preset: .strict)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }

    func testOverrideForOtherAppDoesNotAffectThisOne() {
        let now = Date()
        let run = makeRun(charCount: 500, startedAt: now.addingTimeInterval(-20), lastCharAt: now)
        var settings = Settings.default
        settings.perAppOverrides["com.other.App"] = AppOverride(disabled: true)
        let decision = TriggerEvaluator.evaluate(run: run, context: Context(bundleID: bundleID), history: NudgeHistory(), settings: settings, now: now)
        XCTAssertEqual(decision, .nudge(style: .notable, forcedBySlowWriter: false))
    }
}
