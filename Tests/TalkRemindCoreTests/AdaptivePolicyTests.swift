import XCTest
@testable import TalkRemindCore

final class AdaptivePolicyTests: XCTestCase {
    func testThreeIgnoredInARowDampensFrequency() {
        var history = NudgeHistory()
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: false)
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: false)
        XCTAssertFalse(history.frequencyDamped)
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: false)
        XCTAssertTrue(history.frequencyDamped)
        XCTAssertEqual(history.consecutiveIgnored, 0) // counter resets after tripping
    }

    func testThreeFollowedInARowRestoresFrequency() {
        var history = NudgeHistory(frequencyDamped: true)
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: true)
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: true)
        XCTAssertTrue(history.frequencyDamped)
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: true)
        XCTAssertFalse(history.frequencyDamped)
    }

    func testFollowedResetsIgnoredStreak() {
        var history = NudgeHistory()
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: false)
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: false)
        AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: true)
        XCTAssertEqual(history.consecutiveIgnored, 0)
        XCTAssertFalse(history.frequencyDamped)
    }

    func testSuggestExemptionAfterFiveConsecutiveIgnoredInSameApp() {
        let now = Date()
        let records = (0..<5).map { i in
            NudgeRecord(at: now.addingTimeInterval(TimeInterval(i) * 600), bundleID: "com.example.App", style: .notable, followed: false)
        }
        XCTAssertTrue(AdaptivePolicy.shouldSuggestExemption(recentNudgesForApp: records))
    }

    func testNoSuggestionIfOneOfTheLastFiveWasFollowed() {
        let now = Date()
        var records = (0..<5).map { i in
            NudgeRecord(at: now.addingTimeInterval(TimeInterval(i) * 600), bundleID: "com.example.App", style: .notable, followed: false)
        }
        records[2].followed = true
        XCTAssertFalse(AdaptivePolicy.shouldSuggestExemption(recentNudgesForApp: records))
    }

    func testNoSuggestionWithFewerThanFiveRecords() {
        let records = [NudgeRecord(at: Date(), bundleID: "com.example.App", style: .notable, followed: false)]
        XCTAssertFalse(AdaptivePolicy.shouldSuggestExemption(recentNudgesForApp: records))
    }

    func testTargetMetTrue() {
        var history = NudgeHistory()
        history.todayDictationShare = 0.7
        XCTAssertTrue(AdaptivePolicy.isTargetMet(history: history, settings: .default))
    }

    func testTargetMetFalseWhenNoDataYet() {
        let history = NudgeHistory()
        XCTAssertFalse(AdaptivePolicy.isTargetMet(history: history, settings: .default))
    }
}
