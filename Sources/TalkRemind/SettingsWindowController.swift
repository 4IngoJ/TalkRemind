import AppKit
import TalkRemindCore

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
        case sensitivity, style, apps, quiet, data, general

        var icon: String {
            switch self {
            case .sensitivity: return "slider.horizontal.3"
            case .style: return "bubble.left"
            case .apps: return "nosign"
            case .quiet: return "moon"
            case .data: return "cylinder"
            case .general: return "gearshape"
            }
        }
        var label: String {
            switch self {
            case .sensitivity: return "Empfindlichkeit"
            case .style: return "Hinweisstil"
            case .apps: return "Ausgenommene Apps"
            case .quiet: return "Ruhezeiten"
            case .data: return "Daten"
            case .general: return "Allgemein"
            }
        }
    }

    private let database: TalkRemindDatabase?
    private var onSettingsChanged: (Settings) -> Void
    private var onPreviewStyle: (NudgeStyle) -> Void
    private var settings: Settings

    private var selectedCategory: Category = .sensitivity
    private var sidebarButtons: [Category: NSButton] = [:]
    private let contentContainer = NSView()

    private let sensitivitySlider = NSSlider()
    private let sensitivityLabel = NSTextField(labelWithString: "")
    private var styleRadioButtons: [NSButton] = []
    private let simulatorResultLabel = NSTextField(wrappingLabelWithString: "")
    private let exemptTableView = NSTableView()
    private var addAppPopup = NSPopUpButton()
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Bei Anmeldung starten", target: nil, action: nil)
    private let quietHoursCheckbox = NSButton(checkboxWithTitle: "Ruhezeit aktiv", target: nil, action: nil)
    private let quietHoursStartField = NSTextField()
    private let quietHoursEndField = NSTextField()

    private let presetOrder: [SensitivityPreset] = [.relaxed, .normal, .vigilant, .strict]
    private var exemptListSorted: [String] { settings.exemptBundleIDs.sorted() }

    /// Apps currently running on this Mac that aren't already exempt —
    /// backs the "Ausgenommene Apps" add-picker (replaces the old free-text
    /// bundle-ID field per docs/design-brief.md §3.3 point 4).
    private var addableApps: [(name: String, bundleID: String)] {
        NSWorkspace.shared.runningApplications
            .compactMap { app -> (String, String)? in
                guard let bundleID = app.bundleIdentifier, let name = app.localizedName,
                      !settings.exemptBundleIDs.contains(bundleID), app.activationPolicy == .regular else { return nil }
                return (name, bundleID)
            }
            .sorted { $0.0 < $1.0 }
    }

    init(database: TalkRemindDatabase?, initialSettings: Settings, onSettingsChanged: @escaping (Settings) -> Void, onPreviewStyle: @escaping (NudgeStyle) -> Void = { _ in }) {
        self.database = database
        self.settings = initialSettings
        self.onSettingsChanged = onSettingsChanged
        self.onPreviewStyle = onPreviewStyle

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 580),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "TalkRemind – Einstellungen"
        window.center()
        super.init(window: window)

        buildUI()
        showCategory(.sensitivity)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Chrome: sidebar + content container

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let sidebar = NSView(frame: NSRect(x: 0, y: 0, width: 210, height: 580))
        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = DesignTokens.surfaceSunken.cgColor
        content.addSubview(sidebar)

        var y: CGFloat = 580 - 16
        for category in Category.allCases {
            let button = NSButton(frame: NSRect(x: 12, y: y - 30, width: 186, height: 30))
            button.title = "  \(category.label)"
            button.image = NSImage(systemSymbolName: category.icon, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.isBordered = false
            button.alignment = .left
            button.bezelStyle = .inline
            button.font = .systemFont(ofSize: 13, weight: .medium)
            button.wantsLayer = true
            button.layer?.cornerRadius = DesignTokens.Radius.sm
            button.target = self
            button.tag = category.rawValue
            button.action = #selector(sidebarCategoryClicked(_:))
            sidebar.addSubview(button)
            sidebarButtons[category] = button
            y -= 34
        }

        let divider = NSBox(frame: NSRect(x: 210, y: 0, width: 1, height: 580))
        divider.boxType = .separator
        content.addSubview(divider)

        contentContainer.frame = NSRect(x: 226, y: 0, width: 760 - 226 - 16, height: 580)
        content.addSubview(contentContainer)
    }

    @objc private func sidebarCategoryClicked(_ sender: NSButton) {
        guard let category = Category(rawValue: sender.tag) else { return }
        showCategory(category)
    }

    private func showCategory(_ category: Category) {
        selectedCategory = category
        for (cat, button) in sidebarButtons {
            let active = cat == category
            button.layer?.backgroundColor = active ? DesignTokens.accentSoft.cgColor : NSColor.clear.cgColor
            button.contentTintColor = active ? DesignTokens.accentInk : .secondaryLabelColor
        }
        contentContainer.subviews.forEach { $0.removeFromSuperview() }
        contentContainer.addSubview(pane(for: category))
    }

    private func pane(for category: Category) -> NSView {
        switch category {
        case .sensitivity: return buildSensitivityPane()
        case .style: return buildStylePane()
        case .apps: return buildAppsPane()
        case .quiet: return buildQuietPane()
        case .data: return buildDataPane()
        case .general: return buildGeneralPane()
        }
    }

    private func paneTitle(_ text: String, in view: NSView, y: inout CGFloat) {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 16)
        label.frame = NSRect(x: 0, y: y - 24, width: contentContainer.frame.width, height: 26)
        view.addSubview(label)
        y -= 40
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
        paneTitle(Category.sensitivity.label, in: view, y: &y)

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

        // Rückspiel-Simulator lives directly under the slider, deliberately
        // (V15 rationale, PROGRESS.md): it's what makes the consequence of
        // the setting visible before committing to it.
        let card = NSView(frame: NSRect(x: 0, y: y - 90, width: view.frame.width, height: 90))
        card.wantsLayer = true
        card.layer?.backgroundColor = DesignTokens.surfaceSunken.cgColor
        card.layer?.cornerRadius = DesignTokens.Radius.md
        let cardTitle = NSTextField(labelWithString: "Rückspiel-Simulator (letzte 7 Tage)")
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
        refreshSimulatorResult()
        onSettingsChanged(settings)
        TLog.notice(.settings, "sensitivity changed", fields: ["preset": preset.rawValue])
    }

    private func updateSensitivityLabel() {
        let s = settings.sensitivity
        let names = ["Entspannt", "Normal", "Wachsam", "Streng"]
        let index = presetOrder.firstIndex(of: settings.preset) ?? 1
        sensitivityLabel.stringValue = "\(names[index]) — ab \(s.charThreshold) Zeichen, min. \(Int(s.minDuration))s, höchstens \(s.dailyCap)/Tag"
    }

    /// F-SET-3: replays TriggerEvaluator over the last 7 days of stored
    /// typing_runs with the currently selected (not-yet-applied-live)
    /// settings, so the consequence is visible before committing to it.
    private func refreshSimulatorResult() {
        guard let database else {
            simulatorResultLabel.stringValue = "Datenbank nicht verfügbar."
            return
        }
        let runs = database.recentTypingRuns(days: 7)
        guard !runs.isEmpty else {
            simulatorResultLabel.stringValue = "Noch keine Daten aus den letzten 7 Tagen — der Simulator füllt sich, sobald TalkRemind eine Weile mitgelaufen ist."
            return
        }
        let result = ReplaySimulator.replay(runs: runs, settings: settings)
        var text = "Mit dieser Einstellung hättest du in \(result.daysSpanned) Tagen "
        text += "\(result.totalNudges) Hinweise bekommen, Ø \(String(format: "%.1f", result.perDayAverage))/Tag."
        if !result.byApp.isEmpty {
            let top = result.byApp.prefix(3).map { "\($0.bundleID): \($0.count)" }.joined(separator: ", ")
            text += "\nDavon: \(top)"
        }
        simulatorResultLabel.stringValue = text
    }

    // MARK: - Hinweisstil

    private func buildStylePane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24
        paneTitle(Category.style.label, in: view, y: &y)

        let styles: [(NudgeStyle, String, String)] = [
            (.subtle, "Dezent", "Nur das Menüleistensymbol ändert sich kurz."),
            (.notable, "Merklich", "Ein kleines Feld erscheint für 3 Sekunden (empfohlen)."),
            (.textfield, "Textfield", "Ein Hinweis direkt unter der Schreibmarke."),
            (.screenBlock, "ScreenBlock", "Der Bildschirm verdunkelt sich kurz — für spürbare Erinnerung.")
        ]
        var buttons: [NSButton] = []
        for (style, name, description) in styles {
            let button = NSButton(radioButtonWithTitle: name, target: self, action: #selector(styleRadioChanged(_:)))
            button.frame = NSRect(x: 0, y: y - 20, width: 130, height: 20)
            button.tag = NudgeStyle.allCases.firstIndex(of: style) ?? 0
            button.state = style == settings.style ? .on : .off
            view.addSubview(button)
            buttons.append(button)

            let desc = NSTextField(labelWithString: description)
            desc.font = .systemFont(ofSize: 11)
            desc.textColor = .secondaryLabelColor
            desc.frame = NSRect(x: 140, y: y - 20, width: view.frame.width - 140, height: 20)
            view.addSubview(desc)
            y -= 30
        }
        styleRadioButtons = buttons
        y -= 10

        let previewButton = NSButton(title: "Vorschau ansehen", target: self, action: #selector(previewStyle))
        previewButton.bezelStyle = .rounded
        previewButton.frame = NSRect(x: 0, y: y - 24, width: 150, height: 26)
        view.addSubview(previewButton)

        return view
    }

    @objc private func styleRadioChanged(_ sender: NSButton) {
        styleRadioButtons.forEach { $0.state = ($0 == sender) ? .on : .off }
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
        paneTitle(Category.apps.label, in: view, y: &y)

        let caption = NSTextField(labelWithString: "Nie Hinweise, unabhängig von der Empfindlichkeit.")
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .tertiaryLabelColor
        caption.frame = NSRect(x: 0, y: y, width: view.frame.width, height: 16)
        view.addSubview(caption)
        y -= 26

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: y - 180, width: view.frame.width - 90, height: 180))
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        exemptTableView.headerView = nil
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

        let removeButton = NSButton(title: "Entfernen", target: self, action: #selector(removeSelectedExemption))
        removeButton.frame = NSRect(x: view.frame.width - 80, y: y - 30, width: 80, height: 24)
        view.addSubview(removeButton)
        y -= 190

        addAppPopup = NSPopUpButton(frame: NSRect(x: 0, y: y, width: view.frame.width - 100, height: 26))
        refreshAddAppPopup()
        view.addSubview(addAppPopup)

        let addButton = NSButton(title: "Hinzufügen", target: self, action: #selector(addExemption))
        addButton.frame = NSRect(x: view.frame.width - 90, y: y, width: 90, height: 24)
        view.addSubview(addButton)

        return view
    }

    private func refreshAddAppPopup() {
        addAppPopup.removeAllItems()
        let apps = addableApps
        if apps.isEmpty {
            addAppPopup.addItem(withTitle: "Keine weiteren laufenden Apps")
            addAppPopup.isEnabled = false
        } else {
            addAppPopup.addItems(withTitles: apps.map(\.name))
            addAppPopup.isEnabled = true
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
        paneTitle(Category.quiet.label, in: view, y: &y)

        let caption = NSTextField(labelWithString: "In diesem Zeitfenster kommt nie ein Hinweis.")
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .tertiaryLabelColor
        caption.frame = NSRect(x: 0, y: y, width: view.frame.width, height: 16)
        view.addSubview(caption)
        y -= 26

        quietHoursCheckbox.frame = NSRect(x: 0, y: y, width: 200, height: 20)
        quietHoursCheckbox.target = self
        quietHoursCheckbox.action = #selector(quietHoursChanged)
        quietHoursCheckbox.state = settings.quietHours.enabled ? .on : .off
        view.addSubview(quietHoursCheckbox)
        y -= 32

        let fromLabel = NSTextField(labelWithString: "von")
        fromLabel.frame = NSRect(x: 0, y: y, width: 30, height: 22)
        view.addSubview(fromLabel)
        quietHoursStartField.frame = NSRect(x: 32, y: y, width: 60, height: 22)
        quietHoursStartField.stringValue = Self.formatMinuteOfDay(settings.quietHours.startMinute)
        quietHoursStartField.target = self
        quietHoursStartField.action = #selector(quietHoursTimesChanged)
        view.addSubview(quietHoursStartField)

        let toLabel = NSTextField(labelWithString: "bis")
        toLabel.frame = NSRect(x: 104, y: y, width: 25, height: 22)
        view.addSubview(toLabel)
        quietHoursEndField.frame = NSRect(x: 134, y: y, width: 60, height: 22)
        quietHoursEndField.stringValue = Self.formatMinuteOfDay(settings.quietHours.endMinute)
        quietHoursEndField.target = self
        quietHoursEndField.action = #selector(quietHoursTimesChanged)
        view.addSubview(quietHoursEndField)

        let formatHint = NSTextField(labelWithString: "Format HH:MM, z. B. 22:00")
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

    private func buildDataPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24
        paneTitle(Category.data.label, in: view, y: &y)

        let exportJSONButton = NSButton(title: "Als JSON exportieren…", target: self, action: #selector(exportJSON))
        exportJSONButton.frame = NSRect(x: 0, y: y - 24, width: 180, height: 24)
        view.addSubview(exportJSONButton)

        let exportCSVButton = NSButton(title: "Als CSV exportieren…", target: self, action: #selector(exportCSV))
        exportCSVButton.frame = NSRect(x: 190, y: y - 24, width: 175, height: 24)
        view.addSubview(exportCSVButton)
        y -= 44

        paneDivider(in: view, y: &y)

        let eraseButton = NSButton(title: "Alle Daten löschen…", target: self, action: #selector(eraseAllData))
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
                self?.showError("Export konnte nicht gespeichert werden: \(error.localizedDescription)")
            }
        }
    }

    @objc private func eraseAllData() {
        let alert = NSAlert()
        alert.messageText = "Alle Daten unwiderruflich löschen?"
        alert.informativeText = "Löscht alle aufgezeichneten Tippläufe, Hinweise und Diktat-Ereignisse. Einstellungen und die gewählte Diktier-App bleiben erhalten. Das kann nicht rückgängig gemacht werden."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Löschen")
        alert.addButton(withTitle: "Abbrechen")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        database?.eraseAllData()
        refreshSimulatorResult()
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Fehler"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.runModal()
    }

    // MARK: - Allgemein (V2 launch at login)

    private func buildGeneralPane() -> NSView {
        let view = NSView(frame: contentContainer.bounds)
        var y = contentContainer.frame.height - 24
        paneTitle(Category.general.label, in: view, y: &y)

        launchAtLoginCheckbox.frame = NSRect(x: 0, y: y - 20, width: 300, height: 20)
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(launchAtLoginChanged)
        launchAtLoginCheckbox.state = LaunchAtLogin.isEnabled ? .on : .off
        launchAtLoginCheckbox.isEnabled = LaunchAtLogin.isAvailable
        view.addSubview(launchAtLoginCheckbox)
        y -= 24
        if !LaunchAtLogin.isAvailable {
            let hint = NSTextField(labelWithString: "Nur in einer signierten App verfügbar, nicht in diesem Entwicklungsbuild.")
            hint.font = .systemFont(ofSize: 10)
            hint.textColor = .secondaryLabelColor
            hint.frame = NSRect(x: 20, y: y, width: view.frame.width - 20, height: 14)
            view.addSubview(hint)
            y -= 20
        }
        y -= 14

        paneDivider(in: view, y: &y)

        let hotkeyLabel = NSTextField(labelWithString: "Notausgang-Tastenkürzel")
        hotkeyLabel.font = .systemFont(ofSize: 12)
        hotkeyLabel.textColor = .secondaryLabelColor
        hotkeyLabel.frame = NSRect(x: 0, y: y - 18, width: 220, height: 18)
        view.addSubview(hotkeyLabel)

        let hotkeyBadge = NSTextField(labelWithString: "⌘⇧⌥P")
        hotkeyBadge.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        hotkeyBadge.textColor = .secondaryLabelColor
        hotkeyBadge.alignment = .right
        hotkeyBadge.frame = NSRect(x: view.frame.width - 100, y: y - 18, width: 100, height: 18)
        view.addSubview(hotkeyBadge)

        return view
    }

    @objc private func launchAtLoginChanged() {
        let enabled = launchAtLoginCheckbox.state == .on
        let succeeded = LaunchAtLogin.setEnabled(enabled)
        if !succeeded {
            launchAtLoginCheckbox.state = enabled ? .off : .on // revert the checkbox to match reality
        }
    }
}

extension SettingsWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { exemptListSorted.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("cell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            return field
        }()
        cell.stringValue = exemptListSorted[safe: row] ?? ""
        return cell
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
