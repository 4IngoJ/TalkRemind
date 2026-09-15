import XCTest
@testable import TalkRemindCore

final class TypingRunMachineTests: XCTestCase {
    let bundleID = "com.example.TestApp"

    func makeKeystroke(kind: KeystrokeKind, at: Date, source: KeystrokeSource = .human) -> ClassifiedKeystroke {
        ClassifiedKeystroke(at: at, bundleID: bundleID, kind: kind, source: source)
    }

    func testFirstCharacterStartsARun() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        let output = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        guard case .started(let run) = output else { return XCTFail("expected .started, got \(output)") }
        XCTAssertEqual(run.charCount, 1)
        XCTAssertEqual(run.state, .active)
    }

    func testSubsequentCharactersUpdateSameRun() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        let output = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0.addingTimeInterval(0.2))))
        guard case .updated(let run) = output else { return XCTFail("expected .updated, got \(output)") }
        XCTAssertEqual(run.charCount, 2)
    }

    func testInjectedKeystrokesNeverStartOrExtendARun() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let output = machine.handle(.keystroke(makeKeystroke(kind: .character, at: Date(), source: .injected)))
        XCTAssertEqual(output, .none)
        XCTAssertNil(machine.currentRun)
    }

    func testNavigationAndModifierKeysDoNotCount() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        _ = machine.handle(.keystroke(makeKeystroke(kind: .navigation, at: t0.addingTimeInterval(0.1))))
        _ = machine.handle(.keystroke(makeKeystroke(kind: .modifierCombo, at: t0.addingTimeInterval(0.2))))
        XCTAssertEqual(machine.currentRun?.charCount, 1)
    }

    func testDeletionDoesNotCountButResetsPauseTimer() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        // Simulate 2.9s idle, then a deletion — should reset the pause clock, not end the run.
        let deletionTime = t0.addingTimeInterval(2.9)
        let output = machine.handle(.keystroke(makeKeystroke(kind: .deletion, at: deletionTime)))
        guard case .updated(let run) = output else { return XCTFail("expected .updated after deletion, got \(output)") }
        XCTAssertEqual(run.charCount, 1) // deletion itself doesn't count
        XCTAssertEqual(run.state, .active)
    }

    func testPauseToleranceTransitionsToPausedNotEnded() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        let output = machine.handle(.tick(at: t0.addingTimeInterval(3.1)))
        guard case .updated(let run) = output else { return XCTFail("expected .updated (paused), got \(output)") }
        XCTAssertEqual(run.state, .paused)
    }

    func testAbandonWindowEndsThePausedRun() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        _ = machine.handle(.tick(at: t0.addingTimeInterval(3.1))) // -> paused
        let output = machine.handle(.tick(at: t0.addingTimeInterval(8.1))) // -> ended (8s since last char)
        guard case .ended = output else { return XCTFail("expected .ended, got \(output)") }
        XCTAssertNil(machine.currentRun)
    }

    func testResumingWithinPauseWindowKeepsTheRunAlive() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        _ = machine.handle(.tick(at: t0.addingTimeInterval(3.5))) // -> paused
        let output = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0.addingTimeInterval(4.0))))
        guard case .updated(let run) = output else { return XCTFail("expected .updated, got \(output)") }
        XCTAssertEqual(run.charCount, 2)
        XCTAssertEqual(run.state, .active)
    }

    func testAppSwitchEndsTheRun() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        let output = machine.handle(.focusChanged(bundleID: "com.other.App", fieldKind: .unknown, at: t0.addingTimeInterval(0.5)))
        guard case .ended = output else { return XCTFail("expected .ended, got \(output)") }
    }

    func testCharCountJumpEndsTheRun() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        let output = machine.handle(.charCountJump(bundleID: bundleID, at: t0.addingTimeInterval(0.3)))
        guard case .ended = output else { return XCTFail("expected .ended, got \(output)") }
    }

    func testFieldKindUpdateWithoutAppSwitchDoesNotEndRun() {
        let machine = TypingRunMachine(bundleID: bundleID, pauseTolerance: 3, abandonWindow: 8)
        let t0 = Date()
        _ = machine.handle(.keystroke(makeKeystroke(kind: .character, at: t0)))
        let output = machine.handle(.focusChanged(bundleID: bundleID, fieldKind: .area, at: t0.addingTimeInterval(0.1)))
        guard case .updated(let run) = output else { return XCTFail("expected .updated, got \(output)") }
        XCTAssertEqual(run.fieldKind, .area)
    }
}
