import AppKit
import TalkRemindCore

/// F-SET-1/F-SET-3: the four-step sensitivity slider plus the live replay
/// simulator ("mit dieser Einstellung hättest du in den letzten 7 Tagen
/// N Hinweise bekommen"). This is the piece the user originally asked for
/// explicitly — sliders for style and sensitivity — so it gets a real
/// window rather than being folded into the stats popover.
///
/// Scope for this etappe: the sensitivity slider and style picker are
/// live and persist to `settings`; the per-app override table and the
/// full custom-value disclosure (F-SET-2) are deferred — see PROGRESS.md.
final class SettingsWindowController: NSWindowController {
    private let database: TalkRemindDatabase?
    private var onSettingsChanged: (Settings) -> Void
    private var settings: Settings

    private let sensitivitySlider = NSSlider()
    private let sensitivityLabel = NSTextField(labelWithString: "")
    private let stylePopup = NSPopUpButton()
    private let simulatorResultLabel = NSTextField(wrappingLabelWithString: "")

    private let presetOrder: [SensitivityPreset] = [.relaxed, .normal, .vigilant, .strict]

    init(database: TalkRemindDatabase?, initialSettings: Settings, onSettingsChanged: @escaping (Settings) -> Void) {
        self.database = database
        self.settings = initialSettings
        self.onSettingsChanged = onSettingsChanged

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 260),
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

        let sensitivityTitle = NSTextField(labelWithString: "Empfindlichkeit")
        sensitivityTitle.font = .boldSystemFont(ofSize: 13)
        sensitivityTitle.frame = NSRect(x: 20, y: 220, width: 340, height: 20)
        content.addSubview(sensitivityTitle)

        sensitivitySlider.frame = NSRect(x: 20, y: 195, width: 340, height: 20)
        sensitivitySlider.minValue = 0
        sensitivitySlider.maxValue = 3
        sensitivitySlider.numberOfTickMarks = 4
        sensitivitySlider.allowsTickMarkValuesOnly = true
        sensitivitySlider.target = self
        sensitivitySlider.action = #selector(sensitivityChanged)
        sensitivitySlider.doubleValue = Double(presetOrder.firstIndex(of: settings.preset) ?? 1)
        content.addSubview(sensitivitySlider)

        sensitivityLabel.frame = NSRect(x: 20, y: 170, width: 340, height: 20)
        sensitivityLabel.font = .systemFont(ofSize: 11)
        sensitivityLabel.textColor = .secondaryLabelColor
        content.addSubview(sensitivityLabel)
        updateSensitivityLabel()

        let styleTitle = NSTextField(labelWithString: "Hinweisstil")
        styleTitle.font = .boldSystemFont(ofSize: 13)
        styleTitle.frame = NSRect(x: 20, y: 140, width: 340, height: 20)
        content.addSubview(styleTitle)

        stylePopup.frame = NSRect(x: 20, y: 112, width: 200, height: 24)
        stylePopup.addItems(withTitles: ["Dezent", "Merklich", "Textfield (fällt zurück)", "ScreenBlock (fällt zurück)"])
        stylePopup.selectItem(at: NudgeStyle.allCases.firstIndex(of: settings.style) ?? 1)
        stylePopup.target = self
        stylePopup.action = #selector(styleChanged)
        content.addSubview(stylePopup)

        let simulatorTitle = NSTextField(labelWithString: "Rückspiel-Simulator (letzte 7 Tage)")
        simulatorTitle.font = .boldSystemFont(ofSize: 13)
        simulatorTitle.frame = NSRect(x: 20, y: 78, width: 340, height: 20)
        content.addSubview(simulatorTitle)

        simulatorResultLabel.frame = NSRect(x: 20, y: 10, width: 340, height: 64)
        simulatorResultLabel.font = .systemFont(ofSize: 12)
        simulatorResultLabel.maximumNumberOfLines = 4
        content.addSubview(simulatorResultLabel)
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
}
