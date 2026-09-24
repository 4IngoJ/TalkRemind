import AppKit
import SwiftUI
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
///
/// The look follows the onboarding (SwiftUI, `StatsPopoverView`); this
/// controller keeps all behavior and feeds `StatsPopoverModel`.
final class StatsPopoverController: NSObject, NSPopoverDelegate {
    private static let maxAppRows = 15

    private let popover = NSPopover()
    private let model = StatsPopoverModel()
    private var database: TalkRemindDatabase?
    private let onShowSettings: () -> Void
    private let onPause: (TimeInterval, String) -> Void
    private let onPauseIndefinitely: () -> Void
    private let onResume: () -> Void
    private let isPaused: () -> Bool
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?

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

        model.onOpenSettings = { [weak self] in self?.openSettings() }
        model.onResume = { [weak self] in self?.resume() }
        model.onPause = { [weak self] option in self?.pause(option) }
        model.onAppsNeeded = { [weak self] in self?.refreshApps() }

        popover.contentSize = StatsPopoverView.size
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: StatsPopoverView(model: model))
    }

    /// Called once the sensing pipeline (and its database) starts — the
    /// popover itself is constructed at launch, before Accessibility
    /// permission is granted, so it has something to show immediately
    /// instead of not existing at all until permission arrives.
    func setDatabase(_ database: TalkRemindDatabase?) {
        self.database = database
    }

    func show(relativeTo rect: NSRect, of view: NSView) {
        model.tab = .overview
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

    // MARK: - Actions

    private func openSettings() {
        popover.performClose(nil)
        onShowSettings()
    }

    /// A single click resumes when already paused (the fast path back to
    /// normal); when active, the view offers the same time options the
    /// status-bar item's "Pausieren" submenu has.
    private func resume() {
        onResume()
        refresh()
    }

    private func pause(_ option: StatsPopoverModel.PauseOption) {
        let now = Date()
        let calendar = Calendar.current
        switch option {
        case .thirtyMinutes:
            onPause(30 * 60, L10n.t(.menuPause30Min))
        case .twoHours:
            onPause(2 * 3600, L10n.t(.menuPause2Hours))
        case .untilEvening:
            var components = calendar.dateComponents([.year, .month, .day], from: now)
            components.hour = 20
            let evening = calendar.date(from: components) ?? now.addingTimeInterval(4 * 3600)
            onPause(max(60, evening.timeIntervalSince(now)), L10n.t(.menuPauseUntilEvening))
        case .untilTomorrow:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
            var components = calendar.dateComponents([.year, .month, .day], from: tomorrow)
            components.hour = 7
            let tomorrowMorning = calendar.date(from: components) ?? tomorrow
            onPause(tomorrowMorning.timeIntervalSince(now), L10n.t(.menuPauseUntilTomorrow))
        case .indefinitely:
            onPauseIndefinitely()
        }
        popover.performClose(nil)
    }

    // MARK: - Data

    private func refresh() {
        model.isPaused = isPaused()

        guard let database else {
            model.shareText = "—"
            model.share = 0
            model.shareDetail = L10n.t(.statsSeeDiagnostics)
            model.trend = []
            return
        }

        let totals = database.todaysTotals()
        model.share = totals.dictationShare ?? 0
        model.shareText = totals.dictationShare.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
        model.shareDetail = String(format: L10n.t(.statsShareDetailFormat), totals.dictatedWords, totals.typedWords)

        let formatter = DateFormatter()
        formatter.dateFormat = "EE"
        formatter.locale = L10n.current.locale
        model.trend = database.dailyBreakdown(days: 7).enumerated().map { index, day in
            .init(id: index, label: String(formatter.string(from: day.date).prefix(2)).uppercased(), share: day.dictationShare ?? 0)
        }
    }

    private func refreshApps() {
        let since: Date = model.appsRange == .today
            ? Calendar.current.startOfDay(for: Date())
            : Date().addingTimeInterval(-7 * 86400)
        let counts = database?.nudgeCountsByApp(since: since) ?? []
        let rows = counts.prefix(Self.maxAppRows).map { entry in
            let info = Self.resolvedAppDisplay(bundleID: entry.bundleID)
            return StatsPopoverModel.AppRow(id: entry.bundleID, name: info.name, icon: info.icon, count: entry.count)
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { model.appRows = rows }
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
}

/// What the popover shows. Behavior is injected by `StatsPopoverController`.
final class StatsPopoverModel: ObservableObject {
    enum Tab { case overview, reminded }
    enum AppsRange { case today, week }
    enum PauseOption { case thirtyMinutes, twoHours, untilEvening, untilTomorrow, indefinitely }

    struct DayPoint: Identifiable {
        let id: Int
        let label: String
        let share: Double
    }

    struct AppRow: Identifiable {
        let id: String
        let name: String
        let icon: NSImage
        let count: Int
    }

    @Published var isPaused = false
    @Published var share: Double = 0
    @Published var shareText = "—"
    @Published var shareDetail = ""
    @Published var trend: [DayPoint] = []
    @Published var appRows: [AppRow] = []
    @Published var tab: Tab = .overview {
        didSet { if tab == .reminded, oldValue != .reminded { onAppsNeeded() } }
    }
    @Published var appsRange: AppsRange = .today {
        didSet { if appsRange != oldValue { onAppsNeeded() } }
    }

    var onOpenSettings: () -> Void = {}
    var onResume: () -> Void = {}
    var onPause: (PauseOption) -> Void = { _ in }
    var onAppsNeeded: () -> Void = {}
}
