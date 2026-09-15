import Foundation

/// Events the state machine consumes. Everything here is metadata only —
/// no keycode, no character, no text ever appears in these cases.
public enum RunInput {
    case keystroke(ClassifiedKeystroke)
    case charCountJump(bundleID: String, at: Date) // F-CNT-3: paste detected
    case focusChanged(bundleID: String, fieldKind: FieldKind, at: Date)
    case tick(at: Date) // periodic clock tick so pause/abandon timers can fire without new input
}

public enum RunOutput: Equatable {
    case started(TypingRun)
    case updated(TypingRun)
    case ended(TypingRun)
    case none

    public static func == (lhs: RunOutput, rhs: RunOutput) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none): return true
        case (.started(let a), .started(let b)): return a.id == b.id
        case (.updated(let a), .updated(let b)): return a.id == b.id && a.charCount == b.charCount
        case (.ended(let a), .ended(let b)): return a.id == b.id
        default: return false
        }
    }
}

/// Direct implementation of the state diagram in erkennungsdynamik.md §2.4:
/// Ruhe → Aktiv → Pause → Ruhe, with early exits to Ruhe on context change
/// or detected paste, and a terminal Ausgelöst state consumed externally.
///
/// One machine instance runs per (bundleID) — the caller is expected to
/// keep a dictionary of machines keyed by frontmost app, since a run in
/// Slack and a run in Mail are unrelated.
public final class TypingRunMachine {
    private let bundleID: String
    private let pauseTolerance: TimeInterval
    private let abandonWindow: TimeInterval
    private var run: TypingRun?

    public init(bundleID: String, pauseTolerance: TimeInterval, abandonWindow: TimeInterval) {
        self.bundleID = bundleID
        self.pauseTolerance = pauseTolerance
        self.abandonWindow = abandonWindow
    }

    /// Feed one input, get back what happened. Callers should log every
    /// non-`.none` output via `TLog` at `.debug` — that trail is what makes
    /// the whole detection pipeline diagnosable after the fact.
    public func handle(_ input: RunInput) -> RunOutput {
        switch input {
        case .keystroke(let ks):
            return handleKeystroke(ks)
        case .charCountJump(let bundleID, let at):
            guard bundleID == self.bundleID, let current = run, current.state != .ended else { return .none }
            let ended = endRun(current, at: at)
            return .ended(ended)
        case .focusChanged(let newBundleID, let fieldKind, let at):
            return handleFocusChanged(newBundleID: newBundleID, fieldKind: fieldKind, at: at)
        case .tick(let at):
            return handleTick(at: at)
        }
    }

    private func handleKeystroke(_ ks: ClassifiedKeystroke) -> RunOutput {
        guard ks.source == .human else { return .none } // F-KEY-3: injected never starts/extends a run
        guard ks.bundleID == bundleID else { return .none }

        switch ks.kind {
        case .character:
            if var current = run, current.state == .active || current.state == .paused {
                current.charCount += 1
                current.lastCharAt = ks.at
                current.state = .active
                run = current
                return .updated(current)
            } else {
                let newRun = TypingRun(bundleID: bundleID, startedAt: ks.at, lastCharAt: ks.at, charCount: 1, state: .active)
                run = newRun
                return .started(newRun)
            }
        case .deletion:
            // F-KEY-5: resets the pause timer but doesn't count. Only meaningful
            // if a run is already active.
            if var current = run, current.state == .active || current.state == .paused {
                current.lastCharAt = ks.at
                current.state = .active
                run = current
                return .updated(current)
            }
            return .none
        case .navigation, .modifierCombo, .autorepeat:
            return .none
        }
    }

    private func handleFocusChanged(newBundleID: String, fieldKind: FieldKind, at: Date) -> RunOutput {
        guard var current = run, current.state != .ended else {
            return .none
        }
        if newBundleID != bundleID {
            // F-RUN-3: app switch ends the run outright.
            let ended = endRun(current, at: at)
            return .ended(ended)
        }
        // Same app, field kind may have changed (e.g. moved from search to body).
        current.fieldKind = fieldKind
        run = current
        return .updated(current)
    }

    private func handleTick(at: Date) -> RunOutput {
        guard var current = run, current.state != .ended else { return .none }
        let sinceLast = at.timeIntervalSince(current.lastCharAt)

        if current.state == .active && sinceLast > pauseTolerance {
            current.state = .paused
            run = current
            return .updated(current)
        }

        if current.state == .paused && sinceLast > abandonWindow {
            let ended = endRun(current, at: at)
            return .ended(ended)
        }

        return .none
    }

    private func endRun(_ run: TypingRun, at: Date) -> TypingRun {
        var ended = run
        ended.state = .ended
        self.run = nil
        return ended
    }

    /// Current run, if any — read-only peek for the TriggerEvaluator.
    public var currentRun: TypingRun? { run }

    /// Marks the current run as having shown a nudge (F-TRG-4: at most one
    /// nudge per run).
    public func markNudgeShown() {
        run?.nudgeShownInThisRun = true
    }

    /// Marks the current run as a post-paste correction (F-DICT-5).
    public func markAsCorrection() {
        run?.isCorrectionAfterPaste = true
    }
}
