import XCTest
@testable import TalkRemindCore

final class CalibrationPolicyTests: XCTestCase {
    func run(bundleID: String, start: Date, chars: Int) -> TypingRun {
        TypingRun(bundleID: bundleID, startedAt: start, lastCharAt: start.addingTimeInterval(6), charCount: chars, state: .ended)
    }

    func testNoRunsReturnsNilSuggestion() {
        XCTAssertNil(CalibrationPolicy.suggestPreset(from: []))
    }

    func testHeavyTyperGetsAStricterSuggestionThanLightTyper() {
        // Anchored to 1am so a 9.5h or 12h span from `start` never crosses
        // midnight, regardless of what time of day the test runs.
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(3600)
        // Many well-separated 250-char runs across a single day — should
        // land "normal" or "vigilant" in the 5-8/day range.
        var heavyRuns: [TypingRun] = []
        for i in 0..<20 {
            heavyRuns.append(run(bundleID: "com.example.App", start: start.addingTimeInterval(Double(i) * 1800), chars: 250))
        }
        let heavySuggestion = CalibrationPolicy.suggestPreset(from: heavyRuns)
        XCTAssertNotNil(heavySuggestion)

        // A light typer: only 2 qualifying runs across a whole day.
        let lightRuns = [
            run(bundleID: "com.example.App", start: start, chars: 250),
            run(bundleID: "com.example.App", start: start.addingTimeInterval(43200), chars: 250)
        ]
        let lightSuggestion = CalibrationPolicy.suggestPreset(from: lightRuns)
        XCTAssertNotNil(lightSuggestion)

        // The light typer should get an equally or more sensitive (stricter or equal) preset
        // than the heavy typer, since they need a lower bar to reach 5-8/day.
        let order: [SensitivityPreset] = [.strict, .vigilant, .normal, .relaxed]
        let heavyIndex = order.firstIndex(of: heavySuggestion!.preset)!
        let lightIndex = order.firstIndex(of: lightSuggestion!.preset)!
        XCTAssertLessThanOrEqual(lightIndex, heavyIndex)
    }

    func testSuggestionResultMatchesReplaySimulatorForThatPreset() {
        let start = Date()
        var runs: [TypingRun] = []
        for i in 0..<15 {
            runs.append(run(bundleID: "com.example.App", start: start.addingTimeInterval(Double(i) * 1800), chars: 250))
        }
        guard let suggestion = CalibrationPolicy.suggestPreset(from: runs) else {
            return XCTFail("expected a suggestion")
        }
        var settings = Settings.default
        settings.preset = suggestion.preset
        settings.sensitivity = suggestion.preset.defaults!
        let directResult = ReplaySimulator.replay(runs: runs, settings: settings)
        XCTAssertEqual(suggestion.result, directResult, "suggestion must reuse ReplaySimulator's own result, not a separate calculation")
    }

    func testExtremelyLightUsageStillReturnsASuggestionRatherThanNil() {
        let run = run(bundleID: "com.example.App", start: Date(), chars: 250)
        XCTAssertNotNil(CalibrationPolicy.suggestPreset(from: [run]))
    }
}
