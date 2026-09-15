import AppKit
import TalkRemindCore

/// The menu bar presence. Etappe 1 keeps this deliberately minimal: an
/// icon, a permission indicator, a link to the diagnostics window, and
/// quit. The four nudge styles (F-STY) and the full dashboard popover
/// (F-STAT) come in later etappes per bauplan §5.
final class StatusItemController {
    private let statusItem: NSStatusItem
    private let onShowDiagnostics: () -> Void
    private let onShowStats: () -> Void
    private let onShowSettings: () -> Void
    private let onTestStyle: (NudgeStyle) -> Void
    private let onQuit: () -> Void

    init(
        onShowDiagnostics: @escaping () -> Void,
        onShowStats: @escaping () -> Void,
        onShowSettings: @escaping () -> Void,
        onTestStyle: @escaping (NudgeStyle) -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.onShowDiagnostics = onShowDiagnostics
        self.onShowStats = onShowStats
        self.onShowSettings = onShowSettings
        self.onTestStyle = onTestStyle
        self.onQuit = onQuit
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "mic.slash.circle", accessibilityDescription: "TalkRemind")
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        let statsItem = NSMenuItem(title: "Statistik heute…", action: #selector(showStats), keyEquivalent: "")
        statsItem.target = self
        menu.addItem(statsItem)
        let settingsItem = NSMenuItem(title: "Einstellungen…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let diagnosticsItem = NSMenuItem(title: "Diagnose anzeigen…", action: #selector(showDiagnostics), keyEquivalent: "")
        diagnosticsItem.target = self
        menu.addItem(diagnosticsItem)

        let testMenu = NSMenu()
        for style in NudgeStyle.allCases {
            let item = NSMenuItem(title: styleDisplayName(style), action: #selector(testStyleSelected(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style
            testMenu.addItem(item)
        }
        let testItem = NSMenuItem(title: "Hinweisstil testen", action: nil, keyEquivalent: "")
        testItem.submenu = testMenu
        menu.addItem(testItem)
        menu.addItem(.separator())
        let permissionItem = NSMenuItem(title: "Bedienungshilfen: wird geprüft…", action: nil, keyEquivalent: "")
        permissionItem.tag = 100
        menu.addItem(permissionItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Beenden", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        statusItem.menu = menu
    }

    func updatePermissionState(trusted: Bool) {
        guard let menu = statusItem.menu, let item = menu.item(withTag: 100) else { return }
        item.title = trusted ? "Bedienungshilfen: erteilt" : "Bedienungshilfen: fehlt — Klick öffnet Systemeinstellungen"
        statusItem.button?.image = NSImage(
            systemSymbolName: trusted ? "mic.circle" : "mic.slash.circle",
            accessibilityDescription: "TalkRemind"
        )
        statusItem.button?.image?.isTemplate = true
    }

    /// Dezent-style indicator (F-STY-1), minimal placeholder version: a
    /// brief icon swap. The full pulse animation and text-rotation lands
    /// in Etappe 4.
    func flashNudgeIndicator() {
        statusItem.button?.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "TalkRemind: Hinweis")
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            self?.statusItem.button?.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: "TalkRemind")
            self?.statusItem.button?.image?.isTemplate = true
        }
    }

    var button: NSStatusBarButton? { statusItem.button }

    /// F-SBK-5: visible confirmation that the emergency hotkey worked —
    /// otherwise a panicked user has no feedback that the pause landed.
    func showEmergencyPauseIndicator() {
        statusItem.button?.image = NSImage(systemSymbolName: "pause.circle.fill", accessibilityDescription: "TalkRemind: pausiert")
        if let menu = statusItem.menu, let item = menu.item(withTag: 100) {
            item.title = "Pausiert (Notausgang) — 1 Stunde"
        }
    }

    private func styleDisplayName(_ style: NudgeStyle) -> String {
        switch style {
        case .subtle: return "Dezent"
        case .notable: return "Merklich"
        case .textfield: return "Textfield"
        case .screenBlock: return "ScreenBlock"
        }
    }

    @objc private func testStyleSelected(_ sender: NSMenuItem) {
        guard let style = sender.representedObject as? NudgeStyle else { return }
        onTestStyle(style)
    }

    @objc private func showDiagnostics() { onShowDiagnostics() }
    @objc private func showStats() { onShowStats() }
    @objc private func showSettings() { onShowSettings() }
    @objc private func quit() { onQuit() }
}
