import Foundation
import TalkRemindCore

/// Thin UserDefaults wrapper for the handful of values that need to
/// persist across launches but aren't part of the shared database:
/// onboarding completion, the chosen dictation app, and first-launch time
/// (for the F-ONB-4 calibration window). Deliberately not in
/// TalkRemindCore — this is App-layer plumbing, not decision logic.
enum Preferences {
    private static let defaults = UserDefaults.standard

    private enum Keys {
        static let onboardingCompleted = "onboardingCompleted"
        static let chosenDictationAppBundleID = "chosenDictationAppBundleID"
        static let chosenDictationAppHotkeyHint = "chosenDictationAppHotkeyHint"
        static let chosenStyle = "chosenStyle"
        static let firstLaunchDate = "firstLaunchDate"
        static let calibrationSuggestionShown = "calibrationSuggestionShown"
        static let lastWeeklySummaryAt = "lastWeeklySummaryAt"
        static let language = "language"
        static let menuBarIconStyle = "menuBarIconStyle"
        static let developerMode = "developerMode"
        static let cloudSyncEnabled = "cloudSyncEnabled"
        static let settingsModifiedAt = "settingsModifiedAt"
        static let lastCloudSyncAt = "lastCloudSyncAt"
    }

    static var language: AppLanguage {
        get { AppLanguage(rawValue: defaults.string(forKey: Keys.language) ?? "") ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Keys.language) }
    }

    /// Shows Settings › Developer. Never set by the app itself — enabled per
    /// machine with `defaults write com.talkremind.app developerMode -bool true`.
    static var isDeveloperModeEnabled: Bool { defaults.bool(forKey: Keys.developerMode) }

    /// Per Mac, off by default — iCloud sync is opt-in.
    static var isCloudSyncEnabled: Bool {
        get { defaults.bool(forKey: Keys.cloudSyncEnabled) }
        set { defaults.set(newValue, forKey: Keys.cloudSyncEnabled) }
    }

    /// When this Mac's synced settings last changed — the newer side wins
    /// when two Macs' settings meet in iCloud.
    static var settingsModifiedAt: Date {
        get { defaults.object(forKey: Keys.settingsModifiedAt) as? Date ?? .distantPast }
        set { defaults.set(newValue, forKey: Keys.settingsModifiedAt) }
    }

    static var lastCloudSyncAt: Date? {
        get { defaults.object(forKey: Keys.lastCloudSyncAt) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastCloudSyncAt) }
    }

    static var menuBarIconStyle: MenuBarIconStyle {
        get { MenuBarIconStyle(rawValue: defaults.string(forKey: Keys.menuBarIconStyle) ?? "") ?? .donut }
        set { defaults.set(newValue.rawValue, forKey: Keys.menuBarIconStyle) }
    }

    static var onboardingCompleted: Bool {
        get { defaults.bool(forKey: Keys.onboardingCompleted) }
        set { defaults.set(newValue, forKey: Keys.onboardingCompleted) }
    }

    static var chosenDictationAppBundleID: String? {
        get { defaults.string(forKey: Keys.chosenDictationAppBundleID) }
        set { defaults.set(newValue, forKey: Keys.chosenDictationAppBundleID) }
    }

    static var chosenDictationAppHotkeyHint: String {
        get { defaults.string(forKey: Keys.chosenDictationAppHotkeyHint) ?? L10n.t(.dictationAppGenericFallback) }
        set { defaults.set(newValue, forKey: Keys.chosenDictationAppHotkeyHint) }
    }

    static var chosenStyle: NudgeStyle {
        get { NudgeStyle(rawValue: defaults.string(forKey: Keys.chosenStyle) ?? "") ?? .notable }
        set { defaults.set(newValue.rawValue, forKey: Keys.chosenStyle) }
    }

    /// F-ONB-4: recorded on first launch, never overwritten afterward.
    /// Returns the date the 24h calibration window started.
    static var firstLaunchDate: Date {
        if let stored = defaults.object(forKey: Keys.firstLaunchDate) as? Date {
            return stored
        }
        let now = Date()
        defaults.set(now, forKey: Keys.firstLaunchDate)
        return now
    }

    static var calibrationEndsAt: Date {
        firstLaunchDate.addingTimeInterval(24 * 3600)
    }

    static var calibrationSuggestionShown: Bool {
        get { defaults.bool(forKey: Keys.calibrationSuggestionShown) }
        set { defaults.set(newValue, forKey: Keys.calibrationSuggestionShown) }
    }

    /// F-STAT-3: defaults to "now" on first read so the very first summary
    /// fires 7 days after install, not immediately.
    static var lastWeeklySummaryAt: Date {
        get {
            if let stored = defaults.object(forKey: Keys.lastWeeklySummaryAt) as? Date { return stored }
            let now = Date()
            defaults.set(now, forKey: Keys.lastWeeklySummaryAt)
            return now
        }
        set { defaults.set(newValue, forKey: Keys.lastWeeklySummaryAt) }
    }
}
