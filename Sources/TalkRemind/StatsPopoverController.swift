import AppKit
import TalkRemindCore

/// F-STAT-1 + V13, redesigned per user feedback on the V13 mockup: the app's
/// own icon leads as a small header mark (replacing the "time saved this
/// week" headline, which read as empty most of the time — "wird noch
/// gemessen" — before any savings were trustworthy), today's dictation
/// share is a large donut instead of a thin bar, the 7-day history is a
/// trend line instead of a bar chart, the streak badge is gone, and
/// Settings is a single gear icon in the header instead of a text link. A
/// pause icon sits next to it (further feedback) so pausing doesn't require
/// the separate right-click menu, and the popover now closes on any click
/// outside it — `.transient` alone wasn't reliably doing that for this
/// accessory (menu-bar-only) app.
final class StatsPopoverController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private var database: TalkRemindDatabase?
    private let onShowSettings: () -> Void
    private let onPause: (TimeInterval, String) -> Void
    private let onPauseIndefinitely: () -> Void
    private let onResume: () -> Void
    private let isPaused: () -> Bool

    private let shareLabel = NSTextField(labelWithString: "")
    private let shareDetail = NSTextField(labelWithString: "")
    private let donutChart = DonutChartView(frame: .zero)
    private let trendChart = TrendLineChartView(frame: .zero)
    private let pauseButton = NSButton()
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?

    private let tabControl = NSSegmentedControl()
    private let statsPageView = NSView()
    private let appsPageView = NSView()
    private let appsRangeControl = NSSegmentedControl()
    private let appsScrollView = NSScrollView()
    private let appsRowsContainer = FlippedContainerView()

    private static let contentSize = NSSize(width: 300, height: 470)
    private static let donutSize: CGFloat = 140

    init(
        database: TalkRemindDatabase?, onShowSettings: @escaping () -> Void = {},
        onPause: @escaping (TimeInterval, String) -> Void = { _, _ in }, onPauseIndefinitely: @escaping () -> Void = {},
        onResume: @escaping () -> Void = {}, isPaused: @escaping () -> Bool = { false }
    ) {
        self.database = database
        self.onShowSettings = onShowSettings
        self.onPause = onPause
        self.onPauseIndefinitely = onPauseIndefinitely
        self.onResume = onResume
        self.isPaused = isPaused
        super.init()

        let container = NSView(frame: NSRect(origin: .zero, size: Self.contentSize))
        var y = Self.contentSize.height - 16

        let iconView = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        iconView.frame = NSRect(x: 16, y: y - 28, width: 28, height: 28)
        container.addSubview(iconView)

        let titleLabel = NSTextField(labelWithString: "TalkRemind")
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.frame = NSRect(x: 52, y: y - 21, width: 160, height: 20)
        container.addSubview(titleLabel)

        let settingsButton = NSButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: L10n.t(.menuSettings)) ?? NSImage(), target: self, action: #selector(openSettings))
        settingsButton.isBordered = false
        settingsButton.bezelStyle = .regularSquare
        settingsButton.contentTintColor = .secondaryLabelColor
        settingsButton.frame = NSRect(x: Self.contentSize.width - 16 - 24, y: y - 26, width: 24, height: 24)
        container.addSubview(settingsButton)

        pauseButton.isBordered = false
        pauseButton.bezelStyle = .regularSquare
        pauseButton.target = self
        pauseButton.action = #selector(pauseButtonClicked(_:))
        pauseButton.frame = NSRect(x: settingsButton.frame.minX - 28, y: y - 26, width: 24, height: 24)
        container.addSubview(pauseButton)
        y -= 40

        y = addDivider(to: container, y: y)

        // Donut (today's share) is permanent — it never toggles away, only
        // the section below it swaps between the week trend and the apps
        // list, per feedback that the donut disappearing behind a tab felt
        // wrong for the number people check most often.
        let donutCaption = NSTextField(labelWithString: L10n.t(.statsShareToday))
        donutCaption.font = .systemFont(ofSize: 12)
        donutCaption.textColor = .secondaryLabelColor
        donutCaption.alignment = .center
        donutCaption.frame = NSRect(x: 16, y: y - 16, width: 268, height: 16)
        container.addSubview(donutCaption)
        y -= 22

        donutChart.frame = NSRect(x: (Self.contentSize.width - Self.donutSize) / 2, y: y - Self.donutSize, width: Self.donutSize, height: Self.donutSize)
        container.addSubview(donutChart)
        shareLabel.font = .monospacedSystemFont(ofSize: 30, weight: .semibold)
        shareLabel.alignment = .center
        shareLabel.frame = NSRect(x: 0, y: Self.donutSize / 2 - 18, width: Self.donutSize, height: 36)
        donutChart.addSubview(shareLabel)
        y -= Self.donutSize + 8

        shareDetail.font = .systemFont(ofSize: 11)
        shareDetail.textColor = .tertiaryLabelColor
        shareDetail.alignment = .center
        shareDetail.frame = NSRect(x: 16, y: y - 14, width: 268, height: 14)
        container.addSubview(shareDetail)
        y -= 22

        y = addDivider(to: container, y: y)

        // The toggle takes the "Wochenverlauf" caption's old spot directly —
        // it IS the section header now, not a control floating above one.
        tabControl.segmentCount = 2
        tabControl.setLabel(L10n.t(.statsTabOverview), forSegment: 0)
        tabControl.setLabel(L10n.t(.statsTabReminded), forSegment: 1)
        tabControl.trackingMode = .selectOne
        tabControl.selectedSegment = 0
        tabControl.target = self
        tabControl.action = #selector(tabChanged(_:))
        tabControl.segmentStyle = .capsule
        tabControl.selectedSegmentBezelColor = DesignTokens.accent
        tabControl.frame = NSRect(x: 16, y: y - 24, width: 268, height: 24)
        container.addSubview(tabControl)
        y -= 32

        let pageBottom: CGFloat = 8
        let pageHeight = y - pageBottom
        statsPageView.frame = NSRect(x: 0, y: pageBottom, width: Self.contentSize.width, height: pageHeight)
        appsPageView.frame = statsPageView.frame
        appsPageView.isHidden = true
        container.addSubview(statsPageView)
        container.addSubview(appsPageView)

        trendChart.frame = NSRect(x: 16, y: 0, width: 268, height: pageHeight)
        statsPageView.addSubview(trendChart)

        var ay = pageHeight
        let appsCaption = NSTextField(wrappingLabelWithString: L10n.t(.statsAppsCaption))
        appsCaption.font = .systemFont(ofSize: 11)
        appsCaption.textColor = .tertiaryLabelColor
        appsCaption.frame = NSRect(x: 16, y: ay - 28, width: 268, height: 28)
        appsPageView.addSubview(appsCaption)
        ay -= 34

        // Smaller and lighter than the primary Übersicht/Erinnert toggle on
        // purpose — same full-size capsule twice in a row read as two
        // competing controls stacked on each other (V0.9 feedback).
        appsRangeControl.segmentCount = 2
        appsRangeControl.setLabel(L10n.t(.statsAppsRangeToday), forSegment: 0)
        appsRangeControl.setLabel(L10n.t(.statsAppsRangeWeek), forSegment: 1)
        appsRangeControl.trackingMode = .selectOne
        appsRangeControl.selectedSegment = 0
        appsRangeControl.target = self
        appsRangeControl.action = #selector(appsRangeChanged)
        appsRangeControl.segmentStyle = .capsule
        appsRangeControl.controlSize = .small
        appsRangeControl.font = .systemFont(ofSize: 11)
        appsRangeControl.selectedSegmentBezelColor = DesignTokens.accentSoft
        appsRangeControl.frame = NSRect(x: 16, y: ay - 20, width: 140, height: 20)
        appsPageView.addSubview(appsRangeControl)
        ay -= 28

        appsScrollView.frame = NSRect(x: 16, y: 0, width: 268, height: ay)
        appsScrollView.hasVerticalScroller = true
        appsScrollView.drawsBackground = false
        appsScrollView.documentView = appsRowsContainer
        appsRowsContainer.frame = NSRect(x: 0, y: 0, width: 268, height: ay)
        appsPageView.addSubview(appsScrollView)

        popover.contentSize = container.frame.size
        popover.behavior = .transient
        popover.delegate = self
        let vc = NSViewController()
        vc.view = container
        popover.contentViewController = vc
    }

    private func addDivider(to container: NSView, y: CGFloat) -> CGFloat {
        let divider = NSBox(frame: NSRect(x: 16, y: y - 9, width: 268, height: 1))
        divider.boxType = .separator
        container.addSubview(divider)
        return y - 16
    }

    @objc private func openSettings() {
        popover.performClose(nil)
        onShowSettings()
    }

    /// A single click resumes when already paused (the fast path back to
    /// normal); when active, it shows the same time-option menu the
    /// status-bar item's "Pausieren" submenu offers, so pausing doesn't
    /// require switching to the right-click menu just for this.
    @objc private func pauseButtonClicked(_ sender: NSButton) {
        if isPaused() {
            onResume()
            refresh()
            return
        }
        let menu = NSMenu()
        let options: [(String, TimeInterval)] = [
            (L10n.t(.menuPause30Min), 30 * 60),
            (L10n.t(.menuPause2Hours), 2 * 3600),
        ]
        for (title, seconds) in options {
            let item = NSMenuItem(title: title, action: #selector(pauseOptionSelected(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = seconds
            menu.addItem(item)
        }
        let untilEveningItem = NSMenuItem(title: L10n.t(.menuPauseUntilEvening), action: #selector(pauseUntilEveningSelected), keyEquivalent: "")
        untilEveningItem.target = self
        menu.addItem(untilEveningItem)
        let untilTomorrowItem = NSMenuItem(title: L10n.t(.menuPauseUntilTomorrow), action: #selector(pauseUntilTomorrowSelected), keyEquivalent: "")
        untilTomorrowItem.target = self
        menu.addItem(untilTomorrowItem)
        let indefiniteItem = NSMenuItem(title: L10n.t(.menuPauseIndefinitely), action: #selector(pauseIndefinitelySelected), keyEquivalent: "")
        indefiniteItem.target = self
        menu.addItem(indefiniteItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func pauseOptionSelected(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        onPause(seconds, sender.title)
        popover.performClose(nil)
    }

    @objc private func pauseUntilEveningSelected() {
        let calendar = Calendar.current
        let now = Date()
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = 20
        let evening = calendar.date(from: components) ?? now.addingTimeInterval(4 * 3600)
        onPause(max(60, evening.timeIntervalSince(now)), L10n.t(.menuPauseUntilEvening))
        popover.performClose(nil)
    }

    @objc private func pauseUntilTomorrowSelected() {
        let calendar = Calendar.current
        let now = Date()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
        var components = calendar.dateComponents([.year, .month, .day], from: tomorrow)
        components.hour = 7
        let tomorrowMorning = calendar.date(from: components) ?? tomorrow
        onPause(tomorrowMorning.timeIntervalSince(now), L10n.t(.menuPauseUntilTomorrow))
        popover.performClose(nil)
    }

    @objc private func pauseIndefinitelySelected() {
        onPauseIndefinitely()
        popover.performClose(nil)
    }

    /// Called once the sensing pipeline (and its database) starts — the
    /// popover itself is constructed at launch, before Accessibility
    /// permission is granted, so it has something to show immediately
    /// instead of not existing at all until permission arrives.
    func setDatabase(_ database: TalkRemindDatabase?) {
        self.database = database
    }

    @objc private func tabChanged(_ sender: NSSegmentedControl) {
        let showApps = sender.selectedSegment == 1
        statsPageView.isHidden = showApps
        appsPageView.isHidden = !showApps
        if showApps { refreshApps() }
    }

    @objc private func appsRangeChanged() {
        refreshApps()
    }

    private static let maxAppRows = 15

    /// Rebuilds the row list on every call rather than diffing — same
    /// pattern `LicenseSectionView.refresh()` uses, and this only runs on
    /// a tab/range switch or popover open, never on a hot path.
    /// `appsRowsContainer` is flipped (row 0 at the top) so growing its
    /// height for more rows never has to re-flow rows already placed, and
    /// the scroll view naturally starts scrolled to the top.
    private func refreshApps() {
        appsRowsContainer.subviews.forEach { $0.removeFromSuperview() }

        let since: Date = appsRangeControl.selectedSegment == 0
            ? Calendar.current.startOfDay(for: Date())
            : Date().addingTimeInterval(-7 * 86400)
        let counts = database?.nudgeCountsByApp(since: since) ?? []
        let viewportHeight = appsScrollView.contentSize.height

        guard !counts.isEmpty else {
            appsRowsContainer.frame.size.height = viewportHeight
            let empty = NSTextField(wrappingLabelWithString: L10n.t(.statsAppsEmpty))
            empty.font = .systemFont(ofSize: 12)
            empty.textColor = .tertiaryLabelColor
            empty.alignment = .center
            empty.frame = NSRect(x: 0, y: 24, width: appsRowsContainer.frame.width, height: 32)
            appsRowsContainer.addSubview(empty)
            return
        }

        let rowHeight: CGFloat = 28
        let rows = Array(counts.prefix(Self.maxAppRows))
        appsRowsContainer.frame.size.height = max(viewportHeight, CGFloat(rows.count) * rowHeight)

        for (index, entry) in rows.enumerated() {
            let rowY = CGFloat(index) * rowHeight
            let info = Self.resolvedAppDisplay(bundleID: entry.bundleID)

            let iconView = NSImageView(image: info.icon)
            iconView.frame = NSRect(x: 0, y: rowY + (rowHeight - 18) / 2, width: 18, height: 18)
            appsRowsContainer.addSubview(iconView)

            let nameLabel = NSTextField(labelWithString: info.name)
            nameLabel.font = .systemFont(ofSize: 12)
            nameLabel.lineBreakMode = .byTruncatingTail
            nameLabel.frame = NSRect(x: 26, y: rowY + (rowHeight - 16) / 2, width: appsRowsContainer.frame.width - 26 - 46, height: 16)
            appsRowsContainer.addSubview(nameLabel)

            let countLabel = NSTextField(labelWithString: "\(entry.count)x")
            countLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
            countLabel.textColor = .secondaryLabelColor
            countLabel.alignment = .right
            countLabel.frame = NSRect(x: appsRowsContainer.frame.width - 46, y: rowY + (rowHeight - 16) / 2, width: 46, height: 16)
            appsRowsContainer.addSubview(countLabel)
        }
    }

    /// Same Launch-Services lookup `SettingsWindowController.resolvedAppInfo`
    /// uses for the exempt-apps list, kept local here since it's the only
    /// other call site and doesn't warrant a shared utility for two callers.
    private static func resolvedAppDisplay(bundleID: String) -> (name: String, icon: NSImage) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return (bundleID, NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage())
        }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return (name, NSWorkspace.shared.icon(forFile: url.path))
    }

    func show(relativeTo rect: NSRect, of view: NSView) {
        tabControl.selectedSegment = 0
        statsPageView.isHidden = false
        appsPageView.isHidden = true
        refresh()
        popover.show(relativeTo: rect, of: view, preferredEdge: .minY)

        // `.transient` alone doesn't reliably dismiss this popover for a
        // menu-bar-only (LSUIElement) app, so back it with explicit click
        // monitors: global for clicks in other apps/the desktop, local for
        // clicks elsewhere in this app (e.g. the Settings window).
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.popover.performClose(nil)
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, event.window !== self.popover.contentViewController?.view.window else { return event }
            self.popover.performClose(nil)
            return event
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        globalClickMonitor = nil
        localClickMonitor = nil
    }

    private func refresh() {
        let paused = isPaused()
        pauseButton.image = NSImage(systemSymbolName: paused ? "play.circle.fill" : "pause.circle", accessibilityDescription: L10n.t(.menuPause))
        pauseButton.contentTintColor = paused ? DesignTokens.caution : .secondaryLabelColor

        guard let database else {
            shareLabel.stringValue = "—"
            shareDetail.stringValue = L10n.t(.statsSeeDiagnostics)
            donutChart.share = 0
            trendChart.points = []
            return
        }

        let totals = database.todaysTotals()
        if let share = totals.dictationShare {
            shareLabel.stringValue = "\(Int((share * 100).rounded()))%"
            donutChart.share = share
        } else {
            shareLabel.stringValue = "—"
            donutChart.share = 0
        }
        shareDetail.stringValue = String(format: L10n.t(.statsShareDetailFormat), totals.dictatedWords, totals.typedWords)

        let days = database.dailyBreakdown(days: 7)
        let formatter = DateFormatter()
        formatter.dateFormat = "EE"
        formatter.locale = L10n.current.locale
        trendChart.points = days.map { CGFloat($0.dictationShare ?? 0) }
        trendChart.labels = days.map { String(formatter.string(from: $0.date).prefix(2)).uppercased() }
    }
}

/// Backs the scrollable apps list — flipped so row 0 sits at the top and a
/// taller document (more rows) never shifts rows already laid out.
private final class FlippedContainerView: NSView {
    override var isFlipped: Bool { true }
}

/// A large ring gauge for "share of today's writing done by dictation" —
/// replaces the earlier thin progress bar per user feedback that it should
/// read as "a large professional donut chart".
private final class DonutChartView: NSView {
    var share: Double = 0 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let ringWidth: CGFloat = 14
        let ringRect = bounds.insetBy(dx: ringWidth / 2 + 1, dy: ringWidth / 2 + 1)

        let track = NSBezierPath(ovalIn: ringRect)
        track.lineWidth = ringWidth
        NSColor.tertiaryLabelColor.withAlphaComponent(0.18).setStroke()
        track.stroke()

        let clamped = min(1, max(0, share))
        guard clamped > 0 else { return }
        let arc = NSBezierPath()
        arc.appendArc(
            withCenter: NSPoint(x: bounds.midX, y: bounds.midY),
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
}

/// A 7-day trend line (replacing the earlier bar chart per user feedback)
/// for the week's dictation share: a filled area under a rounded line, one
/// dot per day, weekday labels along the bottom.
private final class TrendLineChartView: NSView {
    var points: [CGFloat] = [] { didSet { needsDisplay = true } } // each 0...1
    var labels: [String] = [] { didSet { needsDisplay = true } }

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard points.count > 1 else { return }
        let leftPad: CGFloat = 28
        let topPad: CGFloat = 10
        let bottomPad: CGFloat = 16
        let plotWidth = bounds.width - leftPad
        let plotHeight = bounds.height - topPad - bottomPad
        let stepX = plotWidth / CGFloat(points.count - 1)
        let coords = points.enumerated().map { i, v -> NSPoint in
            NSPoint(x: leftPad + CGFloat(i) * stepX, y: bottomPad + CGFloat(min(1, max(0, v))) * plotHeight)
        }

        // Y axis: gridlines + percentage labels every 25%, so the line's
        // height reads as a share instead of floating with no scale.
        let axisAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.secondaryLabelColor]
        for fraction: CGFloat in [0, 0.25, 0.5, 0.75, 1] {
            let gridY = bottomPad + fraction * plotHeight
            let grid = NSBezierPath()
            grid.move(to: NSPoint(x: leftPad, y: gridY))
            grid.line(to: NSPoint(x: bounds.width, y: gridY))
            grid.lineWidth = 1
            NSColor.tertiaryLabelColor.withAlphaComponent(0.15).setStroke()
            grid.stroke()

            let label = NSAttributedString(string: "\(Int(fraction * 100))%", attributes: axisAttrs)
            label.draw(at: NSPoint(x: 0, y: gridY - label.size().height / 2))
        }

        let line = NSBezierPath()
        line.move(to: coords[0])
        coords.dropFirst().forEach { line.line(to: $0) }
        line.lineWidth = 2
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        DesignTokens.accent.setStroke()
        line.stroke()

        for point in coords {
            let dot = NSBezierPath(ovalIn: NSRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
            DesignTokens.accent.setFill()
            dot.fill()
        }

        let dayAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.labelColor]
        for (i, dayLabel) in labels.enumerated() {
            let str = NSAttributedString(string: dayLabel, attributes: dayAttrs)
            let size = str.size()
            str.draw(at: NSPoint(x: leftPad + CGFloat(i) * stepX - size.width / 2, y: 0))
        }
    }
}
