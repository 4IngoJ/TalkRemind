import AppKit
import UserNotifications
import TalkRemindCore

/// Presents nudges per F-STY. All four styles are now real:
/// - `.subtle` — status item flash only (StatusItemController)
/// - `.notable` — a real macOS system notification banner (F-STY-2), so it
///   looks and behaves like every other app's notification instead of a
///   custom HUD
/// - `.textfield` — caret-anchored hint, falls back to `.notable` when no
///   plausible caret position is available (F-STY-3, mandatory fallback)
/// - `.screenBlock` — full-screen dimmed overlay with the F-SBK safety
///   rules (F-STY-4)
final class NudgePresenter {
    /// Same crash guard as `WeeklySummaryScheduler`: `UNUserNotificationCenter`
    /// aborts the process for an unsigned `swift run` build with no real
    /// bundle identifier, so `.notable` falls back to the old HUD panel there.
    private let hasRealAppBundle = Bundle.main.bundleIdentifier != nil
    private var activePanel: NSPanel?
    private var screenBlockPanels: [NSPanel] = []
    private var screenBlockWatchdog: DispatchWorkItem?
    private var globalEscMonitor: Any?
    private var localEscMonitor: Any?
    private var lastScreenBlockAt: Date? // F-SBK-6: max 1 per 30 min, independent of the configured minGap

    /// V5: "Esc" while a Merklich/Textfield nudge is visible snoozes this
    /// app for 30 minutes; a second Esc within `escalationWindow` of the
    /// first escalates to "for the rest of today." No mouse needed —
    /// the whole point is that the hands never leave the keyboard.
    var onSnooze: ((String, TimeInterval, String) -> Void)?
    private var quickEscMonitor: Any?
    private var quickEscBundleID: String?
    private var awaitingEscalationEsc = false
    private let escalationWindow: TimeInterval = 1.5

    private let hintKeys: [L10n.Key] = [
        .hint1, .hint2, .hint3, .hint4, .hint5, .hint6, .hint7, .hint8, .hint9, .hint10, .hint11, .hint12
    ]
    private var hints: [String] { hintKeys.map(L10n.t) }

    func present(style: NudgeStyle, bundleID: String, hotkeyHint: String, caretBounds: CGRect?, onDismiss: (() -> Void)? = nil) {
        // Callers run on KeystrokeTap's background dispatch queue, but
        // NSPanel/NSWindow must only be touched from the main thread —
        // creating one off-main throws NSInternalInconsistencyException
        // and aborts. This is the single choke point all four styles funnel
        // through, so hopping here covers every call site at once.
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.present(style: style, bundleID: bundleID, hotkeyHint: hotkeyHint, caretBounds: caretBounds, onDismiss: onDismiss)
            }
            return
        }
        switch style {
        case .subtle:
            TLog.debug(.nudge, "presenting .subtle (status item flash only)")
        case .notable:
            presentNotable(hotkeyHint: hotkeyHint, bundleID: bundleID, onDismiss: onDismiss)
        case .textfield:
            presentTextfield(hotkeyHint: hotkeyHint, bundleID: bundleID, caretBounds: caretBounds, onDismiss: onDismiss)
        case .screenBlock:
            presentScreenBlock(hotkeyHint: hotkeyHint, bundleID: bundleID, onDismiss: onDismiss)
        }
    }

    // MARK: - Merklich (F-STY-2)

    private func presentNotable(hotkeyHint: String, bundleID: String, onDismiss: (() -> Void)?) {
        guard hasRealAppBundle else {
            TLog.warning(.nudge, ".notable wants a system notification but there's no real app bundle (swift run) — falling back to the HUD panel")
            presentNotableHUD(hotkeyHint: hotkeyHint, bundleID: bundleID, onDismiss: onDismiss)
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "TalkRemind"
        content.subtitle = hotkeyHint
        content.body = hints.randomElement() ?? hints[0]
        let request = UNNotificationRequest(identifier: "nudge-\(UUID().uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                TLog.error(.nudge, "notable system notification failed", fields: ["error": String(describing: error)])
            }
        }
        installQuickEscMonitor(bundleID: bundleID)
        TLog.notice(.nudge, "notable system notification sent", fields: ["hotkeyHint": hotkeyHint])

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.teardownQuickEscMonitorUnlessAwaitingEscalation(bundleID: bundleID)
            onDismiss?()
        }
    }

    /// Pre-V0.9 HUD panel, kept only as the `.notable` fallback for unsigned
    /// `swift run` builds where `UNUserNotificationCenter` would crash.
    private func presentNotableHUD(hotkeyHint: String, bundleID: String, onDismiss: (() -> Void)?) {
        activePanel?.close()

        guard let screen = NSScreen.main else { return }
        let panelWidth: CGFloat = 340
        let panelHeight: CGFloat = 56
        let originX = screen.frame.midX - panelWidth / 2
        // visibleFrame, not frame: frame.maxY is the physical top of the
        // display, so anchoring there put the panel's upper half behind the
        // menu bar — and on a notched Mac directly behind the notch, since
        // it's horizontally centered. visibleFrame.maxY starts below both.
        let originY = screen.visibleFrame.maxY - panelHeight - 12

        let panel = makeBasePanel(frame: NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight))
        let container = hudContainer(size: panel.frame.size, text: hints.randomElement() ?? hints[0], hotkeyHint: hotkeyHint, showEscHint: true)
        panel.contentView = container
        panel.orderFrontRegardless()
        activePanel = panel
        installQuickEscMonitor(bundleID: bundleID)

        TLog.notice(.nudge, "notable panel shown", fields: ["hotkeyHint": hotkeyHint])

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self, weak panel] in
            panel?.close()
            if self?.activePanel === panel { self?.activePanel = nil }
            self?.teardownQuickEscMonitorUnlessAwaitingEscalation(bundleID: bundleID)
            onDismiss?()
        }
    }

    // MARK: - Textfield (F-STY-3)

    /// The 120ms "does a plausible position exist" window from
    /// erkennungsdynamik.md §6 collapses to a synchronous plausibility
    /// check here: by the time `present` is called, `caretBounds` was
    /// already fetched during this same trigger evaluation (RunCoordinator
    /// passes through whatever FocusProbe had cached), so there's nothing
    /// left to wait on — only to judge as plausible or not.
    private func presentTextfield(hotkeyHint: String, bundleID: String, caretBounds: CGRect?, onDismiss: (() -> Void)?) {
        guard let bounds = caretBounds, isPlausible(bounds) else {
            TLog.warning(.nudge, "style .textfield: no plausible caret position — falling back to .notable per F-STY-3")
            presentNotable(hotkeyHint: hotkeyHint, bundleID: bundleID, onDismiss: onDismiss)
            return
        }

        activePanel?.close()

        // AX bounds are in top-left-origin global coordinates; AppKit
        // screen coordinates are bottom-left-origin relative to the
        // primary screen. Convert using the primary screen's height.
        guard let primaryScreenHeight = NSScreen.screens.first?.frame.height else {
            presentNotable(hotkeyHint: hotkeyHint, bundleID: bundleID, onDismiss: onDismiss)
            return
        }
        let panelWidth: CGFloat = 260
        let panelHeight: CGFloat = 28
        let appKitY = primaryScreenHeight - bounds.origin.y - bounds.height - panelHeight - 4
        let originX = bounds.origin.x
        let originY = appKitY

        let panel = makeBasePanel(frame: NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight))
        let container = hudContainer(size: panel.frame.size, text: nil, hotkeyHint: hotkeyHint, fontSize: 11, cornerRadius: 6, showEscHint: true)
        panel.contentView = container
        panel.orderFrontRegardless()
        activePanel = panel
        installQuickEscMonitor(bundleID: bundleID)

        TLog.notice(.nudge, "textfield panel shown", fields: ["hotkeyHint": hotkeyHint, "x": String(format: "%.0f", originX), "y": String(format: "%.0f", originY)])

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self, weak panel] in
            panel?.close()
            if self?.activePanel === panel { self?.activePanel = nil }
            self?.teardownQuickEscMonitorUnlessAwaitingEscalation(bundleID: bundleID)
            onDismiss?()
        }
    }

    /// A caret rect is implausible if it has no area, or if its origin
    /// falls entirely outside every connected screen — both signs the AX
    /// call returned garbage rather than a real position.
    private func isPlausible(_ rect: CGRect) -> Bool {
        guard rect.width > 0, rect.height > 0, rect.width < 4000, rect.height < 4000 else { return false }
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return false }
        // Convert to AppKit space for the screen containment check.
        let converted = CGPoint(x: rect.origin.x, y: primaryHeight - rect.origin.y)
        return NSScreen.screens.contains { $0.frame.insetBy(dx: -50, dy: -50).contains(converted) }
    }

    // MARK: - V5: Esc-driven snooze for Merklich/Textfield

    /// Installs a short-lived global Esc monitor while a Merklich/Textfield
    /// nudge is visible. First Esc: dismiss + snooze this app 30 minutes.
    /// A second Esc within `escalationWindow` of the first — even after the
    /// panel is already gone — escalates to "for the rest of today," since
    /// `onSnooze` just overwrites `snoozedUntil[bundleID]` with the later
    /// date either way.
    private func installQuickEscMonitor(bundleID: String) {
        quickEscMonitor.map(NSEvent.removeMonitor)
        quickEscBundleID = bundleID
        awaitingEscalationEsc = false

        quickEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.quickEscBundleID == bundleID else { return } // kVK_Escape
            self.handleQuickEsc(bundleID: bundleID)
        }
    }

    private func handleQuickEsc(bundleID: String) {
        if awaitingEscalationEsc {
            TLog.notice(.nudge, "second Esc — snoozing app for the rest of today", fields: ["bundleID": bundleID])
            let endOfDay = Calendar.current.dateInterval(of: .day, for: Date())?.end ?? Date().addingTimeInterval(4 * 3600)
            onSnooze?(bundleID, endOfDay.timeIntervalSinceNow, "Für heute")
            teardownQuickEscMonitor()
        } else {
            activePanel?.close()
            activePanel = nil
            TLog.notice(.nudge, "Esc — snoozing app for 30 minutes", fields: ["bundleID": bundleID])
            onSnooze?(bundleID, 1800, "30 Minuten")
            awaitingEscalationEsc = true
            DispatchQueue.main.asyncAfter(deadline: .now() + escalationWindow) { [weak self] in
                guard let self, self.quickEscBundleID == bundleID else { return }
                self.teardownQuickEscMonitor()
            }
        }
    }

    private func teardownQuickEscMonitor() {
        quickEscMonitor.map(NSEvent.removeMonitor)
        quickEscMonitor = nil
        quickEscBundleID = nil
        awaitingEscalationEsc = false
    }

    /// Called when a panel's own auto-dismiss timer fires. If the user
    /// never pressed Esc, the monitor must come down here — otherwise it
    /// stays attached to the whole system indefinitely, and the next
    /// unrelated Esc press anywhere (closing Spotlight, dismissing a sheet)
    /// would be misread as "snooze this app," long after the nudge is gone.
    /// If Esc WAS pressed, `awaitingEscalationEsc` is true and its own
    /// short-lived timer (see `handleQuickEsc`) owns the teardown instead.
    private func teardownQuickEscMonitorUnlessAwaitingEscalation(bundleID: String) {
        guard quickEscBundleID == bundleID, !awaitingEscalationEsc else { return }
        teardownQuickEscMonitor()
    }

    // MARK: - ScreenBlock (F-STY-4, safety rules F-SBK-1..7)

    private func presentScreenBlock(hotkeyHint: String, bundleID: String, onDismiss: (() -> Void)?) {
        // F-SBK-6: hard cap independent of the configured minGap — checked
        // here, in the presentation layer, because it's a UI safety rule,
        // not a trigger-decision rule (TriggerEvaluator already decided
        // to nudge; this only governs whether ScreenBlock specifically is
        // allowed to render, or must fall back).
        if let last = lastScreenBlockAt, Date().timeIntervalSince(last) < 1800 {
            TLog.warning(.nudge, "ScreenBlock requested within 30min of the last one — falling back to .notable (F-SBK-6)")
            presentNotable(hotkeyHint: hotkeyHint, bundleID: bundleID, onDismiss: onDismiss)
            return
        }

        dismissScreenBlock() // in case one is somehow still up
        lastScreenBlockAt = Date()

        // F-SBK-1: the resolution timer is armed BEFORE anything is shown,
        // not after — so a failure to show correctly can't leave the
        // watchdog unset.
        let watchdog = DispatchWorkItem { [weak self] in
            TLog.notice(.nudge, "ScreenBlock auto-resolved after 10s (F-SBK-1)")
            self?.dismissScreenBlock()
            onDismiss?()
        }
        screenBlockWatchdog = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0, execute: watchdog)

        for screen in NSScreen.screens {
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .screenSaver // above the menu bar and everything else, deliberately louder than .notable/.textfield
            panel.isOpaque = false
            panel.backgroundColor = NSColor.black.withAlphaComponent(0.55)
            panel.hasShadow = false
            panel.ignoresMouseEvents = false // F-SBK-2: click anywhere dismisses
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.setFrame(screen.frame, display: true)

            let container = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            let label = NSTextField(labelWithString: hotkeyHint)
            label.font = .systemFont(ofSize: 26, weight: .semibold)
            label.textColor = .white
            label.alignment = .center
            label.sizeToFit()
            label.frame = NSRect(
                x: (screen.frame.width - label.frame.width) / 2,
                y: (screen.frame.height - label.frame.height) / 2,
                width: label.frame.width, height: label.frame.height
            )
            container.addSubview(label)

            let sub = NSTextField(labelWithString: L10n.t(.screenBlockSubtitle))
            sub.font = .systemFont(ofSize: 13)
            sub.textColor = NSColor.white.withAlphaComponent(0.7)
            sub.alignment = .center
            sub.sizeToFit()
            sub.frame = NSRect(
                x: (screen.frame.width - sub.frame.width) / 2,
                y: label.frame.minY - 32,
                width: sub.frame.width, height: sub.frame.height
            )
            container.addSubview(sub)

            let clickCatcher = ClickToDismissView(frame: container.bounds)
            clickCatcher.autoresizingMask = [.width, .height]
            clickCatcher.onClick = { [weak self] in
                TLog.notice(.nudge, "ScreenBlock dismissed by click (F-SBK-2)")
                self?.dismissScreenBlock()
                onDismiss?()
            }
            container.addSubview(clickCatcher, positioned: .below, relativeTo: nil)

            panel.contentView = container
            panel.orderFrontRegardless()
            screenBlockPanels.append(panel)
        }

        // F-SBK-2/F-SBK-3: Esc dismisses immediately via a global monitor
        // (works even though the panel never takes key focus) plus a local
        // one as a belt-and-suspenders measure.
        globalEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // kVK_Escape
                TLog.notice(.nudge, "ScreenBlock dismissed by Esc (F-SBK-2)")
                self?.dismissScreenBlock()
                onDismiss?()
            }
        }
        localEscMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { return nil } // swallow, handled by global monitor path above too
            return event
        }

        TLog.notice(.nudge, "ScreenBlock shown", fields: ["hotkeyHint": hotkeyHint, "screenCount": String(NSScreen.screens.count)])
    }

    /// F-SBK-2/F-SBK-4: called on click, Esc, the 10s watchdog, or an
    /// external forced-dismiss (conference app started, screen share
    /// began). Idempotent — safe to call when nothing is showing.
    func dismissScreenBlock() {
        screenBlockWatchdog?.cancel()
        screenBlockWatchdog = nil
        screenBlockPanels.forEach { $0.close() }
        screenBlockPanels.removeAll()
        if let monitor = globalEscMonitor { NSEvent.removeMonitor(monitor); globalEscMonitor = nil }
        if let monitor = localEscMonitor { NSEvent.removeMonitor(monitor); localEscMonitor = nil }
    }

    // MARK: - Shared panel building

    private func makeBasePanel(frame: NSRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true // F-STY-5: never steals focus or input
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .utilityWindow
        return panel
    }

    /// Composes the HUD/textfield nudge as icon + text + hotkey badge,
    /// mirroring the redesign's separate `Icon`/label/`Badge` layout
    /// instead of one emoji-prefixed string (docs/design-brief.md §3.1).
    private func hudContainer(size: NSSize, text: String?, hotkeyHint: String, fontSize: CGFloat = 13, cornerRadius: CGFloat = 12, showEscHint: Bool = false) -> NSView {
        let container = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        container.material = .hudWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = cornerRadius
        container.layer?.masksToBounds = true

        let iconSize: CGFloat = fontSize + 3
        let icon = NSImageView(frame: NSRect(x: 10, y: (size.height - iconSize) / 2, width: iconSize, height: iconSize))
        icon.image = NSImage(systemSymbolName: "mic", accessibilityDescription: nil)
        icon.contentTintColor = .tertiaryLabelColor
        icon.imageScaling = .scaleProportionallyDown
        container.addSubview(icon)

        let badge = badgeLabel(hotkeyHint, fontSize: max(9, fontSize - 2))
        badge.sizeToFit()
        badge.frame = badge.frame.insetBy(dx: -5, dy: -3)
        var badgeFrame = badge.frame
        badgeFrame.origin.x = size.width - badgeFrame.width - 10
        badgeFrame.origin.y = (size.height - badgeFrame.height) / 2
        badge.frame = badgeFrame
        container.addSubview(badge)

        if let text {
            let labelX = icon.frame.maxX + 6
            let labelWidth = badgeFrame.minX - labelX - 6
            let label = NSTextField(labelWithString: text)
            label.font = .systemFont(ofSize: fontSize, weight: .medium)
            label.textColor = .labelColor
            label.lineBreakMode = .byTruncatingTail
            label.frame = NSRect(x: labelX, y: 0, width: max(0, labelWidth), height: size.height)
            container.addSubview(label)
        } else {
            // Textfield style has no separate hint string — the hotkey badge is the whole message.
            var f = badge.frame
            f.origin.x = icon.frame.maxX + 6
            badge.frame = f
        }

        if showEscHint {
            let esc = NSTextField(labelWithString: "esc")
            esc.font = .monospacedSystemFont(ofSize: 9, weight: .regular)
            esc.textColor = .quaternaryLabelColor
            esc.sizeToFit()
            esc.frame = NSRect(x: size.width - esc.frame.width - 10, y: 3, width: esc.frame.width, height: esc.frame.height)
            container.addSubview(esc)
        }

        return container
    }

    private func badgeLabel(_ text: String, fontSize: CGFloat) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedSystemFont(ofSize: fontSize, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.wantsLayer = true
        label.layer?.backgroundColor = DesignTokens.surfaceSunken.cgColor
        label.layer?.cornerRadius = 4
        label.layer?.masksToBounds = true
        label.alignment = .center
        return label
    }
}

/// A transparent view that exists only to catch mouse clicks and forward
/// them, since the ScreenBlock panel itself has `ignoresMouseEvents = false`
/// but AppKit needs a responder in the view hierarchy to route the click to.
private final class ClickToDismissView: NSView {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
}
