import AppKit
import TalkRemindCore
import TalkRemindSensing

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var diagnosticsWindowController: DiagnosticsWindowController?
    private var runCoordinator: RunCoordinator?
    private var permissionCheckTimer: Timer?
    private let nudgePresenter = NudgePresenter()
    private var statsPopoverController: StatsPopoverController?
    private var settingsWindowController: SettingsWindowController?
    private var onboardingWindowController: OnboardingWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        TLog.info(.app, "TalkRemind launching", fields: ["logFile": TLog.logFileURL.path])

        let diagnostics = DiagnosticsWindowController()
        diagnosticsWindowController = diagnostics

        let status = StatusItemController(
            onShowDiagnostics: { [weak diagnostics] in diagnostics?.show() },
            onShowStats: { [weak self] in self?.showStats() },
            onShowSettings: { [weak self] in self?.showSettings() },
            onQuit: { NSApp.terminate(nil) }
        )
        statusItemController = status

        if !Preferences.onboardingCompleted {
            TLog.notice(.app, "onboarding not yet completed — showing wizard")
            let onboarding = OnboardingWindowController(catalog: RunCoordinator.loadCatalog()) { [weak self] in
                self?.statusItemController?.updatePermissionState(trusted: Permissions.isAccessibilityTrusted())
            }
            onboardingWindowController = onboarding
            onboarding.show()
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
        coordinator.onNudge = { [weak self] bundleID, style, hotkeyHint in
            self?.statusItemController?.flashNudgeIndicator()
            self?.nudgePresenter.present(style: style, bundleID: bundleID, hotkeyHint: hotkeyHint)
        }
        coordinator.onCalibrationSuggestion = { [weak self] suggestion in
            self?.presentCalibrationSuggestion(suggestion)
        }
        coordinator.start()
        runCoordinator = coordinator
        statsPopoverController = StatsPopoverController(database: coordinator.db)
        TLog.notice(.app, "sensing pipeline started")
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
        alert.messageText = "Deine erste Kalibrierung ist fertig"
        alert.informativeText = """
        Basierend auf deinem Tippverhalten der letzten 24 Stunden schlägt TalkRemind die Einstellung "\(presetName(suggestion.preset))" vor.

        Damit hättest du etwa \(String(format: "%.1f", suggestion.result.perDayAverage)) Hinweise pro Tag bekommen.
        """
        alert.addButton(withTitle: "Übernehmen")
        alert.addButton(withTitle: "Bei aktueller Einstellung bleiben")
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

    private func presetName(_ preset: SensitivityPreset) -> String {
        switch preset {
        case .relaxed: return "Entspannt"
        case .normal: return "Normal"
        case .vigilant: return "Wachsam"
        case .strict: return "Streng"
        case .custom: return "Eigene Einstellung"
        }
    }

    private func showSettings() {
        guard let coordinator = runCoordinator else { return }
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                database: coordinator.db,
                initialSettings: coordinator.currentSettings,
                onSettingsChanged: { [weak coordinator] newSettings in
                    coordinator?.currentSettings = newSettings
                }
            )
        }
        settingsWindowController?.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        TLog.info(.app, "TalkRemind terminating")
        runCoordinator?.stop()
    }
}
