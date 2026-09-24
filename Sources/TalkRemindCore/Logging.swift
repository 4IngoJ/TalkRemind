import Foundation
import os

/// Central logging for TalkRemind.
///
/// Every log line goes to two places: the unified system log (visible in
/// Console.app, `log stream`, and `log show`) and a plain JSONL file under
/// `~/Library/Logs/TalkRemind/talkremind.log`. The file exists specifically
/// so the file can be tailed and grepped from a shell — during development
/// that means an agent (or a person) can inspect exactly what the sensing
/// pipeline saw and decided, without needing to open Console.app or attach
/// a debugger.
///
/// Log lines never contain key contents, field text, or clipboard contents.
/// That is not just a policy — see `TLog.redactionNote` for the concrete
/// invariant every call site must uphold.
public enum TLog {

    public enum Category: String {
        case app          = "app"
        case permissions  = "permissions"
        case keystroke    = "keystroke"
        case focus        = "focus"
        case charcount    = "charcount"
        case audio        = "audio"
        case dictation    = "dictation"
        case run          = "run"
        case trigger      = "trigger"
        case block        = "block"
        case nudge        = "nudge"
        case stats        = "stats"
        case settings     = "settings"
        case sync         = "sync"
    }

    public enum Level: String, Comparable {
        case debug, info, notice, warning, error

        private var rank: Int {
            switch self {
            case .debug: return 0
            case .info: return 1
            case .notice: return 2
            case .warning: return 3
            case .error: return 4
            }
        }

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rank < rhs.rank }
    }

    /// Invariant every log call site must uphold: only counts, enum cases,
    /// bundle identifiers, durations and booleans may appear in `message`
    /// or `fields`. Never a keycode-derived character, never AX text values,
    /// never clipboard contents, never a window title.
    public static let redactionNote =
        "Only counts, enum states, bundle IDs, durations and booleans — never characters or text."

    private static let subsystem = "com.talkremind.app"

    private static let osLoggers: [Category: Logger] = {
        var dict: [Category: Logger] = [:]
        for category in [Category.app, .permissions, .keystroke, .focus, .charcount,
                          .audio, .dictation, .run, .trigger, .block, .nudge, .stats, .settings] {
            dict[category] = Logger(subsystem: subsystem, category: category.rawValue)
        }
        return dict
    }()

    private static let fileSink = FileSink()

    /// Minimum level written to the file sink. The os.Logger side always
    /// receives everything; the file is kept leaner so it stays easy to
    /// tail during a long-running session. Adjustable at runtime for
    /// deep debugging.
    public static var minimumFileLevel: Level = .debug

    public static func log(
        _ category: Category,
        _ level: Level,
        _ message: String,
        fields: [String: String] = [:]
    ) {
        let logger = osLoggers[category]
        switch level {
        case .debug:   logger?.debug("\(message, privacy: .public)")
        case .info:    logger?.info("\(message, privacy: .public)")
        case .notice:  logger?.notice("\(message, privacy: .public)")
        case .warning: logger?.warning("\(message, privacy: .public)")
        case .error:   logger?.error("\(message, privacy: .public)")
        }

        guard level >= minimumFileLevel else { return }
        fileSink.write(category: category, level: level, message: message, fields: fields)
    }

    public static func debug(_ c: Category, _ m: String, fields: [String: String] = [:]) { log(c, .debug, m, fields: fields) }
    public static func info(_ c: Category, _ m: String, fields: [String: String] = [:]) { log(c, .info, m, fields: fields) }
    public static func notice(_ c: Category, _ m: String, fields: [String: String] = [:]) { log(c, .notice, m, fields: fields) }
    public static func warning(_ c: Category, _ m: String, fields: [String: String] = [:]) { log(c, .warning, m, fields: fields) }
    public static func error(_ c: Category, _ m: String, fields: [String: String] = [:]) { log(c, .error, m, fields: fields) }

    /// Path to the JSONL log file, exposed so the diagnostics window (and
    /// anyone tailing it from a terminal) knows exactly where to look.
    public static var logFileURL: URL { fileSink.fileURL }
}

/// Appends newline-delimited JSON to a rotating log file. One JSON object
/// per line: {"t": ISO8601, "lvl": "info", "cat": "trigger", "msg": "...", ...fields}
///
/// Rotation: when the active file exceeds 5 MB it is renamed with a
/// timestamp suffix and a fresh file is started. Up to 5 rotated files are
/// kept; older ones are deleted. That bounds disk use without ever needing
/// a background cleanup job.
private final class FileSink {
    let fileURL: URL
    private let directoryURL: URL
    private let queue = DispatchQueue(label: "com.talkremind.logging.filesink")
    private var handle: FileHandle?
    private let maxBytes: UInt64 = 5 * 1024 * 1024
    private let maxRotations = 5
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    init() {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library")
        directoryURL = base.appendingPathComponent("Logs/TalkRemind", isDirectory: true)
        fileURL = directoryURL.appendingPathComponent("talkremind.log")
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: fileURL)
        handle?.seekToEndOfFile()
    }

    func write(category: TLog.Category, level: TLog.Level, message: String, fields: [String: String]) {
        queue.async { [self] in
            var obj: [String: Any] = [
                "t": isoFormatter.string(from: Date()),
                "lvl": level.rawValue,
                "cat": category.rawValue,
                "msg": message
            ]
            for (k, v) in fields { obj[k] = v }
            guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
                  var line = String(data: data, encoding: .utf8) else { return }
            line += "\n"
            guard let lineData = line.data(using: .utf8) else { return }

            rotateIfNeeded()
            if handle == nil {
                handle = try? FileHandle(forWritingTo: fileURL)
                handle?.seekToEndOfFile()
            }
            handle?.write(lineData)
        }
    }

    private func rotateIfNeeded() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? UInt64,
              size >= maxBytes else { return }

        handle?.closeFile()
        handle = nil

        let stamp = Int(Date().timeIntervalSince1970)
        let rotatedURL = directoryURL.appendingPathComponent("talkremind-\(stamp).log")
        try? FileManager.default.moveItem(at: fileURL, to: rotatedURL)
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)

        // Trim old rotations.
        let existing = (try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.creationDateKey]))
            ?? []
        let rotated = existing.filter { $0.lastPathComponent.hasPrefix("talkremind-") }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                return da > db
            }
        if rotated.count > maxRotations {
            for url in rotated[maxRotations...] {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
