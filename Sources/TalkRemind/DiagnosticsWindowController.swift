import AppKit
import TalkRemindCore

/// A live tail of the JSONL log file (F-STAT-6). This exists for exactly
/// the reason PROGRESS.md explains: so both the person running the app and
/// an agent iterating on it can see, in plain language, what the sensing
/// pipeline observed and decided — without opening Console.app or
/// attaching a debugger.
final class DiagnosticsWindowController: NSWindowController {
    private let textView = NSTextView()
    private var fileMonitorSource: DispatchSourceFileSystemObject?
    private var fileHandle: FileHandle?
    private var readOffset: UInt64 = 0

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "TalkRemind – Diagnose"
        window.center()
        self.init(window: window)

        let scrollView = NSScrollView(frame: window.contentView!.bounds)
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true

        textView.isEditable = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor

        scrollView.documentView = textView
        window.contentView?.addSubview(scrollView)

        startTailing()
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
