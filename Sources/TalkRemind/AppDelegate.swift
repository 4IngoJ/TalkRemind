import AppKit
import Sparkle
import TalkRemindCore
import TalkRemindSensing

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private let updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )
    private var diagnosticsWindowController: DiagnosticsWindowController?
    private var runCoordinator: RunCoordinator?
    private var permissionCheckTimer: Timer?
    private let nudgePresenter = NudgePresenter()
    private var statsPopoverController: StatsPopoverController?
    private var settingsWindowController: SettingsWindowController?
    private var onboardingWindowController: OnboardingWindowController?
    private var liveDatabaseWindowController: LiveDatabaseWindowController?
    private var cloudSync: CloudSyncCoordinator?
    private var licenseGateWindowController: LicenseGateWindowController?
    private var licenseObserver: NSObjectProtocol?
    private var emergencyHotkeyMonitor: Any?
    private var emergencyPauseTimer: Timer?
    private var weeklySummaryScheduler: WeeklySummaryScheduler?

    func applicationDidFinishLaunching(_ notification: Notification) {
        TLog.info(.app, "TalkRemind launching", fields: ["logFile": TLog.logFileURL.path])

        LicenseManager.shared.refreshStatus()
        Task { await LicenseManager.shared.validateStoredLicenseInBackground() }
        licenseObserver = NotificationCenter.default.addObserver(forName: LicenseManager.stateChangedNotification, object: nil, queue: .main) { [weak self] _ in
            self?.handleLicenseStateChanged()
        }
        if !LicenseManager.shared.isUsable {
            showLicenseWindow(forced: true)
        }

        let diagnostics = DiagnosticsWindowController()
        diagnosticsWindowController = diagnostics

        let status = StatusItemController(
            onShowDiagnostics: { [weak diagnostics] in diagnostics?.show() },
            onShowStats: { [weak self] in self?.showStats() },
            onShowSettings: { [weak self] in self?.showSettings() },
            onTestStyle: { [weak self] style in self?.testNudgeStyle(style) },
            onPause: { [weak self] seconds, label in self?.pause(for: seconds, label: label) },
            onPauseIndefinitely: { [weak self] in self?.pauseIndefinitely() },
            onResume: { [weak self] in self?.resumeFromPause() },
            onCheckForUpdates: { [weak self] in self?.updaterController.checkForUpdates(nil) },
            onShowLicense: { [weak self] in self?.showLicense() },
            onQuit: { NSApp.terminate(nil) }
        )
        statusItemController = status

        // Constructed here (database nil) rather than in startSensing(), so
        // Stats is viewable even before Accessibility permission is granted
        // — see setDatabase below, called once the coordinator's db opens.
        statsPopoverController = StatsPopoverController(
            database: nil,
            onShowSettings: { [weak self] in self?.showSettings() },
            onPause: { [weak self] seconds, label in self?.pause(for: seconds, label: label) },
            onPauseIndefinitely: { [weak self] in self?.pauseIndefinitely() },
            onResume: { [weak self] in self?.resumeFromPause() },
            isPaused: { [weak self] in self?.runCoordinator?.currentSettings.pausedUntil != nil }
        )

        let sync = CloudSyncCoordinator(
            currentSettings: { [weak self] in self?.runCoordinator?.currentSettings ?? SettingsStore.load() },
            applySettings: { [weak self] newSettings in
                if let coordinator = self?.runCoordinator {
                    coordinator.currentSettings = newSettings
                } else {
                    SettingsStore.save(newSettings)
                }
                self?.settingsWindowController?.reload(settings: newSettings)
            },
            onPreferencesChanged: { [weak self] in self?.statusItemController?.refreshIconStyle() },
            onRemoteDataErase: { [weak self] in self?.statusItemController?.refreshIconStyle() }
        )
        cloudSync = sync
        sync.startIfEnabled()

        if !Preferences.onboardingCompleted {
            TLog.notice(.app, "onboarding not yet completed — showing wizard")
            showOnboarding()
        } else {
            TLog.debug(.app, "onboarding already completed, skipping wizard")
        }

        let trusted = Permissions.isAccessibilityTrusted()
        TLog.info(.permissions, "accessibility permission check", fields: ["trusted": String(trusted)])
        status.updatePermissionState(trusted: trusted)

        if !trusted {
            Permissions.requestAccessibilityIfNeeded()
            // Poll every 2s until granted — the only reliable way to notice
            // a permission grant made in System Settings without restarting.
            permissionCheckTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                self?.recheckPermissionAndMaybeStart()
            }
        } else {
            startSensing()
        }
    }

    private func recheckPermissionAndMaybeStart() {
        guard Permissions.isAccessibilityTrusted() else { return }
        TLog.notice(.permissions, "accessibility permission granted — starting sensing pipeline")
        permissionCheckTimer?.invalidate()
        permissionCheckTimer = nil
        statusItemController?.updatePermissionState(trusted: true)
        startSensing()
    }

    private func startSensing() {
        let coordinator = RunCoordinator()
        coordinator.onNudge = { [weak self] bundleID, style, hotkeyHint, caretBounds in
            // Typing runs keep recording either way (harmless, and the
            // stats/replay simulator stay meaningful) — only the nudge
            // itself, the paid feature, stops once the trial is over.
            guard LicenseManager.shared.isUsable else {
                self?.showLicenseWindow(forced: true)
                return
            }
            self?.statusItemController?.flashNudgeIndicator(blinkRed: style == .subtle)
            self?.nudgePresenter.present(style: style, bundleID: bundleID, hotkeyHint: hotkeyHint, caretBounds: caretBounds)
        }
        nudgePresenter.onSnooze = { [weak self] bundleID, seconds, label in
            guard let self, let coordinator = self.runCoordinator else { return }
            var updated = coordinator.currentSettings
            updated.snoozedUntil[bundleID] = Date().addingTimeInterval(seconds)
            coordinator.currentSettings = updated
            TLog.notice(.settings, "app snoozed via Esc", fields: ["bundleID": bundleID, "label": label])
        }
        coordinator.onCalibrationSuggestion = { [weak self] suggestion in
            self?.presentCalibrationSuggestion(suggestion)
        }
        coordinator.onExemptionSuggestion = { [weak self] bundleID in
            self?.presentExemptionSuggestion(bundleID)
        }
        coordinator.start()
        runCoordinator = coordinator
        statusItemController?.setDatabase(coordinator.db)
        diagnosticsWindowController?.recentChecksProvider = { [weak coordinator] in coordinator?.recentTriggerChecks ?? [] }
        statsPopoverController?.setDatabase(coordinator.db)
        cloudSync?.setDatabase(coordinator.db)
        installEmergencyHotkey()
        let scheduler = WeeklySummaryScheduler(database: coordinator.db)
        scheduler.start()
        weeklySummaryScheduler = scheduler
        TLog.notice(.app, "sensing pipeline started")
    }

    /// F-SBK-5: a global emergency hotkey that immediately stills
    /// TalkRemind for one hour and dismisses anything currently on screen
    /// (a ScreenBlock, most importantly). Cmd+Shift+Option+P — chosen to
    /// avoid colliding with the system Force Quit shortcut (Cmd+Option+Esc)
    /// or other common combos. Shown in onboarding (F-ONB-5) and repeated
    /// in Settings.
    private func installEmergencyHotkey() {
        emergencyHotkeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let required: NSEvent.ModifierFlags = [.command, .shift, .option]
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == required, event.keyCode == 35 else { return } // 35 = 'P'
            self?.triggerEmergencyPause()
        }
    }

    private func triggerEmergencyPause() {
        TLog.notice(.app, "emergency hotkey triggered — pausing for 1 hour and dismissing any active overlay")
        nudgePresenter.dismissScreenBlock()
        pause(for: 3600, label: L10n.t(.pauseEmergencyLabel))
    }

    /// V7: the shared mechanism behind both the emergency hotkey and the
    /// pause menu (Stufe 2, "Pausieren mit Zeitoptionen"). One `pausedUntil`
    /// date drives both `TriggerEvaluator` and the menu-bar label — no
    /// separate bool to keep in sync.
    func pause(for seconds: TimeInterval, label: String) {
        guard let coordinator = runCoordinator else { return }
        var updated = coordinator.currentSettings
        updated.pausedUntil = Date().addingTimeInterval(seconds)
        coordinator.currentSettings = updated
        statusItemController?.showPausedIndicator(label: label)

        emergencyPauseTimer?.invalidate()
        emergencyPauseTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.resumeFromPause()
        }
        TLog.notice(.app, "paused", fields: ["untilEpoch": String(updated.pausedUntil!.timeIntervalSince1970), "label": label])
    }

    /// V7: "bis auf Weiteres" — no timer, stays paused until explicitly resumed.
    func pauseIndefinitely() {
        guard let coordinator = runCoordinator else { return }
        var updated = coordinator.currentSettings
        updated.pausedUntil = .distantFuture
        coordinator.currentSettings = updated
        statusItemController?.showPausedIndicator(label: L10n.t(.pauseIndefiniteLabel))
        emergencyPauseTimer?.invalidate()
        emergencyPauseTimer = nil
        TLog.notice(.app, "paused indefinitely")
    }

    func resumeFromPause() {
        guard let coordinator = runCoordinator else { return }
        var restored = coordinator.currentSettings
        restored.pausedUntil = nil
        coordinator.currentSettings = restored
        emergencyPauseTimer?.invalidate()
        emergencyPauseTimer = nil
        statusItemController?.updatePermissionState(trusted: Permissions.isAccessibilityTrusted())
        TLog.notice(.app, "resumed from pause")
    }

    /// Lets a user (or, right now, verification during development) preview
    /// any style on demand rather than waiting for a real typing run to
    /// cross the threshold. Uses the mouse's current position as a stand-in
    /// caret position for the .textfield preview.
    private func testNudgeStyle(_ style: NudgeStyle) {
        let mouseLocation = NSEvent.mouseLocation
        // NSEvent.mouseLocation is already in AppKit (bottom-left-origin)
        // screen coordinates; convert to the top-left-origin space
        // presentTextfield expects, mirroring what real AX bounds would be.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let fakeCaretBounds = CGRect(x: mouseLocation.x, y: primaryHeight - mouseLocation.y, width: 2, height: 16)
        TLog.notice(.nudge, "manual style test triggered", fields: ["style": style.rawValue])
        nudgePresenter.present(style: style, bundleID: "test", hotkeyHint: "Fn Fn (Testwert)", caretBounds: fakeCaretBounds)
    }

    private func showStats() {
        guard let button = statusItemController?.button else { return }
        statsPopoverController?.show(relativeTo: button.bounds, of: button)
    }

    /// F-ONB-4: shown once, 24h after first launch — "Du hast gestern X
    /// Wörter getippt und Y diktiert" plus the computed suggestion, with
    /// the arithmetic visible rather than asserted.
    private func presentCalibrationSuggestion(_ suggestion: CalibrationPolicy.Suggestion) {
        let alert = NSAlert()
        alert.messageText = L10n.t(.calibrationDoneTitle)
        alert.informativeText = String(format: L10n.t(.calibrationDoneMessageFormat), presetName(suggestion.preset), String(format: "%.1f", suggestion.result.perDayAverage))
        alert.addButton(withTitle: L10n.t(.calibrationApply))
        alert.addButton(withTitle: L10n.t(.calibrationKeepCurrent))
        let response = alert.runModal()
        if response == .alertFirstButtonReturn, let coordinator = runCoordinator {
            var updated = coordinator.currentSettings
            updated.preset = suggestion.preset
            updated.sensitivity = suggestion.preset.defaults!
            coordinator.currentSettings = updated
            TLog.notice(.settings, "calibration suggestion accepted", fields: ["preset": suggestion.preset.rawValue])
        } else {
            TLog.info(.settings, "calibration suggestion declined")
        }
    }

    /// F-ADP-3: after 5 consecutive ignored nudges in the same app, offer
    /// to exempt it — a suggestion, never applied automatically.
    private func presentExemptionSuggestion(_ bundleID: String) {
        guard let coordinator = runCoordinator else { return }
        let alert = NSAlert()
        alert.messageText = L10n.t(.exemptionSuggestionTitle)
        alert.informativeText = String(format: L10n.t(.exemptionSuggestionMessageFormat), bundleID)
        alert.addButton(withTitle: L10n.t(.exemptionSuggestionApply))
        alert.addButton(withTitle: L10n.t(.exemptionSuggestionKeepTrying))
        guard alert.runModal() == .alertFirstButtonReturn else {
            TLog.info(.settings, "exemption suggestion declined", fields: ["bundleID": bundleID])
            return
        }
        var updated = coordinator.currentSettings
        updated.exemptBundleIDs.insert(bundleID)
        coordinator.currentSettings = updated
        TLog.notice(.settings, "exemption suggestion accepted", fields: ["bundleID": bundleID])
    }

    private func presetName(_ preset: SensitivityPreset) -> String {
        switch preset {
        case .relaxed: return L10n.t(.sensitivityRelaxed)
        case .normal: return L10n.t(.sensitivityNormal)
        case .vigilant: return L10n.t(.sensitivityVigilant)
        case .strict: return L10n.t(.sensitivityStrict)
        case .custom: return L10n.t(.presetCustom)
        }
    }

    private func showOnboarding() {
        onboardingWindowController?.window?.close()
        let onboarding = OnboardingWindowController(catalog: RunCoordinator.loadCatalog()) { [weak self] in
            self?.statusItemController?.updatePermissionState(trusted: Permissions.isAccessibilityTrusted())
        }
        onboardingWindowController = onboarding
        onboarding.show()
    }

    /// Developer tool — see `LiveDatabaseWindowController`.
    private func showLiveDatabase() {
        if liveDatabaseWindowController == nil {
            liveDatabaseWindowController = LiveDatabaseWindowController(database: runCoordinator?.db)
        }
        liveDatabaseWindowController?.show()
    }

    private func showSettings() {
        // Settings must be viewable/editable even before Accessibility
        // permission is granted — runCoordinator (and its db) only exist
        // once sensing has started, but that's an implementation detail
        // the Settings window shouldn't be gated on. Fall back to
        // SettingsStore directly so this never silently no-ops.
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                database: runCoordinator?.db,
                initialSettings: runCoordinator?.currentSettings ?? SettingsStore.load(),
                onSettingsChanged: { [weak self] newSettings in
                    if let coordinator = self?.runCoordinator {
                        coordinator.currentSettings = newSettings
                    } else {
                        SettingsStore.save(newSettings)
                    }
                    self?.cloudSync?.settingsDidChange()
                },
                onPreviewStyle: { [weak self] style in self?.testNudgeStyle(style) },
                onMenuBarIconStyleChanged: { [weak self] in
                    self?.statusItemController?.refreshIconStyle()
                    self?.cloudSync?.settingsDidChange()
                },
                onRestartOnboarding: { [weak self] in self?.showOnboarding() },
                onShowLiveDatabase: { [weak self] in self?.showLiveDatabase() },
                cloudSync: cloudSync
            )
        }
        settingsWindowController?.show()
    }

    // MARK: - Licensing

    private func showLicense() {
        showLicenseWindow(forced: !LicenseManager.shared.isUsable)
    }

    private func showLicenseWindow(forced: Bool) {
        licenseGateWindowController?.window?.close()
        let controller = LicenseGateWindowController(forced: forced)
        licenseGateWindowController = controller
        controller.show()
    }

    private func handleLicenseStateChanged() {
        guard LicenseManager.shared.isUsable else { return }
        licenseGateWindowController?.window?.close()
    }

    func applicationWillTerminate(_ notification: Notification) {
        TLog.info(.app, "TalkRemind terminating")
        runCoordinator?.stop()
    }
}
