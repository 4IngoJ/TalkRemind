import AppKit
import TalkRemindCore

/// Which drawing the menu bar glyph uses — a thick donut ring with a mic
/// glyph in the middle (the default: always legible, states differ by
/// symbol), a plain bold mic symbol like most menu-bar apps use, the same
/// symbol plus today's dictation share as a number (the most visible), the
/// TalkRemind "TR" mark alone or with that number, or
/// the app's own icon filling from the bottom up by today's dictation
/// share. Persisted via `Preferences.menuBarIconStyle`, changed from the
/// General settings pane.
enum MenuBarIconStyle: String, CaseIterable {
    case donut, symbol, symbolPercent, logo, logoPercent, appIcon

    var displayName: String {
        switch self {
        case .donut: return L10n.t(.menuBarIconStyleDonut)
        case .symbol: return L10n.t(.menuBarIconStyleSymbol)
        case .symbolPercent: return L10n.t(.menuBarIconStyleSymbolPercent)
        case .logo: return L10n.t(.menuBarIconStyleLogo)
        case .logoPercent: return L10n.t(.menuBarIconStyleLogoPercent)
        case .appIcon: return L10n.t(.menuBarIconStyleAppIcon)
        }
    }
}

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
    private let onCheckForUpdates: () -> Void
    private let onShowLicense: () -> Void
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
        case noPermission, still, activeFlash, activeAlert, paused
    }
    private var glyphState: GlyphState = .noPermission
    private var blinkWorkItems: [DispatchWorkItem] = []

    init(
        onShowDiagnostics: @escaping () -> Void,
        onShowStats: @escaping () -> Void,
        onShowSettings: @escaping () -> Void,
        onTestStyle: @escaping (NudgeStyle) -> Void,
        onPause: @escaping (TimeInterval, String) -> Void,
        onPauseIndefinitely: @escaping () -> Void,
        onResume: @escaping () -> Void,
        onCheckForUpdates: @escaping () -> Void,
        onShowLicense: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.onShowDiagnostics = onShowDiagnostics
        self.onShowStats = onShowStats
        self.onShowSettings = onShowSettings
        self.onTestStyle = onTestStyle
        self.onPause = onPause
        self.onPauseIndefinitely = onPauseIndefinitely
        self.onResume = onResume
        self.onCheckForUpdates = onCheckForUpdates
        self.onShowLicense = onShowLicense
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
            LicenseManager.shared.refreshStatus() // catches trial expiry mid-session, not just at launch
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
    private var licenseStatusItem: NSMenuItem!

    private func buildMenu() {
        let menu = NSMenu()

        let statsItem = NSMenuItem(title: L10n.t(.menuStatsToday), action: #selector(showStats), keyEquivalent: "")
        statsItem.target = self
        menu.addItem(statsItem)
        let settingsItem = NSMenuItem(title: L10n.t(.menuSettings), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let diagnosticsItem = NSMenuItem(title: L10n.t(.menuDiagnostics), action: #selector(showDiagnostics), keyEquivalent: "")
        diagnosticsItem.target = self
        menu.addItem(diagnosticsItem)

        let testMenu = NSMenu()
        for style in NudgeStyle.allCases {
            let item = NSMenuItem(title: styleDisplayName(style), action: #selector(testStyleSelected(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style
            testMenu.addItem(item)
        }
        let testItem = NSMenuItem(title: L10n.t(.menuTestStyle), action: nil, keyEquivalent: "")
        testItem.submenu = testMenu
        menu.addItem(testItem)
        menu.addItem(.separator())

        // V7: pause with time options, replacing the old "only the
        // emergency hotkey can pause" state of things.
        let pauseMenu = NSMenu()
        let options: [(String, TimeInterval)] = [
            (L10n.t(.menuPause30Min), 30 * 60),
            (L10n.t(.menuPause2Hours), 2 * 3600),
        ]
        for (title, seconds) in options {
            let item = NSMenuItem(title: title, action: #selector(pauseSelected(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = seconds
            pauseMenu.addItem(item)
        }
        let untilEveningItem = NSMenuItem(title: L10n.t(.menuPauseUntilEvening), action: #selector(pauseUntilEvening), keyEquivalent: "")
        untilEveningItem.target = self
        pauseMenu.addItem(untilEveningItem)
        let untilTomorrowItem = NSMenuItem(title: L10n.t(.menuPauseUntilTomorrow), action: #selector(pauseUntilTomorrow), keyEquivalent: "")
        untilTomorrowItem.target = self
        pauseMenu.addItem(untilTomorrowItem)
        let indefiniteItem = NSMenuItem(title: L10n.t(.menuPauseIndefinitely), action: #selector(pauseIndefinitelySelected), keyEquivalent: "")
        indefiniteItem.target = self
        pauseMenu.addItem(indefiniteItem)
        pauseMenu.addItem(.separator())
        let resumeItem = NSMenuItem(title: L10n.t(.menuResume), action: #selector(resumeSelected), keyEquivalent: "")
        resumeItem.target = self
        pauseMenu.addItem(resumeItem)

        let pauseTopItem = NSMenuItem(title: L10n.t(.menuPause), action: nil, keyEquivalent: "")
        pauseTopItem.submenu = pauseMenu
        menu.addItem(pauseTopItem)

        pauseStatusItem = NSMenuItem(title: L10n.t(.menuActive), action: nil, keyEquivalent: "")
        pauseStatusItem.isEnabled = false
        menu.addItem(pauseStatusItem)
        menu.addItem(.separator())

        let updatesItem = NSMenuItem(title: L10n.t(.menuCheckForUpdates), action: #selector(checkForUpdates), keyEquivalent: "")
        updatesItem.target = self
        menu.addItem(updatesItem)

        let licenseItem = NSMenuItem(title: L10n.t(.menuLicense), action: #selector(showLicense), keyEquivalent: "")
        licenseItem.target = self
        menu.addItem(licenseItem)

        licenseStatusItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        licenseStatusItem.isEnabled = false
        menu.addItem(licenseStatusItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L10n.t(.menuQuit), action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        self.menu = menu
    }

    @objc private func checkForUpdates() { onCheckForUpdates() }
    @objc private func showLicense() { onShowLicense() }

    func updatePermissionState(trusted: Bool) {
        pausedUntil = nil
        pauseStatusItem.title = L10n.t(.menuActive)
        glyphState = trusted ? .still : .noPermission
        refreshIcon()
    }

    /// Dezent-style indicator (F-STY-1): a brief icon swap plus, since V12,
    /// the same ring the "still" state already shows. `blinkRed` is set for
    /// the `.subtle` nudge style specifically — there the icon flash is the
    /// *only* feedback the user gets, so it blinks red a few times instead
    /// of the quieter single-color swap the other styles get as a companion.
    func flashNudgeIndicator(blinkRed: Bool = false) {
        guard blinkRed else {
            glyphState = .activeFlash
            refreshIcon()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                guard let self, self.pausedUntil == nil else { return } // don't clobber a paused icon that landed during the flash
                self.glyphState = .still
                self.refreshIcon()
            }
            return
        }

        blinkWorkItems.forEach { $0.cancel() }
        blinkWorkItems.removeAll()
        let blinkCount = 4
        let interval = 0.25
        for i in 0..<(blinkCount * 2) {
            let showAlert = i % 2 == 0
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.pausedUntil == nil else { return }
                self.glyphState = showAlert ? .activeAlert : .still
                self.refreshIcon()
            }
            blinkWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * interval, execute: work)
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
        let style = Preferences.menuBarIconStyle
        let showsPercent = style == .symbolPercent || style == .logoPercent
        statusItem.length = showsPercent ? NSStatusItem.variableLength : NSStatusItem.squareLength
        if let button = statusItem.button {
            button.image = Self.image(style: style, state: glyphState, share: share)
            button.imagePosition = showsPercent ? .imageLeading : .imageOnly
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
            button.title = showsPercent ? Self.percentTitle(state: glyphState, share: share) : ""
        }
        refreshLicenseStatusItem()
    }

    /// Small sample of a style for the Settings selector.
    static func preview(of style: MenuBarIconStyle) -> NSImage {
        image(style: style, state: .still, share: 0.4)
    }

    private static func percentTitle(state: GlyphState, share: Double?) -> String {
        switch state {
        case .noPermission, .paused: return ""
        case .still, .activeFlash, .activeAlert:
            return share.map { "\(Int(($0 * 100).rounded()))%" } ?? "–"
        }
    }

    private static func image(style: MenuBarIconStyle, state: GlyphState, share: Double?) -> NSImage {
        let image: NSImage
        switch (style, state) {
        case (.symbol, _), (.symbolPercent, _):
            image = symbolImage(for: state)
        case (.logo, _), (.logoPercent, _):
            image = logoImage(for: state)
        case (.donut, .noPermission):
            image = donutImage(symbolName: "mic.slash", tint: .secondaryLabelColor, ringShare: nil)
        case (.donut, .still):
            image = donutImage(symbolName: "mic.fill", tint: .labelColor, ringShare: share ?? 0)
        case (.donut, .activeFlash):
            image = donutImage(symbolName: "mic.fill", tint: DesignTokens.accentInk, ringShare: share ?? 0)
        case (.donut, .activeAlert):
            image = donutImage(symbolName: "mic.fill", tint: .systemRed, ringShare: 1)
        case (.donut, .paused):
            image = donutImage(symbolName: "pause.fill", tint: DesignTokens.caution, ringShare: nil)
        case (.appIcon, .noPermission):
            image = appIconImage(fillShare: nil, badgeSymbol: "exclamationmark", badgeColor: .tertiaryLabelColor)
        case (.appIcon, .still):
            image = appIconImage(fillShare: share ?? 0, badgeSymbol: nil, badgeColor: nil)
        case (.appIcon, .activeFlash):
            image = appIconImage(fillShare: share ?? 0, badgeSymbol: nil, badgeColor: DesignTokens.accentInk)
        case (.appIcon, .activeAlert):
            image = appIconImage(fillShare: share ?? 0, badgeSymbol: "circle.fill", badgeColor: .systemRed)
        case (.appIcon, .paused):
            image = appIconImage(fillShare: nil, badgeSymbol: "pause.fill", badgeColor: DesignTokens.caution)
        }
        return image
    }

    /// The "TR" mark at full menu-bar height, as a template so it's tinted
    /// like every other menu-bar icon. No permission / paused draw it faded;
    /// the red alert blink is the only colored, non-template variant.
    private static func logoImage(for state: GlyphState) -> NSImage {
        let side: CGFloat = 18
        let isAlert = state == .activeAlert
        let alpha: CGFloat = (state == .noPermission || state == .paused) ? 0.35 : 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            (isAlert ? NSColor.systemRed : NSColor.black.withAlphaComponent(alpha)).setFill()
            TalkRemindLogo.path(in: rect).fill()
            return true
        }
        image.isTemplate = !isAlert
        image.accessibilityDescription = "TalkRemind"
        return image
    }

    /// Bold SF Symbol, drawn as a template so macOS tints it exactly like
    /// every other menu-bar icon (black/white by menu-bar appearance). Only
    /// the red alert blink is a colored, non-template image.
    private static func symbolImage(for state: GlyphState) -> NSImage {
        let name: String
        switch state {
        case .noPermission: name = "mic.slash"
        case .still, .activeAlert: name = "mic.fill"
        case .activeFlash: name = "mic.circle.fill"
        case .paused: name = "pause.circle.fill"
        }
        let base = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        let isAlert = state == .activeAlert
        let config = isAlert ? base.applying(.init(paletteColors: [.systemRed])) : base
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: "TalkRemind")?.withSymbolConfiguration(config) ?? NSImage()
        symbol.isTemplate = !isAlert
        return symbol
    }

    /// Trial/license state as a disabled line in the right-click menu (V0.9
    /// feedback: the days-remaining count needs to be visible without
    /// opening Settings). Reuses the same status strings the Settings
    /// "Lizenz" card already shows for consistency.
    private func refreshLicenseStatusItem() {
        guard let licenseStatusItem else { return }
        switch LicenseManager.shared.status {
        case .licensed:
            licenseStatusItem.title = L10n.t(.licenseActive)
        case .trial(let days) where days <= 1:
            licenseStatusItem.title = L10n.t(.licenseTrialLastDay)
        case .trial(let days):
            licenseStatusItem.title = String(format: L10n.t(.licenseTrialDaysRemainingFormat), days)
        case .trialExpired:
            licenseStatusItem.title = L10n.t(.licenseTrialExpired)
        case .licenseInvalid:
            licenseStatusItem.title = L10n.t(.licenseInvalidStatus)
        }
    }

    /// Re-paints the current state under whatever `Preferences.menuBarIconStyle`
    /// is now — called by Settings right after the user switches styles, so
    /// the menu bar updates without waiting for the next state change.
    func refreshIconStyle() { refreshIcon() }

    /// The default: a thick donut ring — a flat, unfilled track when
    /// `ringShare` is nil (no-permission/paused — the ring is present but
    /// carries no information), or a track plus an accent arc proportional
    /// to `ringShare` (0...1) otherwise, with the state's mic/pause glyph
    /// centered inside it. Not a template image (it has color), so it's
    /// redrawn on every state/appearance change rather than relying on
    /// AppKit's automatic template tinting.
    private static func donutImage(symbolName: String, tint: NSColor, ringShare: Double?) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let ringWidth: CGFloat = 3.0
            let ringRect = rect.insetBy(dx: ringWidth / 2 + 0.5, dy: ringWidth / 2 + 0.5)
            let track = NSBezierPath(ovalIn: ringRect)
            track.lineWidth = ringWidth
            NSColor.labelColor.withAlphaComponent(0.28).setStroke()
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
                NSColor.labelColor.setStroke()
                arc.stroke()
            }

            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
                let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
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

    /// The alternate style: the app's own icon as a "liquid fill" gauge — a
    /// dim outline of the icon at all times, plus — when `fillShare`
    /// (0...1) is given — the same icon at full strength clipped to the
    /// bottom `fillShare` fraction of the frame, so today's dictation share
    /// reads as "0% at the bottom, 100% at the top". `badgeSymbol`/
    /// `badgeColor` draw a small dot in the top-right corner for states the
    /// fill can't express (no permission, paused, a brief "just nudged"
    /// flash). Not a template image, redrawn on every state/appearance
    /// change like `donutImage` above.
    private static func appIconImage(fillShare: Double?, badgeSymbol: String?, badgeColor: NSColor?) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let icon = NSApp.applicationIconImage ?? NSImage(systemSymbolName: "mic", accessibilityDescription: nil) ?? NSImage()
        let image = NSImage(size: size, flipped: false) { rect in
            icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.22)

            if let share = fillShare, share > 0 {
                let clamped = min(1, max(0, share))
                let fillRect = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * CGFloat(clamped))
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect: fillRect).setClip()
                icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
                NSGraphicsContext.restoreGraphicsState()
            }

            if let badgeColor {
                let dotRect = NSRect(x: rect.maxX - 7, y: rect.maxY - 7, width: 7, height: 7)
                if let badgeSymbol, let symbol = NSImage(systemSymbolName: badgeSymbol, accessibilityDescription: nil) {
                    let config = NSImage.SymbolConfiguration(pointSize: 7, weight: .bold).applying(.init(paletteColors: [badgeColor]))
                    (symbol.withSymbolConfiguration(config) ?? symbol).draw(in: dotRect.insetBy(dx: -2, dy: -2))
                } else {
                    badgeColor.setFill()
                    NSBezierPath(ovalIn: dotRect).fill()
                }
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    private func styleDisplayName(_ style: NudgeStyle) -> String {
        switch style {
        case .subtle: return L10n.t(.styleSubtleName)
        case .notable: return L10n.t(.styleNotableName)
        case .textfield: return L10n.t(.styleTextfieldName)
        case .screenBlock: return L10n.t(.styleScreenBlockName)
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
        onPause(seconds, L10n.t(.menuPauseUntilEvening))
    }

    @objc private func pauseUntilTomorrow() {
        let calendar = Calendar.current
        let now = Date()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
        var components = calendar.dateComponents([.year, .month, .day], from: tomorrow)
        components.hour = 7
        let tomorrowMorning = calendar.date(from: components) ?? tomorrow
        onPause(tomorrowMorning.timeIntervalSince(now), L10n.t(.menuPauseUntilTomorrow))
    }

    @objc private func pauseIndefinitelySelected() { onPauseIndefinitely() }

    @objc private func resumeSelected() { onResume() }

    @objc private func showDiagnostics() { onShowDiagnostics() }
    @objc private func showStats() { onShowStats() }
    @objc private func showSettings() { onShowSettings() }
    @objc private func quit() { onQuit() }
}
