import Foundation

/// F-ONB-4: after the first 24h of silent observation, suggest the
/// sensitivity preset that would have produced roughly 5–8 nudges/day on
/// the user's actual behavior — "der Rastpunkt, der bei ihrem tatsächlichen
/// Verhalten etwa 5 bis 8 Hinweise am Tag ergibt, mit sichtbarer Rechnung."
///
/// Reuses `ReplaySimulator` (which itself reuses `TriggerEvaluator`) rather
/// than inventing a separate estimate — same rationale as the simulator
/// itself: one source of truth for "what would this setting have done."
public enum CalibrationPolicy {
    public struct Suggestion {
        public let preset: SensitivityPreset
        public let result: ReplaySimulator.Result
    }

    static let targetRange: ClosedRange<Double> = 5.0...8.0

    /// Tries presets from strict to relaxed and picks the first whose
    /// per-day average falls inside the target range. If none land inside
    /// the range, picks whichever preset's average is closest to it —
    /// erring toward the calmer side when two are equally close, per
    /// PRD principle 1 ("falscher Hinweis ist schlimmer als kein Hinweis").
    public static func suggestPreset(from runs: [TypingRun], baseSettings: Settings = .default) -> Suggestion? {
        guard !runs.isEmpty else { return nil }

        let candidates: [SensitivityPreset] = [.strict, .vigilant, .normal, .relaxed]
        var results: [(SensitivityPreset, ReplaySimulator.Result)] = []

        for preset in candidates {
            var settings = baseSettings
            settings.preset = preset
            settings.sensitivity = preset.defaults!
            let result = ReplaySimulator.replay(runs: runs, settings: settings)
            results.append((preset, result))
        }

        if let inRange = results.first(where: { targetRange.contains($0.1.perDayAverage) }) {
            return Suggestion(preset: inRange.0, result: inRange.1)
        }

        // None land in range — pick the closest, preferring the calmer
        // (higher-index / more relaxed) preset on a tie.
        let midpoint = (targetRange.lowerBound + targetRange.upperBound) / 2
        let closest = results.min { a, b in
            let da = abs(a.1.perDayAverage - midpoint)
            let db = abs(b.1.perDayAverage - midpoint)
            if da == db { return candidates.firstIndex(of: a.0)! > candidates.firstIndex(of: b.0)! }
            return da < db
        }
        guard let closest else { return nil }
        return Suggestion(preset: closest.0, result: closest.1)
    }
}
