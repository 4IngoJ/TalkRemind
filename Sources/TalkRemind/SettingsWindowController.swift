import AppKit
import TalkRemindCore

/// F-SET-1/F-SET-3/F-SET-4 (partial)/F-STAT-5: sensitivity slider, style
/// picker, the live replay simulator, a per-app exemption list, and data
/// export/erase. The full custom-value disclosure (individual char
/// threshold/duration/etc. sliders from F-SET-2) is deferred — see
/// PROGRESS.md; the four presets cover the common cases already.
final class SettingsWindowController: NSWindowController {
    private let database: TalkRemindDatabase?
    private var onSettingsChanged: (Settings) -> Void
    private var settings: Settings

    private let sensitivitySlider = NSSlider()
    private let sensitivityLabel = NSTextField(labelWithString: "")
    private let stylePopup = NSPopUpButton()
    private let simulatorResultLabel = NSTextField(wrappingLabelWithString: "")
    private let exemptTableView = NSTableView()
    private let addExemptField = NSTextField()

    private let presetOrder: [SensitivityPreset] = [.relaxed, .normal, .vigilant, .strict]
    private var exemptListSorted: [String] { settings.exemptBundleIDs.sorted() }

    init(database: TalkRemindDatabase?, initialSettings: Settings, onSettingsChanged: @escaping (Settings) -> Void) {
        self.database = database
        self.settings = initialSettings
        self.onSettingsChanged = onSettingsChanged

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 620),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "TalkRemind – Einstellungen"
        window.center()
        super.init(window: window)

        buildUI()
        refreshSimulatorResult()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        var y = 580

        func addSectionTitle(_ text: String) {
            let label = NSTextField(labelWithString: text)
            label.font = .boldSystemFont(ofSize: 13)
            label.frame = NSRect(x: 20, y: y, width: 360, height: 20)
            content.addSubview(label)
            y -= 26
        }

        addSectionTitle("Empfindlichkeit")
        sensitivitySlider.frame = NSRect(x: 20, y: y, width: 360, height: 20)
        sensitivitySlider.minValue = 0
        sensitivitySlider.maxValue = 3
        sensitivitySlider.numberOfTickMarks = 4
        sensitivitySlider.allowsTickMarkValuesOnly = true
        sensitivitySlider.target = self
        sensitivitySlider.action = #selector(sensitivityChanged)
        sensitivitySlider.doubleValue = Double(presetOrder.firstIndex(of: settings.preset) ?? 1)
        content.addSubview(sensitivitySlider)
        y -= 26

        sensitivityLabel.frame = NSRect(x: 20, y: y, width: 360, height: 20)
        sensitivityLabel.font = .systemFont(ofSize: 11)
        sensitivityLabel.textColor = .secondaryLabelColor
        content.addSubview(sensitivityLabel)
        updateSensitivityLabel()
        y -= 36

        addSectionTitle("Hinweisstil")
        stylePopup.frame = NSRect(x: 20, y: y, width: 220, height: 24)
        stylePopup.addItems(withTitles: ["Dezent", "Merklich", "Textfield (fällt zurück auf Merklich)", "ScreenBlock"])
        stylePopup.selectItem(at: NudgeStyle.allCases.firstIndex(of: settings.style) ?? 1)
        stylePopup.target = self
        stylePopup.action = #selector(styleChanged)
        content.addSubview(stylePopup)
        y -= 40

        addSectionTitle("Rückspiel-Simulator (letzte 7 Tage)")
        simulatorResultLabel.frame = NSRect(x: 20, y: y - 50, width: 360, height: 66)
        simulatorResultLabel.font = .systemFont(ofSize: 12)
        simulatorResultLabel.maximumNumberOfLines = 4
        content.addSubview(simulatorResultLabel)
        y -= 90

        // F-SET-4 / F-BLK-3: per-app exemption list.
        addSectionTitle("Ausgenommene Apps (nie Hinweise)")

        let scrollView = NSScrollView(frame: NSRect(x: 20, y: y - 110, width: 280, height: 110))
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        exemptTableView.headerView = nil
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("bundleID"))
        column.width = 260
        exemptTableView.addTableColumn(column)
        exemptTableView.delegate = self
        exemptTableView.dataSource = self
        scrollView.documentView = exemptTableView
        content.addSubview(scrollView)

        let removeButton = NSButton(title: "Entfernen", target: self, action: #selector(removeSelectedExemption))
        removeButton.frame = NSRect(x: 305, y: y - 40, width: 75, height: 24)
        content.addSubview(removeButton)
        y -= 120

        addExemptField.frame = NSRect(x: 20, y: y, width: 280, height: 24)
        addExemptField.placeholderString = "com.example.AppBundleID"
        content.addSubview(addExemptField)

        let addButton = NSButton(title: "Hinzufügen", target: self, action: #selector(addExemption))
        addButton.frame = NSRect(x: 305, y: y, width: 75, height: 24)
        content.addSubview(addButton)
        y -= 44

        // F-STAT-5: export & erase.
        addSectionTitle("Daten")
        let exportJSONButton = NSButton(title: "Als JSON exportieren…", target: self, action: #selector(exportJSON))
        exportJSONButton.frame = NSRect(x: 20, y: y, width: 180, height: 24)
        content.addSubview(exportJSONButton)

        let exportCSVButton = NSButton(title: "Als CSV exportieren…", target: self, action: #selector(exportCSV))
        exportCSVButton.frame = NSRect(x: 205, y: y, width: 175, height: 24)
        content.addSubview(exportCSVButton)
        y -= 34

        let eraseButton = NSButton(title: "Alle Daten löschen…", target: self, action: #selector(eraseAllData))
        eraseButton.frame = NSRect(x: 20, y: y, width: 180, height: 24)
        eraseButton.contentTintColor = .systemRed
        content.addSubview(eraseButton)
    }

    // MARK: - Sensitivity / style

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

    @objc private func styleChanged() {
        let style = NudgeStyle.allCases[stylePopup.indexOfSelectedItem]
        settings.style = style
        refreshSimulatorResult()
        onSettingsChanged(settings)
        TLog.notice(.settings, "style changed", fields: ["style": style.rawValue])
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

    // MARK: - Exemption list (F-SET-4 / F-BLK-3)

    @objc private func addExemption() {
        let bundleID = addExemptField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty else { return }
        settings.exemptBundleIDs.insert(bundleID)
        addExemptField.stringValue = ""
        exemptTableView.reloadData()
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
        refreshSimulatorResult()
        onSettingsChanged(settings)
        TLog.notice(.settings, "exemption removed", fields: ["bundleID": bundleID])
    }

    // MARK: - Export & erase (F-STAT-5)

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
