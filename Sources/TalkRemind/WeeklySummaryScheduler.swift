import Foundation
import UserNotifications
import TalkRemindCore

/// F-STAT-3: a weekly local notification with the same "getippt vs.
/// diktiert" numbers as the stats popover — for someone who never thinks
/// to open the popover, this is the only way the app's effect becomes
/// visible on a longer horizon than "today."
///
/// Hard constraint discovered by actually running this, not by reading
/// docs: `UNUserNotificationCenter.current()` doesn't just behave oddly
/// for an unsigned `swift run` executable with no real .app bundle — it
/// throws `NSInternalInconsistencyException` ("bundleProxyForCurrentProcess
/// is nil") and crashes the whole process the moment it's touched. There
/// is no graceful degradation available from Apple's side here.
///
/// So this class checks `Bundle.main.bundleIdentifier` before going
/// anywhere near UserNotifications, and disables itself entirely (with a
/// clear log line) when running unbundled. A signed, bundled build
/// (bauplan Etappe 6) has a real bundle identifier and this starts
/// working without any code change.
final class WeeklySummaryScheduler {
    private let database: TalkRemindDatabase?
    private var timer: Timer?
    private let hasRealAppBundle = Bundle.main.bundleIdentifier != nil

    init(database: TalkRemindDatabase?) {
        self.database = database
    }

    func start() {
        guard hasRealAppBundle else {
            TLog.warning(.stats, "weekly summary notifications disabled — no real app bundle (Bundle.main.bundleIdentifier is nil). This is expected for an unsigned `swift run` build; a packaged .app fixes it.")
            return
        }
        requestAuthorizationIfNeeded()
        scheduleNextCheck()
    }

    private func requestAuthorizationIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                TLog.error(.stats, "notification authorization request failed", fields: ["error": String(describing: error)])
            } else {
                TLog.info(.stats, "notification authorization", fields: ["granted": String(granted)])
            }
        }
    }

    /// Checks once a day whether a week has passed since the last summary
    /// (stored in Preferences), rather than trying to hit an exact
    /// wall-clock schedule — simpler, and the difference between "Monday
    /// 9am" and "sometime Monday" doesn't matter for this feature.
    private func scheduleNextCheck() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            self?.checkAndSendIfDue()
        }
        checkAndSendIfDue()
    }

    private func checkAndSendIfDue() {
        guard hasRealAppBundle else { return }
        let now = Date()
        let last = Preferences.lastWeeklySummaryAt
        guard now.timeIntervalSince(last) >= 7 * 86400 else { return }
        guard let database else { return }

        let totals = database.weeklyTotals(now: now)
        let content = UNMutableNotificationContent()
        content.title = "Deine Woche mit TalkRemind"
        if let share = totals.dictationShare {
            content.body = "Diese Woche: \(totals.typedWords) getippte, \(totals.dictatedWords) diktierte Wörter (\(Int(share * 100))% Diktat-Anteil)."
        } else {
            content.body = "Noch nicht genug Daten für einen Diktat-Anteil — TalkRemind sammelt weiter."
        }
        content.sound = .default

        let request = UNNotificationRequest(identifier: "weekly-summary-\(now.timeIntervalSince1970)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                TLog.error(.stats, "weekly summary notification failed to send", fields: ["error": String(describing: error)])
            } else {
                TLog.notice(.stats, "weekly summary notification sent")
            }
        }
        Preferences.lastWeeklySummaryAt = now
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
