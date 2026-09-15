import AppKit
import TalkRemindCore

/// Two-pane diagnostics per docs/design-brief.md §3.6: a readable table of
/// the last 50 trigger checks on top, the existing raw JSONL log tail
/// unchanged below (F-STAT-6) — "man kann nachsehen, was sie tut" as a
/// trust instrument, not just a support tool.
final class DiagnosticsWindowController: NSWindowController {
    private let textView = NSTextView()
    private let tableView = NSTableView()
    private var fileMonitorSource: DispatchSourceFileSystemObject?
    private var fileHandle: FileHandle?
    private var readOffset: UInt64 = 0

    /// Set once the sensing pipeline exists — `DiagnosticsWindowController`
    /// is constructed before `RunCoordinator` in `AppDelegate`, same as
    /// `StatusItemController.setDatabase`.
    var recentChecksProvider: (() -> [TriggerCheckRecord])?
    private var rows: [TriggerCheckRecord] = []
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.t(.diagnosticsWindowTitle)
        window.center()
        self.init(window: window)

        guard let content = window.contentView else { return }

        let tableHeight: CGFloat = 200
        let tableScroll = NSScrollView(frame: NSRect(x: 0, y: 480 - tableHeight, width: 720, height: tableHeight))
        tableScroll.autoresizingMask = [.width, .minYMargin]
        tableScroll.hasVerticalScroller = true
        tableScroll.borderType = .bezelBorder

        let timeColumn = NSTableColumn(identifier: .init("time"))
        timeColumn.title = L10n.t(.diagnosticsColTime)
        timeColumn.width = 80
        let appColumn = NSTableColumn(identifier: .init("app"))
        appColumn.title = L10n.t(.diagnosticsColApp)
        appColumn.width = 160
        let charsColumn = NSTableColumn(identifier: .init("chars"))
        charsColumn.title = L10n.t(.diagnosticsColChars)
        charsColumn.width = 70
        let resultColumn = NSTableColumn(identifier: .init("result"))
        resultColumn.title = L10n.t(.diagnosticsColResult)
        resultColumn.width = 380

        [timeColumn, appColumn, charsColumn, resultColumn].forEach { tableView.addTableColumn($0) }
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.delegate = self
        tableView.dataSource = self
        tableScroll.documentView = tableView
        content.addSubview(tableScroll)

        let divider = NSBox(frame: NSRect(x: 0, y: 480 - tableHeight - 1, width: 720, height: 1))
        divider.boxType = .separator
        divider.autoresizingMask = [.width, .minYMargin]
        content.addSubview(divider)

        let logScroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 720, height: 480 - tableHeight - 1))
        logScroll.autoresizingMask = [.width, .height]
        logScroll.hasVerticalScroller = true

        textView.isEditable = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor

        logScroll.documentView = textView
        content.addSubview(logScroll)

        startTailing()
    }

    func show() {
        refreshTable()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refreshTable() {
        rows = (recentChecksProvider?() ?? []).reversed() // most recent first
        tableView.reloadData()
    }

    private func startTailing() {
        let url = TLog.logFileURL
        appendExistingTail(url: url, maxBytes: 64 * 1024)

        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        fileHandle = handle
        readOffset = handle.seekToEndOfFile()

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: handle.fileDescriptor,
            eventMask: [.write, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.appendNewData()
            self?.refreshTable() // the trigger table changes at the same cadence as the log
        }
        source.resume()
        fileMonitorSource = source
    }

    private func appendExistingTail(url: URL, maxBytes: Int) {
        guard let data = try? Data(contentsOf: url) else { return }
        let tail = data.suffix(maxBytes)
        appendText(String(data: tail, encoding: .utf8) ?? "")
    }

    private func appendNewData() {
        guard let handle = fileHandle else { return }
        handle.seek(toFileOffset: readOffset)
        let newData = handle.readDataToEndOfFile()
        readOffset = handle.offsetInFile
        guard !newData.isEmpty, let text = String(data: newData, encoding: .utf8) else { return }
        appendText(text)
    }

    private func appendText(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.textView.textStorage?.append(NSAttributedString(string: text))
            self.textView.scrollToEndOfDocument(nil)
        }
    }
}

extension DiagnosticsWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier else { return nil }
        let record = rows[row]
        let text: String
        switch identifier.rawValue {
        case "time": text = Self.timeFormatter.string(from: record.time)
        case "app": text = record.bundleID
        case "chars": text = String(record.charCount)
        default: text = record.result
        }

        let cellID = NSUserInterfaceItemIdentifier("cell-\(identifier.rawValue)")
        let cell = tableView.makeView(withIdentifier: cellID, owner: self) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = cellID
            field.font = .systemFont(ofSize: 11)
            field.lineBreakMode = .byTruncatingTail
            return field
        }()
        cell.stringValue = text
        return cell
    }
}
