import AppKit
import TalkRemindCore

/// Presents nudges per F-STY. Etappe 1/2 scope: only `.notable` (Merklich)
/// is a real visible panel; `.subtle` reuses the existing status-item
/// flash. `.textfield` and `.screenBlock` are logged as "not yet
/// implemented" rather than silently doing nothing, so the gap is visible
/// in the log rather than hidden — see docs/PROGRESS.md.
final class NudgePresenter {
    private var activePanel: NSPanel?
    private let hints = [
        "Diktieren statt weitertippen",
        "Deine Diktier-App wartet",
        "Das ginge auch per Stimme",
        "Sprechen wäre hier schneller"
    ]

    func present(style: NudgeStyle, bundleID: String, hotkeyHint: String, onDismiss: (() -> Void)? = nil) {
        switch style {
        case .subtle:
            TLog.debug(.nudge, "presenting .subtle (status item flash only)")
        case .notable:
            presentNotable(hotkeyHint: hotkeyHint, onDismiss: onDismiss)
        case .textfield:
            TLog.warning(.nudge, "style .textfield requested but not yet implemented — falling back to .notable per F-STY-3 fallback rule")
            presentNotable(hotkeyHint: hotkeyHint, onDismiss: onDismiss)
        case .screenBlock:
            TLog.warning(.nudge, "style .screenBlock requested but not yet implemented (Etappe 4) — falling back to .notable")
            presentNotable(hotkeyHint: hotkeyHint, onDismiss: onDismiss)
        }
    }

    private func presentNotable(hotkeyHint: String, onDismiss: (() -> Void)?) {
        activePanel?.close()

        guard let screen = NSScreen.main else { return }
        let panelWidth: CGFloat = 340
        let panelHeight: CGFloat = 56
        let originX = screen.frame.midX - panelWidth / 2
        let originY = screen.frame.maxY - 60 // just under the menu bar

        let panel = NSPanel(
            contentRect: NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true // F-STY-5: never steals focus or input
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .utilityWindow

        let container = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight))
        container.material = .hudWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 12
        container.layer?.masksToBounds = true

        let label = NSTextField(labelWithString: "🎙️ \(hints.randomElement() ?? hints[0]) — \(hotkeyHint)")
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.frame = NSRect(x: 12, y: 0, width: panelWidth - 24, height: panelHeight)
        container.addSubview(label)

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
}
