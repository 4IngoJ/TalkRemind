import AppKit

/// Status line + license-key entry, reused by both the Settings "Lizenz"
/// pane and the trial-expired gate window — mirrors Sideschedule's
/// LicenseControlsView, rebuilt in plain AppKit. Rebuilds its subviews on
/// every `refresh()` rather than toggling visibility: which controls apply
/// (key field, buy button, deactivate button, retry button) varies enough
/// by status that a full rebuild is simpler than tracking partial state.
final class LicenseSectionView: NSView {
    private var observer: NSObjectProtocol?
    private let keyField = NSTextField()
    /// The generous height passed at construction — plenty for the tallest
    /// possible status (retry button + error + warning all shown at once).
    /// `refresh()` always lays out against this fixed budget, then trims
    /// its own frame down to whatever that particular status actually
    /// used, top edge held in place, so shorter statuses (the common case)
    /// don't leave a block of empty space below them.
    private let maxHeight: CGFloat

    override init(frame frameRect: NSRect) {
        maxHeight = frameRect.height
        super.init(frame: frameRect)
        observer = NotificationCenter.default.addObserver(forName: LicenseManager.stateChangedNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        observer.map(NotificationCenter.default.removeObserver)
    }

    func refresh() {
        subviews.forEach { $0.removeFromSuperview() }
        let manager = LicenseManager.shared
        var y = maxHeight - 20

        let statusLabel = NSTextField(labelWithString: statusText(manager.status))
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = statusColor(manager.status)
        statusLabel.frame = NSRect(x: 0, y: y, width: frame.width, height: 18)
        addSubview(statusLabel)
        y -= 24

        if manager.status == .licenseInvalid {
            let retryButton = NSButton(title: L10n.t(.licenseRetryButton), target: self, action: #selector(retryTapped))
            retryButton.bezelStyle = .inline
            retryButton.frame = NSRect(x: 0, y: y, width: 140, height: 24)
            addSubview(retryButton)
            y -= 28
        }

        if manager.status != .licensed {
            keyField.stringValue = ""
            keyField.placeholderString = L10n.t(.licenseKeyPlaceholder)
            keyField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            keyField.isEnabled = !manager.isActivating
            keyField.frame = NSRect(x: 0, y: y, width: frame.width - 100, height: 24)
            addSubview(keyField)

            let activateButton = NSButton(
                title: manager.isActivating ? L10n.t(.licenseActivating) : L10n.t(.licenseActivateButton),
                target: self, action: #selector(activateTapped)
            )
            activateButton.bezelStyle = .rounded
            activateButton.isEnabled = !manager.isActivating
            activateButton.frame = NSRect(x: frame.width - 90, y: y, width: 90, height: 24)
            addSubview(activateButton)
            y -= 28

            if let error = manager.activationError {
                let errorLabel = NSTextField(wrappingLabelWithString: error)
                errorLabel.font = .systemFont(ofSize: 11)
                errorLabel.textColor = DesignTokens.danger
                errorLabel.frame = NSRect(x: 0, y: y - 14, width: frame.width, height: 28)
                addSubview(errorLabel)
                y -= 28
            }

            if let warning = manager.deactivationWarning {
                let warningLabel = NSTextField(wrappingLabelWithString: warning)
                warningLabel.font = .systemFont(ofSize: 11)
                warningLabel.textColor = DesignTokens.caution
                warningLabel.frame = NSRect(x: 0, y: y - 28, width: frame.width, height: 42)
                addSubview(warningLabel)
                y -= 40
            }

            let buyButton = NSButton(title: L10n.t(.licenseBuyButtonFormat).replacingOccurrences(of: "%@", with: LemonSqueezyConfig.priceDisplay), target: self, action: #selector(buyTapped))
            buyButton.bezelStyle = .inline
            buyButton.frame = NSRect(x: 0, y: y, width: frame.width, height: 24)
            addSubview(buyButton)
        } else {
            let deactivateButton = NSButton(title: L10n.t(.licenseDeactivateButton), target: self, action: #selector(deactivateTapped))
            deactivateButton.bezelStyle = .inline
            deactivateButton.contentTintColor = .secondaryLabelColor
            deactivateButton.frame = NSRect(x: 0, y: y, width: 220, height: 24)
            addSubview(deactivateButton)
        }

        let minY = subviews.map(\.frame.minY).min() ?? 0
        let usedHeight = maxHeight - minY + 12
        let shift = maxHeight - usedHeight
        subviews.forEach { $0.frame.origin.y -= shift }
        frame = NSRect(x: frame.minX, y: frame.maxY - usedHeight, width: frame.width, height: usedHeight)
    }

    private func statusText(_ status: LicenseStatus) -> String {
        switch status {
        case .licensed: return L10n.t(.licenseActive)
        case .trial(let days) where days <= 1: return L10n.t(.licenseTrialLastDay)
        case .trial(let days): return String(format: L10n.t(.licenseTrialDaysRemainingFormat), days)
        case .trialExpired: return L10n.t(.licenseTrialExpired)
        case .licenseInvalid: return L10n.t(.licenseInvalidStatus)
        }
    }

    private func statusColor(_ status: LicenseStatus) -> NSColor {
        switch status {
        case .licensed: return DesignTokens.settled
        case .trial(let days) where days <= 1: return DesignTokens.caution
        case .trial: return .secondaryLabelColor
        case .trialExpired: return DesignTokens.danger
        case .licenseInvalid: return DesignTokens.caution
        }
    }

    @objc private func activateTapped() {
        let key = keyField.stringValue
        Task { await LicenseManager.shared.activate(key: key) }
    }

    @objc private func retryTapped() {
        Task { await LicenseManager.shared.validateStoredLicenseInBackground() }
    }

    @objc private func buyTapped() {
        NSWorkspace.shared.open(LicenseManager.checkoutURL)
    }

    @objc private func deactivateTapped() {
        let alert = NSAlert()
        alert.messageText = L10n.t(.licenseDeactivateConfirmTitle)
        alert.informativeText = L10n.t(.licenseDeactivateConfirmMessage)
        alert.addButton(withTitle: L10n.t(.licenseDeactivateButton))
        alert.addButton(withTitle: L10n.t(.cancelButton))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        LicenseManager.shared.deactivate()
    }
}
