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
        coordinator.start()
        runCoordinator = coordinator
        statsPopoverController = StatsPopoverController(database: coordinator.db)
        TLog.notice(.app, "sensing pipeline started")
    }

    private func showStats() {
        guard let button = statusItemController?.button else { return }
        statsPopoverController?.show(relativeTo: button.bounds, of: button)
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
