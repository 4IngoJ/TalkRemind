import AppKit
import TalkRemindCore

/// F-STAT-1 groundwork: today's typed/dictated word counts and share,
/// shown in a plain popover. The wider dashboard (wochenverlauf, Serie)
/// is deferred to Etappe 3 per bauplan §5 — this exists now mainly to
/// give the database numbers somewhere visible besides the log file.
final class StatsPopoverController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private let database: TalkRemindDatabase?
    private let label = NSTextField(wrappingLabelWithString: "")

    init(database: TalkRemindDatabase?) {
        self.database = database
        super.init()

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 110))
        label.frame = NSRect(x: 12, y: 12, width: 236, height: 86)
        label.font = .systemFont(ofSize: 12)
        label.maximumNumberOfLines = 6
        container.addSubview(label)

        popover.contentSize = container.frame.size
        popover.behavior = .transient
        popover.delegate = self
        let vc = NSViewController()
        vc.view = container
        popover.contentViewController = vc
    }

    func show(relativeTo rect: NSRect, of view: NSView) {
        refreshText()
        popover.show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

    private func refreshText() {
        guard let database else {
            label.stringValue = "Datenbank nicht verfügbar — siehe Diagnose."
            return
        }
        let totals = database.todaysTotals()
        var text = "Heute getippt: \(totals.typedWords) Wörter\n"
        text += "Heute diktiert: \(totals.dictatedWords) Wörter\n"
        if let share = totals.dictationShare {
            text += "Diktat-Anteil: \(Int(share * 100))%"
        } else {
            text += "Diktat-Anteil: noch keine Daten"
        }
        label.stringValue = text
    }
}
