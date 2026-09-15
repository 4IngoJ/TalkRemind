import AppKit

/// Shown two ways: automatically, blocking, once the trial has run out
/// (`forced: true` — the reason nudging stopped, explained); and on demand
/// from the menu bar's "Lizenz…" item at any time (`forced: false` — a
/// lighter, informational view of the same status). The same
/// `LicenseSectionView` backs both, and also appears inline in
/// Settings → Lizenz, so every entry point ends up at identical controls.
final class LicenseGateWindowController: NSWindowController {
    init(forced: Bool) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 260),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let windowTitle = forced ? L10n.t(.licenseGateTitle) : L10n.t(.licenseSectionTitle)
        window.title = windowTitle
        window.center()
        super.init(window: window)

        guard let content = window.contentView else { return }

        let icon = NSImageView(frame: NSRect(x: (380 - 40) / 2, y: 260 - 60, width: 40, height: 40))
        icon.image = NSImage(systemSymbolName: forced ? "mic.slash.circle" : "checkmark.seal", accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        icon.symbolConfiguration = .init(pointSize: 32, weight: .regular)
        content.addSubview(icon)

        let title = NSTextField(labelWithString: windowTitle)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.alignment = .center
        title.frame = NSRect(x: 20, y: 260 - 96, width: 340, height: 20)
        content.addSubview(title)

        var sectionTop: CGFloat = 260 - 116
        if forced {
            let message = NSTextField(wrappingLabelWithString: String(format: L10n.t(.licenseGateMessageFormat), Int(LicenseManager.trialLength / 86400)))
            message.font = .systemFont(ofSize: 12)
            message.textColor = .secondaryLabelColor
            message.alignment = .center
            message.frame = NSRect(x: 20, y: 260 - 156, width: 340, height: 56)
            content.addSubview(message)
            sectionTop = 260 - 156
        }

        let section = LicenseSectionView(frame: NSRect(x: 20, y: 8, width: 340, height: sectionTop - 8))
        content.addSubview(section)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
