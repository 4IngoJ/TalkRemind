import AppKit
import TalkRemindCore
import TalkRemindSensing

/// F-ONB-1..5: the four-step onboarding — what the app does, permission
/// with reasoning, confirm dictation app + hotkey, pick a nudge style.
/// Kept as one window with manually swapped page views rather than a
/// storyboard/XIB, consistent with the rest of the app (bauplan §1: no
/// Interface Builder dependency).
final class OnboardingWindowController: NSWindowController {
    private let pages: [NSView]
    private var currentPageIndex = 0
    private let nextButton = NSButton(title: L10n.t(.onboardingNext), target: nil, action: nil)
    private let backButton = NSButton(title: L10n.t(.onboardingBack), target: nil, action: nil)

    // Step 2 state
    private let permissionStatusLabel = NSTextField(labelWithString: "")

    // Step 3 state
    private let appPopup = NSPopUpButton()
    private let testResultLabel = NSTextField(wrappingLabelWithString: "")
    private var catalog: DictationAppsCatalog
    private var testAudioProbe: AudioProbe?
    private var testTimer: Timer?
    private var testDeadline: Date?
    private var testStartedAt: Date?
    private var detectedAppConfirmationLabel: NSTextField?
    private var revealAppPickerButton: NSButton?

    // Step 4 state
    private var selectedStyle: NudgeStyle = .notable

    private var onComplete: () -> Void

    init(catalog: DictationAppsCatalog, onComplete: @escaping () -> Void) {
        self.catalog = catalog
        self.onComplete = onComplete

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.t(.onboardingWindowTitle)
        window.center()

        self.pages = []
        super.init(window: window)

        let page1 = Self.makeIntroPage()
        let page2 = makePermissionPage()
        let page3 = makeDictationAppPage()
        let page4 = makeStylePage()
        setPages([page1, page2, page3, page4])

        buildChrome()
        showPage(0)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var pagesStorage: [NSView] = []
    private func setPages(_ views: [NSView]) { pagesStorage = views }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Chrome (next/back buttons, page container)

    private let pageContainer = NSView(frame: NSRect(x: 0, y: 50, width: 440, height: 270))

    /// Progress dots per docs/design-brief.md's mockup — the chrome
    /// previously had no indication of how many pages remain.
    private var dotViews: [NSView] = []

    private func buildChrome() {
        guard let content = window?.contentView else { return }
        content.addSubview(pageContainer)

        backButton.frame = NSRect(x: 20, y: 12, width: 90, height: 28)
        backButton.target = self
        backButton.action = #selector(goBack)
        content.addSubview(backButton)

        nextButton.frame = NSRect(x: 440 - 20 - 90, y: 12, width: 90, height: 28)
        nextButton.target = self
        nextButton.action = #selector(goNext)
        nextButton.keyEquivalent = "\r"
        content.addSubview(nextButton)

        let dotSize: CGFloat = 6
        let spacing: CGFloat = 6
        let totalWidth = CGFloat(pagesStorage.count) * dotSize + CGFloat(pagesStorage.count - 1) * spacing
        var x = (440 - totalWidth) / 2
        for _ in 0..<pagesStorage.count {
            let dot = NSView(frame: NSRect(x: x, y: 12 + (28 - dotSize) / 2, width: dotSize, height: dotSize))
            dot.wantsLayer = true
            dot.layer?.cornerRadius = dotSize / 2
            content.addSubview(dot)
            dotViews.append(dot)
            x += dotSize + spacing
        }
    }

    private func showPage(_ index: Int) {
        pageContainer.subviews.forEach { $0.removeFromSuperview() }
        let page = pagesStorage[index]
        page.frame = pageContainer.bounds
        pageContainer.addSubview(page)
        currentPageIndex = index
        backButton.isHidden = index == 0
        nextButton.title = index == pagesStorage.count - 1 ? L10n.t(.onboardingFinish) : L10n.t(.onboardingNext)
        for (i, dot) in dotViews.enumerated() {
            dot.layer?.backgroundColor = (i == index ? DesignTokens.accent : DesignTokens.borderStrong).cgColor
        }

        if index == 1 { refreshPermissionStatus() }
    }

    @objc private func goNext() {
        if currentPageIndex == pagesStorage.count - 1 {
            finish()
            return
        }
        showPage(currentPageIndex + 1)
    }

    @objc private func goBack() {
        guard currentPageIndex > 0 else { return }
        showPage(currentPageIndex - 1)
    }

    private func finish() {
        stopDictationTest()
        if let selectedID = catalog.apps[safe: appPopup.indexOfSelectedItem]?.bundleId {
            Preferences.chosenDictationAppBundleID = selectedID
            Preferences.chosenDictationAppHotkeyHint = catalog.apps[safe: appPopup.indexOfSelectedItem]?.defaultHotkeyHint ?? L10n.t(.dictationAppGenericFallback)
        }
        Preferences.chosenStyle = selectedStyle
        if LaunchAtLogin.isAvailable {
            LaunchAtLogin.setEnabled(launchAtLoginCheckbox.state == .on)
        }
        Preferences.onboardingCompleted = true
        TLog.notice(.app, "onboarding completed", fields: [
            "chosenApp": Preferences.chosenDictationAppBundleID ?? "none",
            "style": selectedStyle.rawValue
        ])
        window?.close()
        onComplete()
    }

    // MARK: - Page 1: Intro (F-ONB-1)

    private static func makeIntroPage() -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 270))
        let title = NSTextField(labelWithString: L10n.t(.onb0Title))
        title.font = .boldSystemFont(ofSize: 18)
        title.frame = NSRect(x: 20, y: 220, width: 400, height: 30)
        view.addSubview(title)

        let body = NSTextField(wrappingLabelWithString: "\(L10n.t(.onb0Body1))\n\n\(L10n.t(.onb0Body2))\n\n\(L10n.t(.onb0Body3))")
        body.frame = NSRect(x: 20, y: 40, width: 400, height: 170)
        body.font = .systemFont(ofSize: 13)
        view.addSubview(body)
        return view
    }

    // MARK: - Page 2: Permission (F-ONB-2)

    private func makePermissionPage() -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 270))
        let title = NSTextField(labelWithString: L10n.t(.onb1Title))
        title.font = .boldSystemFont(ofSize: 18)
        title.frame = NSRect(x: 20, y: 220, width: 400, height: 30)
        view.addSubview(title)

        let body = NSTextField(wrappingLabelWithString: "\(L10n.t(.onb1Body1))\n\n\(L10n.t(.onb1Body2))")
        body.frame = NSRect(x: 20, y: 120, width: 400, height: 100)
        body.font = .systemFont(ofSize: 13)
        view.addSubview(body)

        let grantButton = NSButton(title: L10n.t(.onb1GrantButton), target: self, action: #selector(requestPermission))
        grantButton.frame = NSRect(x: 20, y: 80, width: 200, height: 28)
        view.addSubview(grantButton)

        permissionStatusLabel.frame = NSRect(x: 20, y: 50, width: 400, height: 24)
        permissionStatusLabel.font = .systemFont(ofSize: 12)
        permissionStatusLabel.textColor = .secondaryLabelColor
        view.addSubview(permissionStatusLabel)

        return view
    }

    @objc private func requestPermission() {
        Permissions.requestAccessibilityIfNeeded()
        refreshPermissionStatus()
    }

    private func refreshPermissionStatus() {
        let trusted = Permissions.isAccessibilityTrusted()
        permissionStatusLabel.stringValue = trusted ? L10n.t(.onb1StatusGranted) : L10n.t(.onb1StatusNotGranted)
        permissionStatusLabel.textColor = trusted ? .systemGreen : .secondaryLabelColor
    }

    // MARK: - Page 3: Dictation app + hotkey (F-ONB-3)

    private func makeDictationAppPage() -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 270))
        let title = NSTextField(labelWithString: L10n.t(.onb2Title))
        title.font = .boldSystemFont(ofSize: 18)
        title.frame = NSRect(x: 20, y: 220, width: 400, height: 30)
        view.addSubview(title)

        let body = NSTextField(wrappingLabelWithString: L10n.t(.onb2Body))
        body.frame = NSRect(x: 20, y: 190, width: 400, height: 40)
        body.font = .systemFont(ofSize: 13)
        view.addSubview(body)

        for app in catalog.apps {
            let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleId) != nil
            appPopup.addItem(withTitle: installed ? "\(app.displayName)\(L10n.t(.onb2InstalledSuffix))" : app.displayName)
        }
        if appPopup.numberOfItems == 0 {
            appPopup.addItem(withTitle: L10n.t(.onb2DefaultAppName))
        }
        let installedIndices = catalog.apps.indices.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: catalog.apps[$0].bundleId) != nil }
        if let firstInstalled = installedIndices.first {
            appPopup.selectItem(at: firstInstalled)
        }

        // V9: with exactly one dictation app installed, don't make the
        // user pick from a list of eleven — just say what was found and
        // offer a way to change it, collapsed by default.
        appPopup.frame = NSRect(x: 20, y: 155, width: 300, height: 26)
        if installedIndices.count == 1 {
            let confirmedLabel = NSTextField(labelWithString: String(format: L10n.t(.onb2SingleAppConfirmedFormat), catalog.apps[installedIndices[0]].displayName))
            confirmedLabel.font = .systemFont(ofSize: 13, weight: .medium)
            confirmedLabel.frame = NSRect(x: 20, y: 158, width: 260, height: 20)
            view.addSubview(confirmedLabel)
            detectedAppConfirmationLabel = confirmedLabel

            let changeButton = NSButton(title: L10n.t(.onb2ChooseOtherApp), target: self, action: #selector(revealAppPicker))
            changeButton.bezelStyle = .inline
            changeButton.frame = NSRect(x: 285, y: 155, width: 135, height: 24)
            view.addSubview(changeButton)
            revealAppPickerButton = changeButton

            appPopup.isHidden = true
        }
        view.addSubview(appPopup)

        let testButton = NSButton(title: L10n.t(.onb2TestButton), target: self, action: #selector(startDictationTest))
        testButton.frame = NSRect(x: 20, y: 115, width: 160, height: 28)
        view.addSubview(testButton)

        testResultLabel.frame = NSRect(x: 20, y: 40, width: 400, height: 65)
        testResultLabel.font = .systemFont(ofSize: 12)
        testResultLabel.textColor = .secondaryLabelColor
        testResultLabel.stringValue = L10n.t(.onb2TestNotConfirmed)
        view.addSubview(testResultLabel)

        return view
    }

    @objc private func revealAppPicker() {
        appPopup.isHidden = false
        detectedAppConfirmationLabel?.isHidden = true
        revealAppPickerButton?.isHidden = true
    }

    @objc private func startDictationTest() {
        guard let entry = catalog.apps[safe: appPopup.indexOfSelectedItem] else { return }
        stopDictationTest()

        let probe = AudioProbe()
        testAudioProbe = probe
        let startedAt = Date()
        testStartedAt = startedAt
        testDeadline = startedAt.addingTimeInterval(20)
        testResultLabel.textColor = .secondaryLabelColor
        testResultLabel.stringValue = String(format: L10n.t(.onb2LoadingFormat), entry.displayName)

        testTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            guard let deadline = self.testDeadline else { timer.invalidate(); return }

            let holders = probe.currentInputProcesses().compactMap(\.bundleID)
            if holders.contains(entry.bundleId) {
                let elapsed = Date().timeIntervalSince(startedAt)
                TLog.notice(.dictation, "onboarding test: confirmed via Tier-3 mic occupancy", fields: ["app": entry.bundleId, "elapsedSeconds": String(format: "%.1f", elapsed)])
                self.testResultLabel.stringValue = Self.successMessage(appName: entry.displayName, elapsedSeconds: elapsed)
                self.testResultLabel.textColor = .systemGreen
                self.stopDictationTest()
                return
            }

            if Date() >= deadline {
                TLog.warning(.dictation, "onboarding test: not confirmed within 20s", fields: ["app": entry.bundleId])
                self.testResultLabel.stringValue = L10n.t(.onb2TimeoutMessage)
                self.testResultLabel.textColor = .systemOrange
                self.stopDictationTest()
            }
        }
    }

    /// V10: turn a bare "erkannt" into a first, real success moment — the
    /// numbers are estimates (we only observe how long the microphone was
    /// held, not a transcript), so they're labeled as such rather than
    /// presented as measured fact. Speaking-rate and typing-rate constants
    /// are literature defaults (erkennungsdynamik.md / Stanford 2016);
    /// F-STAT-2 replaces both with the person's own measured speeds once
    /// enough real usage exists.
    private static func successMessage(appName: String, elapsedSeconds: TimeInterval) -> String {
        let assumedSpeakingWordsPerSecond = 2.3 // ~140 wpm
        let assumedTypingWordsPerSecond = 0.67  // ~40 wpm
        let estimatedWords = max(1, Int((elapsedSeconds * assumedSpeakingWordsPerSecond).rounded()))
        let typingSeconds = Double(estimatedWords) / assumedTypingWordsPerSecond
        return String(format: L10n.t(.onb2SuccessMessageFormat), appName, elapsedSeconds, estimatedWords, typingSeconds)
    }

    private func stopDictationTest() {
        testTimer?.invalidate()
        testTimer = nil
        testAudioProbe = nil
        testDeadline = nil
        testStartedAt = nil
    }

    // MARK: - Page 4: Style (F-ONB-1 step 4)

    private func makeStylePage() -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 270))
        let title = NSTextField(labelWithString: L10n.t(.onb3Title))
        title.font = .boldSystemFont(ofSize: 18)
        title.frame = NSRect(x: 20, y: 220, width: 400, height: 30)
        view.addSubview(title)

        let styles: [(NudgeStyle, String, String)] = [
            (.subtle, L10n.t(.styleSubtleName), L10n.t(.styleSubtleDesc)),
            (.notable, L10n.t(.styleNotableName), L10n.t(.styleNotableDesc)),
            (.textfield, L10n.t(.styleTextfieldName), L10n.t(.styleTextfieldDesc)),
            (.screenBlock, L10n.t(.styleScreenBlockName), L10n.t(.styleScreenBlockDesc))
        ]

        var y = 175
        let radioButtons = NSButtonCell()
        _ = radioButtons
        var buttons: [NSButton] = []
        for (style, name, description) in styles {
            let button = NSButton(radioButtonWithTitle: name, target: self, action: #selector(styleRadioChanged(_:)))
            button.frame = NSRect(x: 20, y: y, width: 120, height: 20)
            button.tag = NudgeStyle.allCases.firstIndex(of: style) ?? 0
            button.state = style == .notable ? .on : .off
            view.addSubview(button)
            buttons.append(button)

            let desc = NSTextField(labelWithString: description)
            desc.font = .systemFont(ofSize: 11)
            desc.textColor = .secondaryLabelColor
            desc.frame = NSRect(x: 150, y: y, width: 270, height: 20)
            view.addSubview(desc)

            y -= 30
        }
        styleRadioButtons = buttons

        // V2: suggested on by default — a background app that needs to be
        // started by hand after every restart won't be running when it
        // matters most.
        launchAtLoginCheckbox = NSButton(checkboxWithTitle: L10n.t(.generalLaunchAtLogin), target: nil, action: nil)
        launchAtLoginCheckbox.frame = NSRect(x: 20, y: 20, width: 250, height: 20)
        launchAtLoginCheckbox.state = .on
        launchAtLoginCheckbox.isEnabled = LaunchAtLogin.isAvailable
        if !LaunchAtLogin.isAvailable {
            launchAtLoginCheckbox.state = .off
            launchAtLoginCheckbox.title = L10n.t(.generalLaunchAtLoginUnavailableTitle)
        }
        view.addSubview(launchAtLoginCheckbox)

        return view
    }

    private var styleRadioButtons: [NSButton] = []
    private var launchAtLoginCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    @objc private func styleRadioChanged(_ sender: NSButton) {
        styleRadioButtons.forEach { $0.state = ($0 == sender) ? .on : .off }
        selectedStyle = NudgeStyle.allCases[sender.tag]
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
