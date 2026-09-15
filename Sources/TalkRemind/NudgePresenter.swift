import AppKit
import TalkRemindCore

/// Presents nudges per F-STY. All four styles are now real:
/// - `.subtle` — status item flash only (StatusItemController)
/// - `.notable` — the HUD panel (F-STY-2)
/// - `.textfield` — caret-anchored hint, falls back to `.notable` when no
///   plausible caret position is available (F-STY-3, mandatory fallback)
/// - `.screenBlock` — full-screen dimmed overlay with the F-SBK safety
///   rules (F-STY-4)
final class NudgePresenter {
    private var activePanel: NSPanel?
    private var screenBlockPanels: [NSPanel] = []
    private var screenBlockWatchdog: DispatchWorkItem?
    private var globalEscMonitor: Any?
    private var localEscMonitor: Any?
    private var lastScreenBlockAt: Date? // F-SBK-6: max 1 per 30 min, independent of the configured minGap

    private let hints = [
        "Diktieren statt weitertippen",
        "Deine Diktier-App wartet",
        "Das ginge auch per Stimme",
        "Sprechen wäre hier schneller",
        "Kurz innehalten und sprechen?",
        "Stimme statt Tastatur?",
        "Das könntest du auch diktieren",
        "Zeit für die Diktier-App",
        "Sprich es einfach",
        "Tastatur pausieren, Stimme nutzen",
        "Schneller per Diktat",
        "Deine Hände könnten Pause machen"
    ]

    func present(style: NudgeStyle, bundleID: String, hotkeyHint: String, caretBounds: CGRect?, onDismiss: (() -> Void)? = nil) {
        switch style {
        case .subtle:
            TLog.debug(.nudge, "presenting .subtle (status item flash only)")
        case .notable:
            presentNotable(hotkeyHint: hotkeyHint, onDismiss: onDismiss)
        case .textfield:
            presentTextfield(hotkeyHint: hotkeyHint, caretBounds: caretBounds, onDismiss: onDismiss)
        case .screenBlock:
            presentScreenBlock(hotkeyHint: hotkeyHint, onDismiss: onDismiss)
        }
    }

    // MARK: - Merklich (F-STY-2)

    private func presentNotable(hotkeyHint: String, onDismiss: (() -> Void)?) {
        activePanel?.close()

        guard let screen = NSScreen.main else { return }
        let panelWidth: CGFloat = 340
        let panelHeight: CGFloat = 56
        let originX = screen.frame.midX - panelWidth / 2
        let originY = screen.frame.maxY - 60

        let panel = makeBasePanel(frame: NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight))
        let container = hudContainer(size: panel.frame.size, text: "🎙️ \(hints.randomElement() ?? hints[0]) — \(hotkeyHint)")
        panel.contentView = container
        panel.orderFrontRegardless()
        activePanel = panel

        TLog.notice(.nudge, "notable panel shown", fields: ["hotkeyHint": hotkeyHint])

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self, weak panel] in
            panel?.close()
            if self?.activePanel === panel { self?.activePanel = nil }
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
    private func presentTextfield(hotkeyHint: String, caretBounds: CGRect?, onDismiss: (() -> Void)?) {
        guard let bounds = caretBounds, isPlausible(bounds) else {
            TLog.warning(.nudge, "style .textfield: no plausible caret position — falling back to .notable per F-STY-3")
            presentNotable(hotkeyHint: hotkeyHint, onDismiss: onDismiss)
            return
        }

        activePanel?.close()

        // AX bounds are in top-left-origin global coordinates; AppKit
        // screen coordinates are bottom-left-origin relative to the
        // primary screen. Convert using the primary screen's height.
        guard let primaryScreenHeight = NSScreen.screens.first?.frame.height else {
            presentNotable(hotkeyHint: hotkeyHint, onDismiss: onDismiss)
            return
        }
        let panelWidth: CGFloat = 260
        let panelHeight: CGFloat = 28
        let appKitY = primaryScreenHeight - bounds.origin.y - bounds.height - panelHeight - 4
        let originX = bounds.origin.x
        let originY = appKitY

        let panel = makeBasePanel(frame: NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight))
        let container = hudContainer(size: panel.frame.size, text: "🎙️ \(hotkeyHint)", fontSize: 11, cornerRadius: 6)
        panel.contentView = container
        panel.orderFrontRegardless()
        activePanel = panel

        TLog.notice(.nudge, "textfield panel shown", fields: ["hotkeyHint": hotkeyHint, "x": String(format: "%.0f", originX), "y": String(format: "%.0f", originY)])

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self, weak panel] in
            panel?.close()
            if self?.activePanel === panel { self?.activePanel = nil }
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

    // MARK: - ScreenBlock (F-STY-4, safety rules F-SBK-1..7)

    private func presentScreenBlock(hotkeyHint: String, onDismiss: (() -> Void)?) {
        // F-SBK-6: hard cap independent of the configured minGap — checked
        // here, in the presentation layer, because it's a UI safety rule,
        // not a trigger-decision rule (TriggerEvaluator already decided
        // to nudge; this only governs whether ScreenBlock specifically is
        // allowed to render, or must fall back).
        if let last = lastScreenBlockAt, Date().timeIntervalSince(last) < 1800 {
            TLog.warning(.nudge, "ScreenBlock requested within 30min of the last one — falling back to .notable (F-SBK-6)")
            presentNotable(hotkeyHint: hotkeyHint, onDismiss: onDismiss)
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
            let label = NSTextField(labelWithString: "🎙️ \(hotkeyHint)")
            label.font = .systemFont(ofSize: 28, weight: .semibold)
            label.textColor = .white
            label.alignment = .center
            label.sizeToFit()
            label.frame = NSRect(
                x: (screen.frame.width - label.frame.width) / 2,
                y: (screen.frame.height - label.frame.height) / 2,
                width: label.frame.width, height: label.frame.height
            )
            container.addSubview(label)

            let sub = NSTextField(labelWithString: "Klicken oder Esc zum Schließen — löst sich in 10s von selbst auf")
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

    private func hudContainer(size: NSSize, text: String, fontSize: CGFloat = 13, cornerRadius: CGFloat = 12) -> NSView {
        let container = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        container.material = .hudWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = cornerRadius
        container.layer?.masksToBounds = true

        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: fontSize, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.frame = NSRect(x: 8, y: 0, width: size.width - 16, height: size.height)
        container.addSubview(label)
        return container
    }
}

/// A transparent view that exists only to catch mouse clicks and forward
/// them, since the ScreenBlock panel itself has `ignoresMouseEvents = false`
/// but AppKit needs a responder in the view hierarchy to route the click to.
private final class ClickToDismissView: NSView {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
}
