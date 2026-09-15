import AppKit
import TalkRemindCore

/// The menu bar presence.
///
/// V6: left-click shows the stats popover directly (the single most
/// frequent action gets the shortest path); right-click (or Ctrl-click)
/// opens the full menu. This matches what most menu-bar apps on macOS do
/// and saves the click that "Statistik heute…" used to cost.
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let onShowDiagnostics: () -> Void
    private let onShowStats: () -> Void
    private let onShowSettings: () -> Void
    private let onTestStyle: (NudgeStyle) -> Void
    private let onPause: (TimeInterval, String) -> Void
    private let onPauseIndefinitely: () -> Void
    private let onResume: () -> Void
    private let onQuit: () -> Void

    private var pausedUntil: Date?
    private var database: TalkRemindDatabase?
    private var ringRefreshTimer: Timer?

    /// The four discrete states from docs/design-brief.md §3.5. The ring
    /// (V12, previously deferred — see PROGRESS.md) is additive on top of
    /// these, not a replacement: it renders as a flat, unfilled circle for
    /// `.noPermission`/`.paused` and as an accent arc proportional to
    /// today's dictation share for `.still`/`.activeFlash`.
    private enum GlyphState {
        case noPermission, still, activeFlash, paused
    }
    private var glyphState: GlyphState = .noPermission

    init(
        onShowDiagnostics: @escaping () -> Void,
        onShowStats: @escaping () -> Void,
        onShowSettings: @escaping () -> Void,
        onTestStyle: @escaping (NudgeStyle) -> Void,
        onPause: @escaping (TimeInterval, String) -> Void,
        onPauseIndefinitely: @escaping () -> Void,
        onResume: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.onShowDiagnostics = onShowDiagnostics
        self.onShowStats = onShowStats
        self.onShowSettings = onShowSettings
        self.onTestStyle = onTestStyle
        self.onPause = onPause
        self.onPauseIndefinitely = onPauseIndefinitely
        self.onResume = onResume
        self.onQuit = onQuit
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        buildMenu()
        refreshIcon()
    }

    /// Wired once the sensing pipeline (and its database) exists —
    /// `StatusItemController` is constructed before `RunCoordinator` in
    /// `AppDelegate.applicationDidFinishLaunching`. Starts a light 60s
    /// refresh so the ring tracks today's dictation share without needing
    /// a dedicated notification for every stats change.
    func setDatabase(_ database: TalkRemindDatabase?) {
        self.database = database
        refreshIcon()
        ringRefreshTimer?.invalidate()
        ringRefreshTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refreshIcon()
        }
    }

    // MARK: - Click routing (V6)

    @objc private func statusItemClicked(_ sender: Any?) {
        let isRightClick = NSApp.currentEvent?.type == .rightMouseUp
            || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        if isRightClick {
            statusItem.menu = menu
            statusItem.button?.performClick(nil) // re-dispatches through the now-attached menu
            statusItem.menu = nil // detach so the next left-click goes back through us, not AppKit's default menu handling
        } else {
            onShowStats()
        }
    }

    // MARK: - Menu

    private var menu: NSMenu!
    private var pauseStatusItem: NSMenuItem!
    private var permissionItem: NSMenuItem!

    private func buildMenu() {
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

        // V7: pause with time options, replacing the old "only the
        // emergency hotkey can pause" state of things.
        let pauseMenu = NSMenu()
        let options: [(String, TimeInterval)] = [
            ("30 Minuten", 30 * 60),
            ("2 Stunden", 2 * 3600),
        ]
        for (title, seconds) in options {
            let item = NSMenuItem(title: title, action: #selector(pauseSelected(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = seconds
            pauseMenu.addItem(item)
        }
        let untilEveningItem = NSMenuItem(title: "Bis heute Abend", action: #selector(pauseUntilEvening), keyEquivalent: "")
        untilEveningItem.target = self
        pauseMenu.addItem(untilEveningItem)
        let untilTomorrowItem = NSMenuItem(title: "Bis morgen früh", action: #selector(pauseUntilTomorrow), keyEquivalent: "")
        untilTomorrowItem.target = self
        pauseMenu.addItem(untilTomorrowItem)
        let indefiniteItem = NSMenuItem(title: "Bis auf Weiteres", action: #selector(pauseIndefinitelySelected), keyEquivalent: "")
        indefiniteItem.target = self
        pauseMenu.addItem(indefiniteItem)
        pauseMenu.addItem(.separator())
        let resumeItem = NSMenuItem(title: "Fortsetzen", action: #selector(resumeSelected), keyEquivalent: "")
        resumeItem.target = self
        pauseMenu.addItem(resumeItem)

        let pauseTopItem = NSMenuItem(title: "Pausieren", action: nil, keyEquivalent: "")
        pauseTopItem.submenu = pauseMenu
        menu.addItem(pauseTopItem)

        pauseStatusItem = NSMenuItem(title: "Aktiv", action: nil, keyEquivalent: "")
        pauseStatusItem.isEnabled = false
        menu.addItem(pauseStatusItem)
        menu.addItem(.separator())

        permissionItem = NSMenuItem(title: "Bedienungshilfen: wird geprüft…", action: nil, keyEquivalent: "")
        menu.addItem(permissionItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Beenden", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        self.menu = menu
    }

    func updatePermissionState(trusted: Bool) {
        permissionItem.title = trusted ? "Bedienungshilfen: erteilt" : "Bedienungshilfen: fehlt — Klick öffnet Systemeinstellungen"
        pausedUntil = nil
        pauseStatusItem.title = "Aktiv"
        glyphState = trusted ? .still : .noPermission
        refreshIcon()
    }

    /// Dezent-style indicator (F-STY-1): a brief icon swap plus, since V12,
    /// the same ring the "still" state already shows.
    func flashNudgeIndicator() {
        glyphState = .activeFlash
        refreshIcon()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            guard let self, self.pausedUntil == nil else { return } // don't clobber a paused icon that landed during the flash
            self.glyphState = .still
            self.refreshIcon()
        }
    }

    var button: NSStatusBarButton? { statusItem.button }

    /// V7 (was F-SBK-5's `showEmergencyPauseIndicator`, generalized): shows
    /// that TalkRemind is currently paused — from the emergency hotkey or
    /// from the pause menu, same mechanism, same feedback.
    func showPausedIndicator(label: String, until: Date? = nil) {
        pausedUntil = until ?? .distantFuture
        glyphState = .paused
        pauseStatusItem.title = label
        refreshIcon()
    }

    // MARK: - Icon + ring (V12)

    private func refreshIcon() {
        let share = database?.todaysTotals().dictationShare
        let image: NSImage
        switch glyphState {
        case .noPermission:
            image = Self.statusImage(symbolName: "mic.slash", tint: .tertiaryLabelColor, ringShare: nil)
        case .still:
            image = Self.statusImage(symbolName: "mic", tint: .secondaryLabelColor, ringShare: share ?? 0)
        case .activeFlash:
            image = Self.statusImage(symbolName: "mic.fill", tint: DesignTokens.accentInk, ringShare: share ?? 0)
        case .paused:
            image = Self.statusImage(symbolName: "pause.fill", tint: DesignTokens.caution, ringShare: nil)
        }
        statusItem.button?.image = image
    }

    /// Draws the glyph inside a thin ring: a flat, unfilled track when
    /// `ringShare` is nil (no-permission/paused — the ring is present but
    /// carries no information), or a track plus an accent arc proportional
    /// to `ringShare` (0...1) otherwise — "ohne Zahl, ohne Klick, nur ein
    /// peripherer Eindruck" per docs/design-brief.md §3.5. Not a template
    /// image (it has color), so it's redrawn on every state/appearance
    /// change rather than relying on AppKit's automatic template tinting.
    private static func statusImage(symbolName: String, tint: NSColor, ringShare: Double?) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let ringWidth: CGFloat = 1.6
            let ringRect = rect.insetBy(dx: ringWidth / 2 + 0.5, dy: ringWidth / 2 + 0.5)
            let track = NSBezierPath(ovalIn: ringRect)
            track.lineWidth = ringWidth
            NSColor.tertiaryLabelColor.withAlphaComponent(0.5).setStroke()
            track.stroke()

            if let share = ringShare, share > 0 {
                let clamped = min(1, max(0, share))
                let arc = NSBezierPath()
                arc.appendArc(
                    withCenter: NSPoint(x: rect.midX, y: rect.midY),
                    radius: ringRect.width / 2,
                    startAngle: 90,
                    endAngle: 90 - CGFloat(clamped) * 360,
                    clockwise: true
                )
                arc.lineWidth = ringWidth
                arc.lineCapStyle = .round
                DesignTokens.accent.setStroke()
                arc.stroke()
            }

            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
                let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .regular)
                    .applying(.init(paletteColors: [tint]))
                let tinted = symbol.withSymbolConfiguration(config) ?? symbol
                let symbolSize = tinted.size
                let symbolRect = NSRect(
                    x: rect.midX - symbolSize.width / 2, y: rect.midY - symbolSize.height / 2,
                    width: symbolSize.width, height: symbolSize.height
                )
                tinted.draw(in: symbolRect)
            }
            return true
        }
        image.isTemplate = false
        return image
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

    @objc private func pauseSelected(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        onPause(seconds, sender.title)
    }

    @objc private func pauseUntilEvening() {
        let calendar = Calendar.current
        let now = Date()
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = 20
        let evening = calendar.date(from: components) ?? now.addingTimeInterval(4 * 3600)
        let seconds = max(60, evening.timeIntervalSince(now))
        onPause(seconds, "Bis heute Abend")
    }

    @objc private func pauseUntilTomorrow() {
        let calendar = Calendar.current
        let now = Date()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
        var components = calendar.dateComponents([.year, .month, .day], from: tomorrow)
        components.hour = 7
        let tomorrowMorning = calendar.date(from: components) ?? tomorrow
        onPause(tomorrowMorning.timeIntervalSince(now), "Bis morgen früh")
    }

    @objc private func pauseIndefinitelySelected() { onPauseIndefinitely() }

    @objc private func resumeSelected() { onResume() }

    @objc private func showDiagnostics() { onShowDiagnostics() }
    @objc private func showStats() { onShowStats() }
    @objc private func showSettings() { onShowSettings() }
    @objc private func quit() { onQuit() }
}
