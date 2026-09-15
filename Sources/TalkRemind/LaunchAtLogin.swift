import Foundation
import ServiceManagement
import TalkRemindCore

/// V2: start at login. Not modeled as a `Settings` field — `SMAppService`
/// is itself the source of truth (the user can also toggle this from
/// System Settings → General → Login Items, outside the app entirely), so
/// storing a mirrored bool risks it drifting from reality. Every call here
/// just asks the system directly.
///
/// Requires a real, signed app bundle to actually take effect — under
/// `swift run` (no bundle identifier) `SMAppService.mainApp` throws, which
/// is caught and logged rather than crashing, exactly like the
/// `WeeklySummaryScheduler` bundle guard.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns `true` when the app is running as a real bundle and this
    /// feature is therefore usable at all — the Settings window checks
    /// this to decide whether to show the toggle as available or as a
    /// disabled row explaining why not.
    static var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        guard isAvailable else {
            TLog.warning(.app, "Start bei Anmeldung not available — no real app bundle (Bundle.main.bundleIdentifier is nil)")
            return false
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            TLog.notice(.app, "launch at login changed", fields: ["enabled": String(enabled)])
            return true
        } catch {
            TLog.error(.app, "failed to change launch-at-login state", fields: ["error": String(describing: error)])
            return false
        }
    }
}
