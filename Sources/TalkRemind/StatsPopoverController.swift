import AppKit
import TalkRemindCore

/// F-STAT-1 + V13: today's typed/dictated word counts and share, with the
/// week's time savings as the headline once enough data exists to trust
/// it — review-und-verbesserungen.md V13: "Diese Woche 34 Minuten
/// gespart ist die einzige Zahl, die den Kaufpreis rechtfertigt."
final class StatsPopoverController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private let database: TalkRemindDatabase?
    private let headlineLabel = NSTextField(wrappingLabelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")

    init(database: TalkRemindDatabase?) {
        self.database = database
        super.init()

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 140))

        headlineLabel.frame = NSRect(x: 14, y: 96, width: 252, height: 36)
        headlineLabel.font = .boldSystemFont(ofSize: 16)
        headlineLabel.maximumNumberOfLines = 2
        container.addSubview(headlineLabel)

        detailLabel.frame = NSRect(x: 14, y: 12, width: 252, height: 80)
        detailLabel.font = .systemFont(ofSize: 12)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.maximumNumberOfLines = 6
        container.addSubview(detailLabel)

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
            headlineLabel.stringValue = "Statistik"
            detailLabel.stringValue = "Datenbank nicht verfügbar — siehe Diagnose."
            return
        }

        // V13: the headline is the week's time savings, once trustworthy.
        if let savedSeconds = database.timeSavedThisWeek(), savedSeconds >= 60 {
            let minutes = Int((savedSeconds / 60).rounded())
            headlineLabel.stringValue = "Diese Woche \(minutes) Minuten gespart"
            headlineLabel.textColor = .labelColor
        } else if database.wordsPerSecond(mode: "typed") == nil || database.wordsPerSecond(mode: "dictated") == nil {
            headlineLabel.stringValue = "Zeitersparnis wird noch gemessen"
            headlineLabel.textColor = .secondaryLabelColor
        } else {
            headlineLabel.stringValue = "Noch keine nennenswerte Ersparnis diese Woche"
            headlineLabel.textColor = .secondaryLabelColor
        }

        let totals = database.todaysTotals()
        var text = "Heute getippt: \(totals.typedWords) Wörter\n"
        text += "Heute diktiert: \(totals.dictatedWords) Wörter\n"
        if let share = totals.dictationShare {
            text += "Diktat-Anteil heute: \(Int(share * 100))%"
        } else {
            text += "Diktat-Anteil heute: noch keine Daten"
        }
        detailLabel.stringValue = text
    }
}
