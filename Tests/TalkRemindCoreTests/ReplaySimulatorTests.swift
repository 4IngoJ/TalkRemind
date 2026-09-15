import XCTest
@testable import TalkRemindCore

final class ReplaySimulatorTests: XCTestCase {
    func run(bundleID: String, start: Date, chars: Int, durationSeconds: TimeInterval = 6) -> TypingRun {
        TypingRun(bundleID: bundleID, startedAt: start, lastCharAt: start.addingTimeInterval(durationSeconds), charCount: chars, state: .ended)
    }

    func testEmptyRunsProduceEmptyResult() {
        let result = ReplaySimulator.replay(runs: [], settings: .default)
        XCTAssertEqual(result, .empty)
    }

    func testSingleQualifyingRunProducesOneNudge() {
        let start = Date()
        let runs = [run(bundleID: "com.example.App", start: start, chars: 250)]
        let result = ReplaySimulator.replay(runs: runs, settings: .default)
        XCTAssertEqual(result.totalNudges, 1)
        XCTAssertEqual(result.byApp, [.init(bundleID: "com.example.App", count: 1)])
    }

    func testBelowThresholdRunProducesNoNudge() {
        let start = Date()
        let runs = [run(bundleID: "com.example.App", start: start, chars: 50)]
        let result = ReplaySimulator.replay(runs: runs, settings: .default)
        XCTAssertEqual(result.totalNudges, 0)
    }

    func testFrequencyCapAppliesAcrossReplayedRuns() {
        let start = Date()
        // Two qualifying runs 2 minutes apart — well under the 10-minute default gap.
        let runs = [
            run(bundleID: "com.example.App", start: start, chars: 250),
            run(bundleID: "com.example.App", start: start.addingTimeInterval(120), chars: 250)
        ]
        let result = ReplaySimulator.replay(runs: runs, settings: .default)
        XCTAssertEqual(result.totalNudges, 1, "the second run should be suppressed by the minimum gap")
    }

    func testFrequencyCapDoesNotApplyAfterGapElapses() {
        let start = Date()
        let runs = [
            run(bundleID: "com.example.App", start: start, chars: 250),
            run(bundleID: "com.example.App", start: start.addingTimeInterval(700), chars: 250) // >10 min later
        ]
        let result = ReplaySimulator.replay(runs: runs, settings: .default)
        XCTAssertEqual(result.totalNudges, 2)
    }

    func testExemptAppNeverCountsRegardlessOfCharCount() {
        let start = Date()
        let runs = [run(bundleID: "com.apple.Terminal", start: start, chars: 5000)]
        let result = ReplaySimulator.replay(runs: runs, settings: .default)
        XCTAssertEqual(result.totalNudges, 0)
    }

    func testBreakdownByAppSortedDescending() {
        let start = Date()
        var runs: [TypingRun] = []
        // 3 Mail runs 700s apart clear the 600s global min-gap each time,
        // but the third hits F-BLK-7's "max 2 per app per hour" cap — so
        // only 2 of the 3 Mail attempts should actually fire.
        for i in 0..<3 {
            runs.append(run(bundleID: "com.example.Mail", start: start.addingTimeInterval(Double(i) * 700), chars: 250))
        }
        runs.append(run(bundleID: "com.example.Slack", start: start.addingTimeInterval(3000), chars: 250))

        let result = ReplaySimulator.replay(runs: runs, settings: .default)
        XCTAssertEqual(result.totalNudges, 3)
        XCTAssertEqual(result.byApp.first?.bundleID, "com.example.Mail")
        XCTAssertEqual(result.byApp.first?.count, 2)
    }

    func testPerAppHourlyCapAppliesDuringReplay() {
        let start = Date()
        // 3 Mail runs, each clearing the global min-gap, all within one hour.
        var runs: [TypingRun] = []
        for i in 0..<3 {
            runs.append(run(bundleID: "com.example.Mail", start: start.addingTimeInterval(Double(i) * 700), chars: 250))
        }
        let result = ReplaySimulator.replay(runs: runs, settings: .default)
        XCTAssertEqual(result.totalNudges, 2, "third Mail run within the same hour should be capped by F-BLK-7")
    }

    func testStricterSettingsProduceMoreNudgesThanRelaxedOnSameData() {
        let start = Date()
        var runs: [TypingRun] = []
        for i in 0..<10 {
            // Spaced 4 minutes apart, 150 chars each — clears "strict" (60) and "vigilant" (120)
            // thresholds but not "normal" (200) or "relaxed" (400).
            runs.append(run(bundleID: "com.example.App", start: start.addingTimeInterval(Double(i) * 240), chars: 150, durationSeconds: 5))
        }

        var strict = Settings.default
        strict.sensitivity = SensitivityPreset.strict.defaults!

        var relaxed = Settings.default
        relaxed.sensitivity = SensitivityPreset.relaxed.defaults!

        let strictResult = ReplaySimulator.replay(runs: runs, settings: strict)
        let relaxedResult = ReplaySimulator.replay(runs: runs, settings: relaxed)

        XCTAssertGreaterThan(strictResult.totalNudges, relaxedResult.totalNudges)
        XCTAssertEqual(relaxedResult.totalNudges, 0, "150 chars never clears the 400-char relaxed threshold")
    }

    func testDictationCooldownSuppressesFollowingRun() {
        let start = Date()
        let runs = [
            run(bundleID: "com.example.App", start: start.addingTimeInterval(60), chars: 250)
        ]
        let dictationEvents: [String: [Date]] = ["com.example.App": [start]] // dictation happened just before the run
        let result = ReplaySimulator.replay(runs: runs, settings: .default, dictationEventsByBundleID: dictationEvents)
        XCTAssertEqual(result.totalNudges, 0, "run started only 60s after a dictation event should be inside the 10-minute cooldown")
    }

    func testDaysSpannedCountsCalendarDaysInclusive() {
        let start = Date()
        let runs = [
            run(bundleID: "com.example.App", start: start, chars: 250),
            run(bundleID: "com.example.App", start: start.addingTimeInterval(2 * 86400), chars: 250)
        ]
        let result = ReplaySimulator.replay(runs: runs, settings: .default)
        XCTAssertEqual(result.daysSpanned, 3)
    }
}
