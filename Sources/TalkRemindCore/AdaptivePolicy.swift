import Foundation

/// F-ADP: the learning layer that sits above TriggerEvaluator. It doesn't
/// decide whether to nudge — TriggerEvaluator already did that — it decides
/// how the *history* should evolve in response to what happened, which in
/// turn feeds back into the next TriggerEvaluator call via `frequencyDamped`
/// and `todayDictationShare`.
public enum AdaptivePolicy {

    /// F-ADP-1: three ignored nudges in a row (no dictation within 60s of
    /// each) halve the frequency; three followed in a row restore it.
    public static func updateHabituation(history: inout NudgeHistory, nudgeFollowed: Bool) {
        if nudgeFollowed {
            history.consecutiveFollowed += 1
            history.consecutiveIgnored = 0
            if history.consecutiveFollowed >= 3 {
                history.frequencyDamped = false
                history.consecutiveFollowed = 0
            }
        } else {
            history.consecutiveIgnored += 1
            history.consecutiveFollowed = 0
            if history.consecutiveIgnored >= 3 {
                history.frequencyDamped = true
                history.consecutiveIgnored = 0
            }
        }
    }

    /// F-ADP-3: after 5 consecutive ignored nudges in the *same* app,
    /// suggest exemption. Pure suggestion — caller decides whether to
    /// surface it to the user; never applied automatically.
    public static func shouldSuggestExemption(recentNudgesForApp: [NudgeRecord]) -> Bool {
        guard recentNudgesForApp.count >= 5 else { return false }
        let lastFive = recentNudgesForApp.suffix(5)
        return lastFive.allSatisfy { $0.followed == false }
    }

    /// F-ADP-2: whether today's dictation share already meets the target,
    /// in which case style should be clamped to `.subtle` (this mirrors
    /// the clamp already applied inside TriggerEvaluator.evaluate, exposed
    /// separately so UI can show "we're going quiet because you hit your goal").
    public static func isTargetMet(history: NudgeHistory, settings: Settings) -> Bool {
        guard let share = history.todayDictationShare else { return false }
        return share >= settings.targetDictationShare
    }
}
