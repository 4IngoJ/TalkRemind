import AppKit
import TalkRemindCore

/// F-STAT-1 + V13, redesigned per docs/design-brief.md §3.2: the headline
/// number (this week's time saved) leads, biggest type in the popover —
/// "die Zahl, die den Kaufpreis rechtfertigt" — followed by today's
/// dictation share as a thin bar, a 7-day bar chart, a streak badge, and a
/// link into Settings. No "Wochenrückblick" link yet — that surface (V14)
/// hasn't been built, so the mockup's link to it is intentionally omitted
/// rather than pointing at nothing.
final class StatsPopoverController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private var database: TalkRemindDatabase?
    private let onShowSettings: () -> Void
    private let targetShareProvider: () -> Double

    private let headlineLabel = NSTextField(wrappingLabelWithString: "")
    private let headlineCaption = NSTextField(labelWithString: L10n.t(.statsSavedThisWeek))
    private let shareLabel = NSTextField(labelWithString: "")
    private let shareCaption = NSTextField(labelWithString: L10n.t(.statsShareToday))
    private let shareDetail = NSTextField(labelWithString: "")
    private let shareTrack = NSView()
    private let shareFill = NSView()
    private let weekStack = NSStackView()
    private let streakCaption = NSTextField(labelWithString: L10n.t(.statsStreak))
    private let streakBadge = NSTextField(labelWithString: "")

    private static let contentSize = NSSize(width: 300, height: 360)

    init(database: TalkRemindDatabase?, onShowSettings: @escaping () -> Void = {}, targetShareProvider: @escaping () -> Double = { 0.3 }) {
        self.database = database
        self.onShowSettings = onShowSettings
        self.targetShareProvider = targetShareProvider
        super.init()

        let container = NSView(frame: NSRect(origin: .zero, size: Self.contentSize))
        var y = Self.contentSize.height - 20

        headlineCaption.font = .monospacedSystemFont(ofSize: 10, weight: .medium)
        headlineCaption.textColor = .tertiaryLabelColor
        headlineCaption.frame = NSRect(x: 16, y: y - 12, width: 268, height: 14)
        container.addSubview(headlineCaption)
        y -= 20

        headlineLabel.font = .monospacedSystemFont(ofSize: 30, weight: .semibold)
        headlineLabel.maximumNumberOfLines = 1
        headlineLabel.frame = NSRect(x: 16, y: y - 38, width: 268, height: 40)
        container.addSubview(headlineLabel)
        y -= 50

        y = addDivider(to: container, y: y)

        let shareRow = NSView(frame: NSRect(x: 16, y: y - 18, width: 268, height: 18))
        shareCaption.font = .systemFont(ofSize: 12)
        shareCaption.textColor = .secondaryLabelColor
        shareCaption.frame = NSRect(x: 0, y: 0, width: 180, height: 16)
        shareRow.addSubview(shareCaption)
        shareLabel.font = .monospacedSystemFont(ofSize: 15, weight: .semibold)
        shareLabel.alignment = .right
        shareLabel.frame = NSRect(x: 180, y: -1, width: 88, height: 18)
        shareRow.addSubview(shareLabel)
        container.addSubview(shareRow)
        y -= 24

        shareTrack.wantsLayer = true
        shareTrack.layer?.cornerRadius = 3
        shareTrack.layer?.backgroundColor = DesignTokens.surfaceSunken.cgColor
        shareTrack.frame = NSRect(x: 16, y: y - 6, width: 268, height: 6)
        shareFill.wantsLayer = true
        shareFill.layer?.cornerRadius = 3
        shareFill.layer?.backgroundColor = DesignTokens.accent.cgColor
        shareFill.frame = NSRect(x: 0, y: 0, width: 0, height: 6)
        shareTrack.addSubview(shareFill)
        container.addSubview(shareTrack)
        y -= 16

        shareDetail.font = .systemFont(ofSize: 11)
        shareDetail.textColor = .tertiaryLabelColor
        shareDetail.frame = NSRect(x: 16, y: y - 14, width: 268, height: 14)
        container.addSubview(shareDetail)
        y -= 22

        y = addDivider(to: container, y: y)

        let weekCaption = NSTextField(labelWithString: L10n.t(.statsWeekTrend))
        weekCaption.font = .systemFont(ofSize: 12)
        weekCaption.textColor = .secondaryLabelColor
        weekCaption.frame = NSRect(x: 16, y: y - 16, width: 268, height: 16)
        container.addSubview(weekCaption)
        y -= 22

        weekStack.orientation = .horizontal
        weekStack.distribution = .fillEqually
        weekStack.spacing = 5
        weekStack.frame = NSRect(x: 16, y: y - 44, width: 268, height: 44)
        container.addSubview(weekStack)
        y -= 54

        y = addDivider(to: container, y: y)

        let streakRow = NSView(frame: NSRect(x: 16, y: y - 20, width: 268, height: 20))
        streakCaption.font = .systemFont(ofSize: 12)
        streakCaption.textColor = .secondaryLabelColor
        streakCaption.frame = NSRect(x: 0, y: 2, width: 120, height: 16)
        streakRow.addSubview(streakCaption)
        streakBadge.font = .systemFont(ofSize: 11, weight: .medium)
        streakBadge.textColor = DesignTokens.accentInk
        streakBadge.wantsLayer = true
        streakBadge.layer?.backgroundColor = DesignTokens.accentSoft.cgColor
        streakBadge.layer?.cornerRadius = 4
        streakBadge.alignment = .center
        streakBadge.frame = NSRect(x: 120, y: 0, width: 148, height: 20)
        streakRow.addSubview(streakBadge)
        container.addSubview(streakRow)
        y -= 30

        y = addDivider(to: container, y: y)

        let settingsLink = NSButton(title: L10n.t(.statsSettingsLink), target: self, action: #selector(openSettings))
        settingsLink.isBordered = false
        settingsLink.font = .systemFont(ofSize: 12)
        settingsLink.contentTintColor = .secondaryLabelColor
        settingsLink.frame = NSRect(x: 12, y: y - 22, width: 100, height: 20)
        container.addSubview(settingsLink)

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

    /// Called once the sensing pipeline (and its database) starts — the
    /// popover itself is constructed at launch, before Accessibility
    /// permission is granted, so it has something to show immediately
    /// instead of not existing at all until permission arrives.
    func setDatabase(_ database: TalkRemindDatabase?) {
        self.database = database
    }

    func show(relativeTo rect: NSRect, of view: NSView) {
        refresh()
        popover.show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

    private func refresh() {
        guard let database else {
            headlineLabel.stringValue = L10n.t(.statsDatabaseUnavailable)
            headlineLabel.textColor = .secondaryLabelColor
            shareLabel.stringValue = "—"
            shareDetail.stringValue = L10n.t(.statsSeeDiagnostics)
            weekStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            streakBadge.stringValue = ""
            return
        }

        // V13: the headline is the week's time savings, once trustworthy.
        if let savedSeconds = database.timeSavedThisWeek(), savedSeconds >= 60 {
            let minutes = Int((savedSeconds / 60).rounded())
            headlineLabel.stringValue = String(format: L10n.t(.statsMinutesFormat), minutes)
            headlineLabel.font = .monospacedSystemFont(ofSize: 30, weight: .semibold)
            headlineLabel.textColor = .labelColor
        } else if database.wordsPerSecond(mode: "typed") == nil || database.wordsPerSecond(mode: "dictated") == nil {
            headlineLabel.stringValue = L10n.t(.statsBeingMeasured)
            headlineLabel.font = .systemFont(ofSize: 17, weight: .medium)
            headlineLabel.textColor = .tertiaryLabelColor
        } else {
            headlineLabel.stringValue = L10n.t(.statsNoNotableSavingYet)
            headlineLabel.font = .systemFont(ofSize: 15, weight: .medium)
            headlineLabel.textColor = .tertiaryLabelColor
        }

        let totals = database.todaysTotals()
        if let share = totals.dictationShare {
            shareLabel.stringValue = "\(Int((share * 100).rounded()))%"
            let fillWidth = shareTrack.frame.width * CGFloat(share)
            shareFill.frame = NSRect(x: 0, y: 0, width: fillWidth, height: shareTrack.frame.height)
        } else {
            shareLabel.stringValue = "—"
            shareFill.frame = NSRect(x: 0, y: 0, width: 0, height: shareTrack.frame.height)
        }
        shareDetail.stringValue = String(format: L10n.t(.statsShareDetailFormat), totals.dictatedWords, totals.typedWords)

        let days = database.dailyBreakdown(days: 7)
        weekStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.dateFormat = "EE"
        formatter.locale = L10n.current.locale
        let maxWords = max(1, days.map { $0.typedWords + $0.dictatedWords }.max() ?? 1)
        for day in days {
            let column = NSStackView()
            column.orientation = .vertical
            column.spacing = 4
            column.alignment = .centerX

            let barHeight = max(2, CGFloat(day.typedWords + day.dictatedWords) / CGFloat(maxWords) * 32)
            let bar = NSView()
            bar.wantsLayer = true
            bar.layer?.cornerRadius = 1
            bar.layer?.backgroundColor = DesignTokens.borderStrong.cgColor
            bar.translatesAutoresizingMaskIntoConstraints = false
            bar.widthAnchor.constraint(equalToConstant: 24).isActive = true
            bar.heightAnchor.constraint(equalToConstant: barHeight).isActive = true

            let label = NSTextField(labelWithString: formatter.string(from: day.date).prefix(2).uppercased())
            label.font = .systemFont(ofSize: 9)
            label.textColor = .quaternaryLabelColor

            column.addArrangedSubview(bar)
            column.addArrangedSubview(label)
            weekStack.addArrangedSubview(column)
        }

        // Streak: consecutive days (most recent first) at/above the target
        // share — derived from the same per-day data, no new persisted state.
        let target = targetShareProvider()
        var streak = 0
        for day in days.reversed() {
            guard let share = day.dictationShare, share >= target else { break }
            streak += 1
        }
        _ = calendar
        if streak > 0 {
            streakBadge.stringValue = "  \(String(format: L10n.t(.statsStreakBadgeFormat), streak))  "
            streakBadge.isHidden = false
        } else {
            streakBadge.stringValue = ""
            streakBadge.isHidden = true
        }
    }
}
