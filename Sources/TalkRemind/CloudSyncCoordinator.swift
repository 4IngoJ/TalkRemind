import AppKit
import CloudKit
import Security
import TalkRemindCore

/// Opt-in iCloud sync for people with several Macs: settings through the
/// iCloud key-value store, statistics through CloudKit (`CloudDataSync`).
/// Never touches CloudKit unless the running build is signed with the
/// iCloud entitlements — `CKContainer` traps without them, and builds
/// without a provisioning profile (see `docs/icloud-sync.md`) don't have
/// them. Main-thread only.
final class CloudSyncCoordinator {
    enum Status: Equatable {
        case unavailableInBuild, off, checkingAccount, noAccount, active(lastSync: Date?), failed(String)
    }

    static let containerIdentifier = "iCloud.com.talkremind.app"
    /// `CloudDataSync` (an actor) reports back through these instead of
    /// holding a reference to this main-thread object.
    private static let activityNotification = Notification.Name("TalkRemindCloudSyncActivity")
    private static let remoteEraseNotification = Notification.Name("TalkRemindCloudSyncRemoteErase")
    private static let errorKey = "error"
    private static let fetchInterval: TimeInterval = 300

    /// Both entitlements are present only when the app was signed with the
    /// iCloud provisioning profile.
    static let isSupportedByBuild: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let containers = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil) as? [String]
        let kvStore = SecTaskCopyValueForEntitlement(task, "com.apple.developer.ubiquity-kvstore-identifier" as CFString, nil) as? String
        return containers?.contains(containerIdentifier) == true && kvStore != nil
    }()

    private(set) var status: Status {
        didSet { if status != oldValue { onStatusChange?() } }
    }
    /// Set by whoever shows `status` (the Settings window).
    var onStatusChange: (() -> Void)?

    private let settingsSync: SettingsCloudSync
    private let onRemoteDataErase: () -> Void
    private var database: TalkRemindDatabase?
    private var dataSync: CloudDataSync?
    private var fetchTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var syncObservers: [NSObjectProtocol] = []

    init(
        currentSettings: @escaping () -> Settings,
        applySettings: @escaping (Settings) -> Void,
        onPreferencesChanged: @escaping () -> Void,
        onRemoteDataErase: @escaping () -> Void
    ) {
        self.settingsSync = SettingsCloudSync(currentSettings: currentSettings, applySettings: applySettings, onPreferencesChanged: onPreferencesChanged)
        self.onRemoteDataErase = onRemoteDataErase
        self.status = !Self.isSupportedByBuild ? .unavailableInBuild : (Preferences.isCloudSyncEnabled ? .checkingAccount : .off)
    }

    var isEnabled: Bool { Self.isSupportedByBuild && Preferences.isCloudSyncEnabled }

    /// Called at launch; the database arrives later via `setDatabase`.
    func startIfEnabled() {
        guard isEnabled else { return }
        start(isFirstEnable: false)
    }

    /// The statistics database only exists once sensing has started.
    func setDatabase(_ database: TalkRemindDatabase?) {
        self.database = database
        if isEnabled { startDataSync(uploadExisting: false) }
    }

    func setEnabled(_ enabled: Bool) {
        guard Self.isSupportedByBuild, enabled != Preferences.isCloudSyncEnabled else { return }
        Preferences.isCloudSyncEnabled = enabled
        TLog.notice(.sync, "iCloud sync toggled", fields: ["enabled": String(enabled)])
        if enabled {
            start(isFirstEnable: true)
        } else {
            stop()
        }
    }

    func syncNow() {
        guard isEnabled else { return }
        settingsSync.synchronize()
        guard let dataSync else { return }
        Task { await dataSync.syncNow() }
    }

    /// Local settings changed (Settings window, language, menu bar icon).
    func settingsDidChange() {
        guard isEnabled else { return }
        settingsSync.localDidChange()
    }

    /// "Alle Daten löschen": with sync on, the cloud copy (and so every
    /// other Mac's copy) goes too, otherwise the rows would come back.
    func eraseAllData() {
        database?.eraseAllData()
        guard isEnabled, let dataSync else { return }
        Task { await dataSync.eraseEverywhere() }
    }

    var statusText: String {
        switch status {
        case .unavailableInBuild: return L10n.t(.syncStatusUnavailable)
        case .off: return L10n.t(.syncStatusOff)
        case .checkingAccount: return L10n.t(.syncStatusChecking)
        case .noAccount: return L10n.t(.syncStatusNoAccount)
        case .active(let lastSync):
            guard let lastSync else { return L10n.t(.syncStatusActive) }
            let formatter = DateFormatter()
            formatter.locale = L10n.current.locale
            formatter.dateStyle = Calendar.current.isDateInToday(lastSync) ? .none : .short
            formatter.timeStyle = .short
            return String(format: L10n.t(.syncStatusLastFormat), formatter.string(from: lastSync))
        case .failed(let message): return String(format: L10n.t(.syncStatusErrorFormat), message)
        }
    }

    // MARK: - Private

    private func start(isFirstEnable: Bool) {
        status = .checkingAccount
        CKContainer(identifier: Self.containerIdentifier).accountStatus { [weak self] accountStatus, error in
            DispatchQueue.main.async {
                guard let self, self.isEnabled else { return }
                guard accountStatus == .available else {
                    TLog.warning(.sync, "iCloud account not available", fields: ["status": String(accountStatus.rawValue), "error": String(describing: error)])
                    self.status = .noAccount
                    return
                }
                self.status = .active(lastSync: Preferences.lastCloudSyncAt)
                self.settingsSync.start()
                self.startDataSync(uploadExisting: isFirstEnable)
                self.startFetchSchedule()
            }
        }
    }

    private func startDataSync(uploadExisting: Bool) {
        guard dataSync == nil, let database, case .active = status else { return }
        let sync = CloudDataSync(
            database: database,
            containerIdentifier: Self.containerIdentifier,
            onActivity: { error in
                NotificationCenter.default.post(name: Self.activityNotification, object: nil, userInfo: error.map { [Self.errorKey: $0] })
            },
            onRemoteErase: { NotificationCenter.default.post(name: Self.remoteEraseNotification, object: nil) }
        )
        dataSync = sync
        if syncObservers.isEmpty {
            syncObservers = [
                NotificationCenter.default.addObserver(forName: Self.activityNotification, object: nil, queue: .main) { [weak self] note in
                    self?.recordActivity(error: note.userInfo?[Self.errorKey] as? String)
                },
                NotificationCenter.default.addObserver(forName: Self.remoteEraseNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.onRemoteDataErase()
                }
            ]
        }
        database.setLocalRecordObserver { recordName in
            Task { await sync.enqueue(recordNames: [recordName]) }
        }
        Task { await sync.start(uploadExisting: uploadExisting) }
    }

    /// Without push notifications, other Macs' rows arrive by polling:
    /// every few minutes and right after waking from sleep.
    private func startFetchSchedule() {
        fetchTimer?.invalidate()
        fetchTimer = Timer.scheduledTimer(withTimeInterval: Self.fetchInterval, repeats: true) { [weak self] _ in self?.syncNow() }
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.syncNow()
            }
        }
    }

    private func stop() {
        fetchTimer?.invalidate()
        fetchTimer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        settingsSync.stop()
        syncObservers.forEach { NotificationCenter.default.removeObserver($0) }
        syncObservers = []
        database?.setLocalRecordObserver(nil)
        if let dataSync { Task { await dataSync.stop() } }
        dataSync = nil
        status = .off
    }

    private func recordActivity(error: String?) {
        guard isEnabled else { return }
        if let error {
            status = .failed(error)
            return
        }
        let now = Date()
        Preferences.lastCloudSyncAt = now
        status = .active(lastSync: now)
    }
}

/// Settings half of iCloud sync: one JSON payload in the iCloud key-value
/// store. The newer side wins (`Preferences.settingsModifiedAt`); per-Mac
/// state (pause, snoozes) is kept by `SettingsSync.merge`. Launch at login,
/// the chosen dictation app and onboarding state stay per Mac.
private final class SettingsCloudSync {
    private struct Payload: Codable {
        var settings: Settings
        var language: String
        var menuBarIconStyle: String
        var modifiedAt: Date
    }

    private static let payloadKey = "settings.v1"

    private let store = NSUbiquitousKeyValueStore.default
    private let currentSettings: () -> Settings
    private let applySettings: (Settings) -> Void
    private let onPreferencesChanged: () -> Void
    private var observer: NSObjectProtocol?
    private var isApplyingRemote = false

    init(currentSettings: @escaping () -> Settings, applySettings: @escaping (Settings) -> Void, onPreferencesChanged: @escaping () -> Void) {
        self.currentSettings = currentSettings
        self.applySettings = applySettings
        self.onPreferencesChanged = onPreferencesChanged
    }

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
        ) { [weak self] notification in
            self?.handleExternalChange(notification)
        }
        store.synchronize()
        reconcile()
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    func synchronize() {
        store.synchronize()
        reconcile()
    }

    func localDidChange() {
        guard !isApplyingRemote, observer != nil else { return }
        Preferences.settingsModifiedAt = Date()
        push()
    }

    /// Newer side wins; equal timestamps mean both sides already agree —
    /// pushing then would make two Macs echo each other forever.
    private func reconcile() {
        let local = Preferences.settingsModifiedAt
        guard let remote = loadRemote() else {
            // First Mac to switch sync on: its settings become the shared ones.
            if local == .distantPast { Preferences.settingsModifiedAt = Date() }
            push()
            return
        }
        if remote.modifiedAt > local {
            apply(remote)
        } else if remote.modifiedAt < local {
            push()
        }
    }

    private func handleExternalChange(_ notification: Notification) {
        let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
        if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
            TLog.error(.sync, "iCloud key-value store quota exceeded — settings not synced")
            return
        }
        reconcile()
    }

    private func push() {
        let payload = Payload(
            settings: currentSettings(),
            language: Preferences.language.rawValue,
            menuBarIconStyle: Preferences.menuBarIconStyle.rawValue,
            modifiedAt: Preferences.settingsModifiedAt
        )
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            store.set(try encoder.encode(payload), forKey: Self.payloadKey)
            store.synchronize()
        } catch {
            TLog.error(.sync, "failed to encode settings for iCloud", fields: ["error": String(describing: error)])
        }
    }

    private func loadRemote() -> Payload? {
        guard let data = store.data(forKey: Self.payloadKey) else { return nil }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Payload.self, from: data)
        } catch {
            TLog.warning(.sync, "iCloud settings unreadable (newer app version?) — keeping local settings", fields: ["error": String(describing: error)])
            return nil
        }
    }

    private func apply(_ remote: Payload) {
        isApplyingRemote = true
        defer { isApplyingRemote = false }
        applySettings(SettingsSync.merge(remote: remote.settings, into: currentSettings()))
        if let language = AppLanguage(rawValue: remote.language) { Preferences.language = language }
        if let style = MenuBarIconStyle(rawValue: remote.menuBarIconStyle) { Preferences.menuBarIconStyle = style }
        Preferences.settingsModifiedAt = remote.modifiedAt
        onPreferencesChanged()
        TLog.notice(.sync, "applied settings from iCloud", fields: ["modifiedAt": ISO8601DateFormatter().string(from: remote.modifiedAt)])
    }
}
