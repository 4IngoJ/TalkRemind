import Foundation

/// F-SET-3: replays `TriggerEvaluator` unchanged over stored `typing_runs`
/// rows so a settings change shows its real consequence before it's
/// applied — "31 Hinweise in 7 Tagen, Ø 4,4/Tag, davon Mail 12, Slack 9"
/// (erkennungsdynamik.md §5.3).
///
/// Deliberately reuses `TriggerEvaluator.evaluate` rather than a parallel
/// implementation — bauplan §4 is explicit that vorhersage and Wirklichkeit
/// must never drift apart, and Abnahmekriterium 8 requires the two to agree
/// within 10%. The only thing this simulator does differently from live
/// operation is that it doesn't have a real rolling `NudgeHistory` — it
/// reconstructs one incrementally as it walks the runs in order, so
/// frequency caps and cooldowns still apply exactly as they would live.
public enum ReplaySimulator {

    public struct AppBreakdown: Equatable {
        public let bundleID: String
        public let count: Int
    }

    public struct Result: Equatable {
        public let totalNudges: Int
        public let daysSpanned: Int
        public let perDayAverage: Double
        public let byApp: [AppBreakdown]

        public static let empty = Result(totalNudges: 0, daysSpanned: 0, perDayAverage: 0, byApp: [])
    }

    /// - Parameters:
    ///   - runs: stored `typing_runs`, must be sorted by `startedAt` ascending
    ///     (TalkRemindDatabase.recentTypingRuns already returns them that way).
    ///   - settings: the candidate settings to evaluate — NOT necessarily
    ///     the currently active ones; this is what makes it a simulator.
    ///   - dictationEventsByBundleID: known dictation onsets, used to seed
    ///     cooldowns exactly as they'd apply live. Optional — omitting it
    ///     just means cooldowns won't suppress any simulated run, which is
    ///     an acceptable simplification since the settings UI cares about
    ///     "how many nudges would this be," not exact cooldown timing.
    public static func replay(
        runs: [TypingRun],
        settings: Settings,
        dictationEventsByBundleID: [String: [Date]] = [:]
    ) -> Result {
        guard !runs.isEmpty else { return .empty }

        var history = NudgeHistory()
        var lastDictationCursor: [String: Int] = [:] // bundleID -> next index to consider in dictationEventsByBundleID

        for run in runs {
            // Advance the dictation cursor for this app to just before the run's start,
            // so `history.lastDictationAt` reflects "as of this point in time," not the future.
            if let events = dictationEventsByBundleID[run.bundleID] {
                var idx = lastDictationCursor[run.bundleID] ?? 0
                while idx < events.count && events[idx] <= run.startedAt {
                    history.lastDictationAt[run.bundleID] = events[idx]
                    idx += 1
                }
                lastDictationCursor[run.bundleID] = idx
            }

            let context = Context(
                bundleID: run.bundleID,
                fieldKind: run.fieldKind,
                isExemptApp: settings.exemptBundleIDs.contains(run.bundleID)
            )

            // The stored run's `lastCharAt` IS "now" for evaluation purposes —
            // this is a historical replay, not a live recency check, so we
            // pass it directly rather than the wall-clock `Date()`.
            let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: settings, now: run.lastCharAt)

            if case .nudge(let style, _) = decision {
                let record = NudgeRecord(at: run.lastCharAt, bundleID: run.bundleID, style: style)
                history.recentNudges.append(record)
            }
        }

        let calendar = Calendar.current
        let firstDay = calendar.startOfDay(for: runs.first!.startedAt)
        let lastDay = calendar.startOfDay(for: runs.last!.lastCharAt)
        let daySpan = max(1, (calendar.dateComponents([.day], from: firstDay, to: lastDay).day ?? 0) + 1)

        let byAppCounts = Dictionary(grouping: history.recentNudges, by: \.bundleID).mapValues(\.count)
        let byApp = byAppCounts.map { AppBreakdown(bundleID: $0.key, count: $0.value) }.sorted { $0.count > $1.count }

        return Result(
            totalNudges: history.recentNudges.count,
            daysSpanned: daySpan,
            perDayAverage: Double(history.recentNudges.count) / Double(daySpan),
            byApp: byApp
        )
    }
}
