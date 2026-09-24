import AppKit
import TalkRemindCore
import TalkRemindSensing

/// F-SET-1/F-SET-3/F-SET-4 (partial)/F-STAT-5: sensitivity slider, style
/// picker, the live replay simulator, a per-app exemption list, and data
/// export/erase. The full custom-value disclosure (individual char
/// threshold/duration/etc. sliders from F-SET-2) is deferred — see
/// PROGRESS.md; the four presets cover the common cases already.
///
/// Layout redesigned per docs/design-brief.md §3.3: a sidebar of six
/// categories instead of one long stacked column, using the same
/// "swap a content view inside a fixed container" pattern already proven in
/// `OnboardingWindowController.showPage(_:)`.
final class SettingsWindowController: NSWindowController {
    private enum Category: Int, CaseIterable {
        case general, sensitivity, style, apps, quiet, data, sync, license, developer

        var icon: String {
            switch self {
            case .sensitivity: return "slider.horizontal.3"
            case .style: return "bubble.left"
            case .apps: return "nosign"
            case .quiet: return "moon"
            case .data: return "cylinder"
            case .general: return "gearshape"
            case .license: return "checkmark.seal"
            case .developer: return "hammer"
            case .sync: return "icloud"
            }
        }
        var label: String {
            switch self {
            case .sensitivity: return L10n.t(.catSensitivity)
            case .style: return L10n.t(.catStyle)
            case .apps: return L10n.t(.catApps)
            case .quiet: return L10n.t(.catQuiet)
            case .data: return L10n.t(.catData)
            case .general: return L10n.t(.catGeneral)
            case .license: return L10n.t(.catLicense)
            case .developer: return L10n.t(.catDeveloper)
            case .sync: return L10n.t(.catSync)
            }
        }
    }

    private let database: TalkRemindDatabase?
    private var onSettingsChanged: (Settings) -> Void
    private var onPreviewStyle: (NudgeStyle) -> Void
    private var onMenuBarIconStyleChanged: () -> Void
    private let onRestartOnboarding: () -> Void
    private let onShowLiveDatabase: () -> Void
    private let cloudSync: CloudSyncCoordinator?
    private let cloudSyncCheckbox = NSButton(checkboxWithTitle: L10n.t(.syncToggle), target: nil, action: nil)
    private let cloudSyncStatusLabel = NSTextField(labelWithString: "")
    private var settings: Settings

    /// Sizing canvas: reused as the layout reference each `build*Pane()`
    /// reads (`contentContainer.bounds`/`.frame.width`/`.frame.height`) —
    /// never added to the view hierarchy itself, just resized to each
    /// category's fixed card size before that category's pane is built, so
    /// none of the seven pane builders below needed to change when the
    /// sidebar layout became a single scrolling page of cards.
    private let contentContainer = NSView()
    private let scrollView = NSScrollView()
    private let pageContent = FlippedView()
    private var accessibilityStatusLabel: NSTextField?

    private static let windowSize = NSSize(width: 680, height: 640)
    private static let pageWidth: CGFloat = windowSize.width - 32
    private static let cardPadding: CGFloat = 16
    private static let paneWidth = pageWidth - cardPadding * 2
    private static let cardGap: CGFloat = 16

    private let sensitivitySlider = NSSlider()
    private let sensitivityLabel = NSTextField(labelWithString: "")
    private let wordThresholdStepper = NSStepper()
    private let wordThresholdLabel = NSTextField(labelWithString: "")
    private let maxNudgesPerHourStepper = NSStepper()
    private let maxNudgesPerHourLabel = NSTextField(labelWithString: "")
    private var styleCards: [StyleCardView] = []
    private let simulatorResultLabel = NSTextField(wrappingLabelWithString: "")
    private let exemptTableView = NSTableView()
    private var addAppPopup = NSPopUpButton()
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: L10n.t(.generalLaunchAtLogin), target: nil, action: nil)
    private let quietHoursCheckbox = NSButton(checkboxWithTitle: L10n.t(.quietActive), target: nil, action: nil)
    private let quietHoursStartField = NSTextField()
    private let quietHoursEndField = NSTextField()
    private var languagePopup = NSPopUpButton()
    private var menuBarIconStylePopup = NSPopUpButton()

    private let presetOrder: [SensitivityPreset] = [.relaxed, .normal, .vigilant, .strict]
    /// Same fixed ratio the rest of the app already uses to turn a
    /// character count into an estimated word count (F-DICT-3 default,
    /// `Database.swift`/`OnboardingWindowController.swift`) — reused here
    /// so the word-count control and the underlying `charThreshold` stay
    /// in the same unit conversion everywhere.
    private static let charsPerWord = 5.7
    private var exemptListSorted: [String] { settings.exemptBundleIDs.sorted() }

    /// Apps currently running on this Mac that aren't already exempt —
    /// backs the "Ausgenommene Apps" add-picker (replaces the old free-text
    /// bundle-ID field per docs/design-brief.md §3.3 point 4).
    private var addableApps: [(name: String, bundleID: String, icon: NSImage)] {
        NSWorkspace.shared.runningApplications
            .compactMap { app -> (String, String, NSImage)? in
                guard let bundleID = app.bundleIdentifier, let name = app.localizedName,
                      !settings.exemptBundleIDs.contains(bundleID), app.activationPolicy == .regular else { return nil }
                return (name, bundleID, app.icon ?? (NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()))
            }
            .sorted { $0.0 < $1.0 }
    }

    /// Resolves a stored bundle ID (the exempt list persists only that —
    /// see `Settings.exemptBundleIDs`) back to a display name and icon via
    /// Launch Services. `resolved` is false when no app is registered under
    /// that bundle ID on this Mac — the entry is still exempted (matching
    /// is by bundle ID, not by whether the app is currently present), it
    /// just can't be shown with a real name/icon; the cell marks these
    /// explicitly instead of leaving it ambiguous.
    private func resolvedAppInfo(bundleID: String) -> (name: String, icon: NSImage, resolved: Bool) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return (bundleID, (NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()), false)
        }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return (name, NSWorkspace.shared.icon(forFile: url.path), true)
    }

    init(
        database: TalkRemindDatabase?, initialSettings: Settings, onSettingsChanged: @escaping (Settings) -> Void,
        onPreviewStyle: @escaping (NudgeStyle) -> Void = { _ in }, onMenuBarIconStyleChanged: @escaping () -> Void = {},
        onRestartOnboarding: @escaping () -> Void = {}, onShowLiveDatabase: @escaping () -> Void = {},
        cloudSync: CloudSyncCoordinator? = nil
    ) {
        self.database = database
        self.settings = initialSettings
        self.onSettingsChanged = onSettingsChanged
        self.onPreviewStyle = onPreviewStyle
        self.onMenuBarIconStyleChanged = onMenuBarIconStyleChanged
        self.onRestartOnboarding = onRestartOnboarding
        self.onShowLiveDatabase = onShowLiveDatabase
        self.cloudSync = cloudSync

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.windowSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.t(.settingsWindowTitle)
        window.center()
        super.init(window: window)

        buildUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Chrome: single scrolling page, Apple-System-Settings style

    private func buildUI() {
        guard let content = window?.contentView else { return }

        scrollView.frame = NSRect(origin: .zero, size: Self.windowSize)
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.documentView = pageContent
        content.addSubview(scrollView)

        rebuildPage()
    }

    /// Rebuilds the header and every category card from scratch — used on
    /// first build and again on a language change, so every string on the
    /// page (including card headers) picks up the new language at once,
    /// the same "just rebuild it" approach `showCategory` used to take per
    /// category.
    private func rebuildPage() {
        pageContent.subviews.forEach { $0.removeFromSuperview() }
        var y: CGFloat = 24

        let iconView = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        iconView.frame = NSRect(x: (Self.windowSize.width - 64) / 2, y: y, width: 64, height: 64)
        pageContent.addSubview(iconView)
        y += 72

        let titleLabel = NSTextField(labelWithString: "TalkRemind")
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.frame = NSRect(x: 0, y: y, width: Self.windowSize.width, height: 26)
        pageContent.addSubview(titleLabel)
        y += 28

        let subtitleLabel = NSTextField(labelWithString: L10n.t(.settingsWindowTitle))
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.frame = NSRect(x: 0, y: y, width: Self.windowSize.width, height: 18)
        pageContent.addSubview(subtitleLabel)
        y += 20

        let versionText = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
            .map { String(format: L10n.t(.settingsVersionFormat), $0) } ?? L10n.t(.settingsVersionDevBuild)
        let versionLabel = NSTextField(labelWithString: versionText)
        versionLabel.font = .systemFont(ofSize: 11)
        versionLabel.textColor = .tertiaryLabelColor
        versionLabel.alignment = .center
        versionLabel.frame = NSRect(x: 0, y: y, width: Self.windowSize.width, height: 14)
        pageContent.addSubview(versionLabel)
        y += 30

        for category in Category.allCases where category != .developer || Preferences.isDeveloperModeEnabled {
            let card = buildCard(for: category, y: y)
            pageContent.addSubview(card)
            y += card.frame.height + Self.cardGap
        }

        pageContent.frame = NSRect(x: 0, y: 0, width: Self.windowSize.width, height: y + 8)
    }

    /// A rounded, sunken card — icon + category label as its own header row
    /// (the card takes over the job the sidebar used to do), then the
    /// existing `build*Pane()` view underneath, sized to its own content
    /// instead of a fixed guess: `pane(for:)` is built against a tall
    /// nominal canvas (so none of the seven pane builders had to change),
    /// then measured by the topmost/bottommost subview it actually placed
    /// and shifted down into a card sized exactly to that — no per-category
    /// scrolling, no leftover empty space either.
    private func buildCard(for category: Category, y: CGFloat) -> NSView {
        let nominalHeight: CGFloat = 3000
        contentContainer.frame = NSRect(x: 0, y: 0, width: Self.paneWidth, height: nominalHeight)
        let paneView = pane(for: category)
        // Measured by visible subviews at both ends — measuring only the
        // bottom kept each pane's top margin (plus hidden views) as a large
        // gap under the card header.
        let visible = paneView.subviews.filter { !$0.isHidden }
        let minY = visible.map(\.frame.minY).min() ?? 0
        let maxY = visible.map(\.frame.maxY).max() ?? nominalHeight
        let usedHeight = maxY - minY + 8
        let shift = minY - 8
        for subview in paneView.subviews { subview.frame.origin.y -= shift }
        paneView.frame = NSRect(x: Self.cardPadding, y: Self.cardPadding, width: Self.paneWidth, height: usedHeight)

        let headerZone: CGFloat = 36
        let height = Self.cardPadding + headerZone + usedHeight + Self.cardPadding
        let card = NSView(frame: NSRect(x: 16, y: y, width: Self.pageWidth, height: height))
        card.wantsLayer = true
        card.layer?.backgroundColor = DesignTokens.surfaceSunken.cgColor
        card.layer?.cornerRadius = DesignTokens.Radius.lg
        card.layer?.borderWidth = 1
        card.layer?.borderColor = DesignTokens.borderStrong.withAlphaComponent(0.35).cgColor
        card.layer?.shadowOpacity = 0.16
        card.layer?.shadowRadius = 8
        card.layer?.shadowOffset = CGSize(width: 0, height: -3)
        card.layer?.shadowColor = NSColor.black.cgColor

        let headerIcon = NSImageView(image: NSImage(systemSymbolName: category.icon, accessibilityDescription: nil) ?? NSImage())
        headerIcon.contentTintColor = DesignTokens.accentInk
        headerIcon.frame = NSRect(x: Self.cardPadding, y: height - Self.cardPadding - 20, width: 18, height: 18)
        card.addSubview(headerIcon)

        let headerLabel = NSTextField(labelWithString: category.label)
        headerLabel.font = .boldSystemFont(ofSize: 14)
        headerLabel.frame = NSRect(x: Self.cardPadding + 24, y: height - Self.cardPadding - 22, width: Self.paneWidth - 24, height: 20)
        card.addSubview(headerLabel)

        card.addSubview(paneView)
        return card
    }

    private func pane(for category: Category) -> NSView {
        switch category {
        case .sensitivity: return buildSensitivityPane()
        case .style: return buildStylePane()
        case .apps: return buildAppsPane()
        case .quiet: return buildQuietPane()
        case .data: return buildDataPane()
        case .general: return buildGeneralPane()
        case .license: return buildLicensePane()
        case .developer: return buildDeveloperPane()
        case .sync: return buildSyncPane()
        }
    }

    private func paneDivider(in view: NSView, y: inout CGFloat) {
        let divider = NSBox(frame: NSRect(x: 0, y: y - 9, width: contentContainer.frame.width, height: 1))
        divider.boxType = .separator
        view.addSubview(divider)
        y -= 18
    }

    // MARK: - Empfindlichkeit

    private func buildSensitivityPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        sensitivitySlider.frame = NSRect(x: 0, y: y, width: view.frame.width, height: 20)
        sensitivitySlider.minValue = 0
        sensitivitySlider.maxValue = 3
        sensitivitySlider.numberOfTickMarks = 4
        sensitivitySlider.allowsTickMarkValuesOnly = true
        sensitivitySlider.target = self
        sensitivitySlider.action = #selector(sensitivityChanged)
        sensitivitySlider.doubleValue = Double(presetOrder.firstIndex(of: settings.preset) ?? 1)
        view.addSubview(sensitivitySlider)
        y -= 26

        sensitivityLabel.frame = NSRect(x: 0, y: y, width: view.frame.width, height: 20)
        sensitivityLabel.font = .systemFont(ofSize: 11)
        sensitivityLabel.textColor = .secondaryLabelColor
        view.addSubview(sensitivityLabel)
        updateSensitivityLabel()
        y -= 36

        // Alpha-testing controls: a direct word-count threshold and a
        // per-app-hour cap, both overriding whatever the four-preset
        // slider above set. Picking either switches `settings.preset` to
        // `.custom` — the slider's own position then stops being
        // meaningful until a preset is picked again, same as any other
        // "custom" escape hatch in this window.
        let wordRow = NSView(frame: NSRect(x: 0, y: y - 24, width: view.frame.width, height: 24))
        wordThresholdLabel.font = .systemFont(ofSize: 12)
        wordThresholdLabel.frame = NSRect(x: 0, y: 3, width: view.frame.width - 60, height: 18)
        wordRow.addSubview(wordThresholdLabel)
        wordThresholdStepper.minValue = 3
        wordThresholdStepper.maxValue = 60
        wordThresholdStepper.increment = 1
        wordThresholdStepper.frame = NSRect(x: view.frame.width - 19, y: 0, width: 19, height: 24)
        wordThresholdStepper.target = self
        wordThresholdStepper.action = #selector(wordThresholdChanged)
        wordThresholdStepper.integerValue = currentWordThreshold()
        wordRow.addSubview(wordThresholdStepper)
        view.addSubview(wordRow)
        y -= 30

        let capRow = NSView(frame: NSRect(x: 0, y: y - 24, width: view.frame.width, height: 24))
        maxNudgesPerHourLabel.font = .systemFont(ofSize: 12)
        maxNudgesPerHourLabel.frame = NSRect(x: 0, y: 3, width: view.frame.width - 60, height: 18)
        capRow.addSubview(maxNudgesPerHourLabel)
        maxNudgesPerHourStepper.minValue = 1
        maxNudgesPerHourStepper.maxValue = 60
        maxNudgesPerHourStepper.increment = 1
        maxNudgesPerHourStepper.frame = NSRect(x: view.frame.width - 19, y: 0, width: 19, height: 24)
        maxNudgesPerHourStepper.target = self
        maxNudgesPerHourStepper.action = #selector(maxNudgesPerHourChanged)
        maxNudgesPerHourStepper.integerValue = settings.sensitivity.maxNudgesPerAppPerHour
        capRow.addSubview(maxNudgesPerHourStepper)
        view.addSubview(capRow)
        y -= 24
        paneDivider(in: view, y: &y)

        updateWordThresholdLabel()
        updateMaxNudgesPerHourLabel()

        // Rückspiel-Simulator lives directly under the slider, deliberately
        // (V15 rationale, PROGRESS.md): it's what makes the consequence of
        // the setting visible before committing to it.
        let card = NSView(frame: NSRect(x: 0, y: y - 90, width: view.frame.width, height: 90))
        card.wantsLayer = true
        card.layer?.backgroundColor = DesignTokens.surfaceSunken.cgColor
        card.layer?.cornerRadius = DesignTokens.Radius.md
        let cardTitle = NSTextField(labelWithString: L10n.t(.replaySimulatorTitle))
        cardTitle.font = .boldSystemFont(ofSize: 12)
        cardTitle.frame = NSRect(x: 14, y: 90 - 26, width: view.frame.width - 28, height: 18)
        card.addSubview(cardTitle)
        simulatorResultLabel.frame = NSRect(x: 14, y: 10, width: view.frame.width - 28, height: 50)
        simulatorResultLabel.font = .systemFont(ofSize: 12)
        simulatorResultLabel.maximumNumberOfLines = 4
        card.addSubview(simulatorResultLabel)
        view.addSubview(card)
        refreshSimulatorResult()

        return view
    }

    @objc private func sensitivityChanged() {
        let index = Int(sensitivitySlider.doubleValue.rounded())
        let preset = presetOrder[min(max(index, 0), presetOrder.count - 1)]
        settings.preset = preset
        settings.sensitivity = preset.defaults!
        updateSensitivityLabel()
        wordThresholdStepper.integerValue = currentWordThreshold()
        maxNudgesPerHourStepper.integerValue = settings.sensitivity.maxNudgesPerAppPerHour
        updateWordThresholdLabel()
        updateMaxNudgesPerHourLabel()
        refreshSimulatorResult()
        onSettingsChanged(settings)
        TLog.notice(.settings, "sensitivity changed", fields: ["preset": preset.rawValue])
    }

    private func updateSensitivityLabel() {
        let s = settings.sensitivity
        let names = [L10n.t(.sensitivityRelaxed), L10n.t(.sensitivityNormal), L10n.t(.sensitivityVigilant), L10n.t(.sensitivityStrict)]
        let name = presetOrder.firstIndex(of: settings.preset).map { names[$0] } ?? L10n.t(.presetCustom)
        sensitivityLabel.stringValue = String(format: L10n.t(.sensitivityDescFormat), name, s.charThreshold, Int(s.minDuration), s.dailyCap)
    }

    private func currentWordThreshold() -> Int {
        max(1, Int((Double(settings.sensitivity.charThreshold) / Self.charsPerWord).rounded()))
    }

    private func updateWordThresholdLabel() {
        wordThresholdLabel.stringValue = String(format: L10n.t(.wordThresholdLabelFormat), wordThresholdStepper.integerValue)
    }

    private func updateMaxNudgesPerHourLabel() {
        maxNudgesPerHourLabel.stringValue = String(format: L10n.t(.maxNudgesPerHourLabelFormat), maxNudgesPerHourStepper.integerValue)
    }

    /// Picking a word count directly bypasses the four fixed presets — the
    /// point is instant per-run feedback for the conditioning workflow
    /// ("nudge on every ~10 typed words"), so `minDuration` drops to
    /// near-zero too rather than staying at whatever the last preset had.
    @objc private func wordThresholdChanged() {
        let words = wordThresholdStepper.integerValue
        updateWordThresholdLabel()
        settings.preset = .custom
        settings.sensitivity.charThreshold = Int((Double(words) * Self.charsPerWord).rounded())
        settings.sensitivity.minDuration = 0.5
        updateSensitivityLabel()
        refreshSimulatorResult()
        onSettingsChanged(settings)
        TLog.notice(.settings, "word threshold changed", fields: ["words": String(words), "charThreshold": String(settings.sensitivity.charThreshold)])
    }

    @objc private func maxNudgesPerHourChanged() {
        let cap = maxNudgesPerHourStepper.integerValue
        updateMaxNudgesPerHourLabel()
        settings.preset = .custom
        settings.sensitivity.maxNudgesPerAppPerHour = cap
        updateSensitivityLabel()
        onSettingsChanged(settings)
        TLog.notice(.settings, "max nudges per hour changed", fields: ["value": String(cap)])
    }

    /// F-SET-3: replays TriggerEvaluator over the last 7 days of stored
    /// typing_runs with the currently selected (not-yet-applied-live)
    /// settings, so the consequence is visible before committing to it.
    private func refreshSimulatorResult() {
        guard let database else {
            simulatorResultLabel.stringValue = L10n.t(.statsDatabaseUnavailable)
            return
        }
        let runs = database.recentTypingRuns(days: 7)
        guard !runs.isEmpty else {
            simulatorResultLabel.stringValue = L10n.t(.replaySimulatorNoData)
            return
        }
        let result = ReplaySimulator.replay(runs: runs, settings: settings)
        var text = String(format: L10n.t(.replaySimulatorResultFormat), result.daysSpanned, result.totalNudges, String(format: "%.1f", result.perDayAverage))
        if !result.byApp.isEmpty {
            let top = result.byApp.prefix(3).map { "\($0.bundleID): \($0.count)" }.joined(separator: ", ")
            text += "\n\(L10n.t(.replaySimulatorAppsPrefix)): \(top)"
        }
        simulatorResultLabel.stringValue = text
    }

    // MARK: - Hinweisstil

    private func buildStylePane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        let styles: [(NudgeStyle, String, String, String)] = [
            (.subtle, "bell", L10n.t(.styleSubtleName), L10n.t(.styleSubtleDesc)),
            (.notable, "bell.badge.fill", L10n.t(.styleNotableName), L10n.t(.styleNotableDesc)),
            (.textfield, "character.cursor.ibeam", L10n.t(.styleTextfieldName), L10n.t(.styleTextfieldDesc)),
            (.screenBlock, "rectangle.fill.on.rectangle.fill", L10n.t(.styleScreenBlockName), L10n.t(.styleScreenBlockDesc))
        ]
        let gap: CGFloat = 12
        let cardWidth = (view.frame.width - gap * 3) / 4
        let cardHeight: CGFloat = 130
        var cards: [StyleCardView] = []
        for (index, entry) in styles.enumerated() {
            let (style, icon, name, description) = entry
            let card = StyleCardView(
                frame: NSRect(x: CGFloat(index) * (cardWidth + gap), y: y - cardHeight, width: cardWidth, height: cardHeight),
                icon: icon, title: name, description: description,
                tag: NudgeStyle.allCases.firstIndex(of: style) ?? 0, target: self, action: #selector(styleCardClicked(_:))
            )
            card.setSelected(style == settings.style)
            view.addSubview(card)
            cards.append(card)
        }
        styleCards = cards
        y -= cardHeight + 16

        let previewButton = NSButton(title: L10n.t(.previewStyleButton), target: self, action: #selector(previewStyle))
        previewButton.bezelStyle = .rounded
        previewButton.frame = NSRect(x: 0, y: y - 24, width: 150, height: 26)
        view.addSubview(previewButton)

        return view
    }

    @objc private func styleCardClicked(_ sender: NSButton) {
        styleCards.forEach { $0.setSelected($0.styleTag == sender.tag) }
        let style = NudgeStyle.allCases[sender.tag]
        settings.style = style
        refreshSimulatorResult()
        onSettingsChanged(settings)
        TLog.notice(.settings, "style changed", fields: ["style": style.rawValue])
    }

    @objc private func previewStyle() {
        onPreviewStyle(settings.style)
    }

    // MARK: - Ausgenommene Apps (F-SET-4 / F-BLK-3)

    private func buildAppsPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        let caption = NSTextField(labelWithString: L10n.t(.exemptAppsCaption))
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .tertiaryLabelColor
        caption.frame = NSRect(x: 0, y: y, width: view.frame.width, height: 16)
        view.addSubview(caption)
        y -= 26

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: y - 180, width: view.frame.width - 90, height: 180))
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        exemptTableView.headerView = nil
        exemptTableView.rowHeight = 34
        exemptTableView.intercellSpacing = NSSize(width: 0, height: 2)
        if exemptTableView.tableColumns.isEmpty {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("bundleID"))
            column.width = 260
            exemptTableView.addTableColumn(column)
        }
        exemptTableView.delegate = self
        exemptTableView.dataSource = self
        exemptTableView.reloadData()
        scrollView.documentView = exemptTableView
        view.addSubview(scrollView)

        let removeButton = NSButton(title: L10n.t(.exemptAppsRemove), target: self, action: #selector(removeSelectedExemption))
        removeButton.frame = NSRect(x: view.frame.width - 80, y: y - 30, width: 80, height: 24)
        view.addSubview(removeButton)
        y -= 198

        addAppPopup = NSPopUpButton(frame: NSRect(x: 0, y: y - 28, width: view.frame.width - 100, height: 28))
        addAppPopup.bezelStyle = .rounded
        refreshAddAppPopup()
        view.addSubview(addAppPopup)

        let addButton = NSButton(title: L10n.t(.exemptAppsAdd), target: self, action: #selector(addExemption))
        addButton.bezelStyle = .rounded
        addButton.frame = NSRect(x: view.frame.width - 90, y: y - 28, width: 90, height: 28)
        view.addSubview(addButton)

        return view
    }

    private func refreshAddAppPopup() {
        addAppPopup.removeAllItems()
        let apps = addableApps
        if apps.isEmpty {
            addAppPopup.addItem(withTitle: L10n.t(.exemptAppsNoneAvailable))
            addAppPopup.isEnabled = false
            return
        }
        addAppPopup.isEnabled = true
        for app in apps {
            let item = NSMenuItem(title: app.name, action: nil, keyEquivalent: "")
            let resized = NSImage(size: NSSize(width: 16, height: 16))
            resized.lockFocus()
            app.icon.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16))
            resized.unlockFocus()
            item.image = resized
            addAppPopup.menu?.addItem(item)
        }
    }

    @objc private func addExemption() {
        let apps = addableApps
        guard addAppPopup.indexOfSelectedItem >= 0, addAppPopup.indexOfSelectedItem < apps.count else { return }
        let bundleID = apps[addAppPopup.indexOfSelectedItem].bundleID
        settings.exemptBundleIDs.insert(bundleID)
        exemptTableView.reloadData()
        refreshAddAppPopup()
        refreshSimulatorResult()
        onSettingsChanged(settings)
        TLog.notice(.settings, "exemption added", fields: ["bundleID": bundleID])
    }

    @objc private func removeSelectedExemption() {
        let row = exemptTableView.selectedRow
        guard row >= 0, row < exemptListSorted.count else { return }
        let bundleID = exemptListSorted[row]
        settings.exemptBundleIDs.remove(bundleID)
        exemptTableView.reloadData()
        refreshAddAppPopup()
        refreshSimulatorResult()
        onSettingsChanged(settings)
        TLog.notice(.settings, "exemption removed", fields: ["bundleID": bundleID])
    }

    // MARK: - Ruhezeiten (V3)

    private func buildQuietPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        let caption = NSTextField(labelWithString: L10n.t(.quietCaption))
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .tertiaryLabelColor
        caption.frame = NSRect(x: 0, y: y, width: view.frame.width, height: 16)
        view.addSubview(caption)
        y -= 26

        quietHoursCheckbox.title = L10n.t(.quietActive)
        quietHoursCheckbox.frame = NSRect(x: 0, y: y, width: 200, height: 20)
        quietHoursCheckbox.target = self
        quietHoursCheckbox.action = #selector(quietHoursChanged)
        quietHoursCheckbox.state = settings.quietHours.enabled ? .on : .off
        view.addSubview(quietHoursCheckbox)
        y -= 32

        let fromLabel = NSTextField(labelWithString: L10n.t(.quietFrom))
        fromLabel.frame = NSRect(x: 0, y: y, width: 30, height: 22)
        view.addSubview(fromLabel)
        quietHoursStartField.frame = NSRect(x: 32, y: y, width: 60, height: 22)
        quietHoursStartField.stringValue = Self.formatMinuteOfDay(settings.quietHours.startMinute)
        quietHoursStartField.target = self
        quietHoursStartField.action = #selector(quietHoursTimesChanged)
        view.addSubview(quietHoursStartField)

        let toLabel = NSTextField(labelWithString: L10n.t(.quietTo))
        toLabel.frame = NSRect(x: 104, y: y, width: 25, height: 22)
        view.addSubview(toLabel)
        quietHoursEndField.frame = NSRect(x: 134, y: y, width: 60, height: 22)
        quietHoursEndField.stringValue = Self.formatMinuteOfDay(settings.quietHours.endMinute)
        quietHoursEndField.target = self
        quietHoursEndField.action = #selector(quietHoursTimesChanged)
        view.addSubview(quietHoursEndField)

        let formatHint = NSTextField(labelWithString: L10n.t(.quietFormatHint))
        formatHint.font = .systemFont(ofSize: 10)
        formatHint.textColor = .secondaryLabelColor
        formatHint.frame = NSRect(x: 204, y: y + 2, width: 200, height: 18)
        view.addSubview(formatHint)

        return view
    }

    @objc private func quietHoursChanged() {
        settings.quietHours.enabled = quietHoursCheckbox.state == .on
        onSettingsChanged(settings)
        TLog.notice(.settings, "quiet hours toggled", fields: ["enabled": String(settings.quietHours.enabled)])
    }

    @objc private func quietHoursTimesChanged() {
        if let start = Self.parseMinuteOfDay(quietHoursStartField.stringValue) {
            settings.quietHours.startMinute = start
        } else {
            quietHoursStartField.stringValue = Self.formatMinuteOfDay(settings.quietHours.startMinute)
        }
        if let end = Self.parseMinuteOfDay(quietHoursEndField.stringValue) {
            settings.quietHours.endMinute = end
        } else {
            quietHoursEndField.stringValue = Self.formatMinuteOfDay(settings.quietHours.endMinute)
        }
        onSettingsChanged(settings)
        TLog.notice(.settings, "quiet hours times changed", fields: [
            "startMinute": String(settings.quietHours.startMinute), "endMinute": String(settings.quietHours.endMinute)
        ])
    }

    private static func formatMinuteOfDay(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    private static func parseMinuteOfDay(_ text: String) -> Int? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    // MARK: - Daten (F-STAT-5)

    private func buildSyncPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        let caption = NSTextField(wrappingLabelWithString: L10n.t(.syncCaption))
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .tertiaryLabelColor
        caption.frame = NSRect(x: 0, y: y - 30, width: view.frame.width, height: 30)
        view.addSubview(caption)
        y -= 38

        cloudSyncCheckbox.title = L10n.t(.syncToggle)
        cloudSyncCheckbox.target = self
        cloudSyncCheckbox.action = #selector(cloudSyncToggled)
        cloudSyncCheckbox.state = cloudSync?.isEnabled == true ? .on : .off
        cloudSyncCheckbox.isEnabled = CloudSyncCoordinator.isSupportedByBuild
        cloudSyncCheckbox.frame = NSRect(x: 0, y: y - 20, width: 300, height: 20)
        view.addSubview(cloudSyncCheckbox)

        let syncNowButton = NSButton(title: L10n.t(.syncNow), target: self, action: #selector(cloudSyncNow))
        syncNowButton.frame = NSRect(x: view.frame.width - 200, y: y - 22, width: 200, height: 24)
        syncNowButton.isEnabled = cloudSync?.isEnabled == true
        view.addSubview(syncNowButton)
        y -= 28

        cloudSyncStatusLabel.font = .systemFont(ofSize: 11)
        cloudSyncStatusLabel.textColor = .secondaryLabelColor
        cloudSyncStatusLabel.lineBreakMode = .byTruncatingTail
        cloudSyncStatusLabel.frame = NSRect(x: 20, y: y - 16, width: view.frame.width - 20, height: 16)
        view.addSubview(cloudSyncStatusLabel)
        refreshCloudSyncStatus()
        cloudSync?.onStatusChange = { [weak self, weak syncNowButton] in
            self?.refreshCloudSyncStatus()
            syncNowButton?.isEnabled = self?.cloudSync?.isEnabled == true
        }
        return view
    }

    private func refreshCloudSyncStatus() {
        cloudSyncStatusLabel.stringValue = cloudSync?.statusText ?? L10n.t(.syncStatusUnavailable)
        cloudSyncStatusLabel.toolTip = cloudSyncStatusLabel.stringValue
    }

    @objc private func cloudSyncToggled() {
        cloudSync?.setEnabled(cloudSyncCheckbox.state == .on)
        refreshCloudSyncStatus()
    }

    @objc private func cloudSyncNow() { cloudSync?.syncNow() }

    /// iCloud delivered newer settings from another Mac.
    func reload(settings newSettings: Settings) {
        settings = newSettings
        window?.title = L10n.t(.settingsWindowTitle)
        rebuildPage()
    }

    private func buildDeveloperPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        let caption = NSTextField(wrappingLabelWithString: L10n.t(.devCaption))
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .tertiaryLabelColor
        caption.frame = NSRect(x: 0, y: y - 16, width: view.frame.width, height: 16)
        view.addSubview(caption)
        y -= 20

        let restartButton = NSButton(title: L10n.t(.devRestartOnboarding), target: self, action: #selector(restartOnboarding))
        restartButton.frame = NSRect(x: 0, y: y - 24, width: 220, height: 24)
        view.addSubview(restartButton)

        let liveDatabaseButton = NSButton(title: L10n.t(.devOpenLiveDatabase), target: self, action: #selector(showLiveDatabase))
        liveDatabaseButton.frame = NSRect(x: 230, y: y - 24, width: 220, height: 24)
        view.addSubview(liveDatabaseButton)
        return view
    }

    @objc private func restartOnboarding() { onRestartOnboarding() }
    @objc private func showLiveDatabase() { onShowLiveDatabase() }

    private func buildDataPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        let exportCaption = NSTextField(wrappingLabelWithString: L10n.t(.dataExportCaption))
        exportCaption.font = .systemFont(ofSize: 11)
        exportCaption.textColor = .tertiaryLabelColor
        exportCaption.frame = NSRect(x: 0, y: y - 16, width: view.frame.width, height: 16)
        view.addSubview(exportCaption)
        y -= 20

        let exportJSONButton = NSButton(title: L10n.t(.dataExportJSON), target: self, action: #selector(exportJSON))
        exportJSONButton.frame = NSRect(x: 0, y: y - 24, width: 180, height: 24)
        view.addSubview(exportJSONButton)

        let exportCSVButton = NSButton(title: L10n.t(.dataExportCSV), target: self, action: #selector(exportCSV))
        exportCSVButton.frame = NSRect(x: 190, y: y - 24, width: 175, height: 24)
        view.addSubview(exportCSVButton)
        y -= 24

        paneDivider(in: view, y: &y)

        let eraseCaption = NSTextField(wrappingLabelWithString: L10n.t(.dataEraseCaption))
        eraseCaption.font = .systemFont(ofSize: 11)
        eraseCaption.textColor = .tertiaryLabelColor
        eraseCaption.frame = NSRect(x: 0, y: y - 16, width: view.frame.width, height: 16)
        view.addSubview(eraseCaption)
        y -= 20

        let eraseButton = NSButton(title: L10n.t(.dataEraseAll), target: self, action: #selector(eraseAllData))
        eraseButton.frame = NSRect(x: 0, y: y - 24, width: 180, height: 24)
        eraseButton.contentTintColor = DesignTokens.danger
        view.addSubview(eraseButton)

        return view
    }

    @objc private func exportJSON() {
        guard let database else { return }
        let data = database.exportJSON()
        saveExport(data: data, defaultName: "talkremind-export.json")
    }

    @objc private func exportCSV() {
        guard let database else { return }
        let data = Data(database.exportCSV().utf8)
        saveExport(data: data, defaultName: "talkremind-export.csv")
    }

    private func saveExport(data: Data, defaultName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url)
                TLog.notice(.stats, "export saved", fields: ["path": url.path, "bytes": String(data.count)])
            } catch {
                TLog.error(.stats, "export save failed", fields: ["error": String(describing: error)])
                self?.showError(String(format: L10n.t(.exportErrorFormat), error.localizedDescription))
            }
        }
    }

    @objc private func eraseAllData() {
        let alert = NSAlert()
        alert.messageText = L10n.t(.eraseConfirmTitle)
        alert.informativeText = cloudSync?.isEnabled == true
            ? L10n.t(.eraseConfirmMessage) + "\n\n" + L10n.t(.dataEraseEverywhereNote)
            : L10n.t(.eraseConfirmMessage)
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.t(.eraseConfirmButton))
        alert.addButton(withTitle: L10n.t(.cancelButton))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if let cloudSync { cloudSync.eraseAllData() } else { database?.eraseAllData() }
        refreshSimulatorResult()
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = L10n.t(.genericErrorTitle)
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.runModal()
    }

    // MARK: - Allgemein (V2 launch at login)

    private func buildGeneralPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        launchAtLoginCheckbox.title = ""
        launchAtLoginCheckbox.frame = NSRect(x: 0, y: 0, width: 20, height: 20)
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(launchAtLoginChanged)
        launchAtLoginCheckbox.state = LaunchAtLogin.isEnabled ? .on : .off
        launchAtLoginCheckbox.isEnabled = LaunchAtLogin.isAvailable
        settingsRow(icon: "person.crop.circle", title: L10n.t(.generalLaunchAtLogin),
                    hint: LaunchAtLogin.isAvailable ? nil : L10n.t(.generalLaunchAtLoginHint),
                    control: launchAtLoginCheckbox, in: view, y: &y)
        paneDivider(in: view, y: &y)

        let hotkeyBadge = NSTextField(labelWithString: "⌘⇧⌥P")
        hotkeyBadge.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        hotkeyBadge.textColor = .secondaryLabelColor
        hotkeyBadge.alignment = .center
        hotkeyBadge.sizeToFit()
        settingsRow(icon: "bolt.fill", title: L10n.t(.generalEmergencyHotkey), control: hotkeyBadge, in: view, y: &y)
        paneDivider(in: view, y: &y)

        languagePopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 180, height: 26))
        languagePopup.addItems(withTitles: AppLanguage.allCases.map(\.displayName))
        languagePopup.selectItem(at: AppLanguage.allCases.firstIndex(of: Preferences.language) ?? 0)
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)
        settingsRow(icon: "globe", title: L10n.t(.sectionLanguage), hint: L10n.t(.languageHint), control: languagePopup, in: view, y: &y)
        paneDivider(in: view, y: &y)

        menuBarIconStylePopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 230, height: 26))
        menuBarIconStylePopup.addItems(withTitles: MenuBarIconStyle.allCases.map(\.displayName))
        for (item, style) in zip(menuBarIconStylePopup.itemArray, MenuBarIconStyle.allCases) {
            item.image = StatusItemController.preview(of: style)
        }
        menuBarIconStylePopup.selectItem(at: MenuBarIconStyle.allCases.firstIndex(of: Preferences.menuBarIconStyle) ?? 0)
        menuBarIconStylePopup.target = self
        menuBarIconStylePopup.action = #selector(menuBarIconStyleChanged)
        settingsRow(icon: "menubar.rectangle", title: L10n.t(.sectionMenuBarIcon), control: menuBarIconStylePopup, in: view, y: &y)
        paneDivider(in: view, y: &y)

        let trusted = Permissions.isAccessibilityTrusted()
        let statusLabel = NSTextField(labelWithString: trusted ? L10n.t(.permissionGranted) : L10n.t(.permissionMissing))
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = trusted ? DesignTokens.settled : DesignTokens.danger
        statusLabel.sizeToFit()
        accessibilityStatusLabel = statusLabel
        let control: NSView
        if trusted {
            control = statusLabel
        } else {
            let openButton = NSButton(title: L10n.t(.onb1Title), target: self, action: #selector(openAccessibilitySettings))
            openButton.bezelStyle = .rounded
            openButton.frame = NSRect(x: 0, y: 0, width: 160, height: 24)
            control = openButton
        }
        settingsRow(icon: "hand.raised.fill", title: L10n.t(.sectionAccessibilityPermission), control: control, in: view, y: &y)

        return view
    }

    /// A macOS-System-Settings-style row: a small icon in a tinted rounded
    /// chip, a label (with an optional secondary hint line underneath), and
    /// a trailing, vertically-centered control — used throughout the
    /// General pane instead of ad hoc label+control pairs, per feedback
    /// that this pane should look more deliberately designed.
    private func settingsRow(icon: String, title: String, hint: String? = nil, control: NSView, in view: NSView, y: inout CGFloat) {
        let rowHeight: CGFloat = hint == nil ? 40 : 52
        let top = y

        let chip = NSView(frame: NSRect(x: 0, y: top - rowHeight + (rowHeight - 26) / 2, width: 26, height: 26))
        let iconView = NSImageView(image: NSImage(systemSymbolName: icon, accessibilityDescription: nil) ?? NSImage())
        iconView.contentTintColor = DesignTokens.accentInk
        iconView.frame = NSRect(x: 5, y: 5, width: 16, height: 16)
        chip.addSubview(iconView)
        view.addSubview(chip)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        let titleY = hint == nil ? top - rowHeight / 2 - 9 : top - 18
        titleLabel.frame = NSRect(x: 36, y: titleY, width: view.frame.width - 36 - control.frame.width - 12, height: 18)
        view.addSubview(titleLabel)

        if let hint {
            let hintLabel = NSTextField(labelWithString: hint)
            hintLabel.font = .systemFont(ofSize: 10)
            hintLabel.textColor = .tertiaryLabelColor
            hintLabel.frame = NSRect(x: 36, y: top - rowHeight + 6, width: view.frame.width - 36, height: 14)
            view.addSubview(hintLabel)
        }

        control.frame.origin = NSPoint(x: view.frame.width - control.frame.width, y: top - rowHeight / 2 - control.frame.height / 2)
        view.addSubview(control)

        y -= rowHeight
    }

    @objc private func openAccessibilitySettings() {
        guard let url = Permissions.accessibilitySettingsURL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func launchAtLoginChanged() {
        let enabled = launchAtLoginCheckbox.state == .on
        let succeeded = LaunchAtLogin.setEnabled(enabled)
        if !succeeded {
            launchAtLoginCheckbox.state = enabled ? .off : .on // revert the checkbox to match reality
        }
    }

    /// Changing this rebuilds the whole page rather than just re-reading
    /// labels in place — simplest way to guarantee every string on screen
    /// (card headers included) picks up the new language immediately.
    @objc private func languageChanged() {
        Preferences.language = AppLanguage.allCases[languagePopup.indexOfSelectedItem]
        TLog.notice(.settings, "language changed", fields: ["language": Preferences.language.rawValue])
        window?.title = L10n.t(.settingsWindowTitle)
        rebuildPage()
        cloudSync?.settingsDidChange()
    }

    @objc private func menuBarIconStyleChanged() {
        Preferences.menuBarIconStyle = MenuBarIconStyle.allCases[menuBarIconStylePopup.indexOfSelectedItem]
        TLog.notice(.settings, "menu bar icon style changed", fields: ["style": Preferences.menuBarIconStyle.rawValue])
        onMenuBarIconStyleChanged()
    }

    // MARK: - Lizenz

    private func buildLicensePane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24

        let section = LicenseSectionView(frame: NSRect(x: 0, y: y - 220, width: view.frame.width, height: 220))
        view.addSubview(section)

        return view
    }
}

extension SettingsWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { exemptListSorted.count }

    /// One row = the app's real icon and display name (resolved via
    /// `resolvedAppInfo`), with the bundle ID underneath in small type —
    /// replaces the earlier plain-bundle-ID row, which was accurate but
    /// unreadable at a glance.
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let bundleID = exemptListSorted[safe: row] else { return nil }
        let info = resolvedAppInfo(bundleID: bundleID)

        let identifier = NSUserInterfaceItemIdentifier("exemptAppCell")
        let container = tableView.makeView(withIdentifier: identifier, owner: self) as? ExemptAppCellView ?? ExemptAppCellView(identifier: identifier)
        container.configure(icon: info.icon, name: info.name, bundleID: bundleID, resolved: info.resolved)
        return container
    }
}

/// Icon + name + bundle-ID row for the "Ausgenommene Apps" table.
private final class ExemptAppCellView: NSTableCellView {
    private let icon = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let bundleIDLabel = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier

        icon.frame = NSRect(x: 4, y: 7, width: 20, height: 20)
        addSubview(icon)

        nameLabel.font = .systemFont(ofSize: 12, weight: .medium)
        nameLabel.frame = NSRect(x: 32, y: 17, width: 220, height: 16)
        addSubview(nameLabel)

        bundleIDLabel.font = .systemFont(ofSize: 10)
        bundleIDLabel.textColor = .tertiaryLabelColor
        bundleIDLabel.frame = NSRect(x: 32, y: 3, width: 220, height: 14)
        addSubview(bundleIDLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(icon iconImage: NSImage, name: String, bundleID: String, resolved: Bool) {
        icon.image = iconImage
        icon.contentTintColor = resolved ? nil : .tertiaryLabelColor
        nameLabel.stringValue = name
        nameLabel.textColor = resolved ? .labelColor : .tertiaryLabelColor
        bundleIDLabel.stringValue = resolved ? bundleID : "\(bundleID) — \(L10n.t(.exemptAppsNotInstalled))"
        toolTip = resolved ? nil : L10n.t(.exemptAppsNotInstalled)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// A top-down coordinate NSView, used as the settings page's scroll
/// document view so cards can be stacked with a simple increasing `y`
/// cursor instead of the bottom-up math AppKit views default to.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// One selectable card in the "Hinweisstil" 4-up picker — icon, title,
/// description, and a highlighted border/background when selected.
/// Replaces the earlier radio-button + description-text row list per
/// feedback that the style choice should read as cards, not a form.
private final class StyleCardView: NSView {
    let styleTag: Int
    private let overlay: NSButton

    init(frame: NSRect, icon: String, title: String, description: String, tag: Int, target: AnyObject, action: Selector) {
        self.styleTag = tag
        overlay = NSButton(frame: NSRect(origin: .zero, size: frame.size))
        super.init(frame: frame)

        wantsLayer = true
        layer?.cornerRadius = DesignTokens.Radius.md
        layer?.borderWidth = 1.5

        let iconView = NSImageView(image: NSImage(systemSymbolName: icon, accessibilityDescription: nil) ?? NSImage())
        iconView.contentTintColor = DesignTokens.accentInk
        iconView.frame = NSRect(x: 12, y: frame.height - 34, width: 22, height: 22)
        addSubview(iconView)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .boldSystemFont(ofSize: 13)
        titleLabel.frame = NSRect(x: 12, y: frame.height - 58, width: frame.width - 24, height: 18)
        addSubview(titleLabel)

        let descLabel = NSTextField(wrappingLabelWithString: description)
        descLabel.font = .systemFont(ofSize: 11)
        descLabel.textColor = .secondaryLabelColor
        descLabel.frame = NSRect(x: 12, y: 10, width: frame.width - 24, height: frame.height - 68)
        addSubview(descLabel)

        overlay.title = ""
        overlay.isBordered = false
        overlay.bezelStyle = .regularSquare
        overlay.tag = tag
        overlay.target = target
        overlay.action = action
        overlay.contentTintColor = .clear
        overlay.frame = NSRect(origin: .zero, size: frame.size)
        addSubview(overlay)

        setSelected(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ selected: Bool) {
        layer?.backgroundColor = (selected ? DesignTokens.accentSoft : DesignTokens.surfaceSunken).cgColor
        layer?.borderColor = (selected ? DesignTokens.accent : NSColor.clear).cgColor
    }
}
