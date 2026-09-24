import Foundation
import GRDB

/// The durable record of everything TalkRemind observes and decides.
/// Schema matches bauplan.md §4 exactly — this is deliberate: the
/// Rückspiel-Simulator (F-SET-3) replays `TriggerEvaluator` unchanged over
/// `typing_runs` rows, so the stored shape and the live decision inputs
/// must never drift apart.
///
/// Retention (bauplan §4): typing_runs 30 days, minute_stats 400 days
/// (verdichtet auf Tageswerte — not yet implemented, tracked in PROGRESS.md),
/// nudges and dictation_events 90 days.
public final class TalkRemindDatabase {
    public let dbQueue: DatabaseQueue

    /// iCloud sync hook (see `DatabaseSync.swift`): told the record name of
    /// every locally created row. Inserts run on background queues, so the
    /// observer is guarded by a lock.
    private let observerLock = NSLock()
    private var localRecordObserver: ((String) -> Void)?

    public func setLocalRecordObserver(_ observer: ((String) -> Void)?) {
        observerLock.lock()
        localRecordObserver = observer
        observerLock.unlock()
    }

    private func notifyLocalRecord(_ recordName: String) {
        observerLock.lock()
        let observer = localRecordObserver
        observerLock.unlock()
        observer?(recordName)
    }

    public static func openDefault() throws -> TalkRemindDatabase {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        let dir = base.appendingPathComponent("TalkRemind", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dbURL = dir.appendingPathComponent("talkremind.sqlite")
        return try TalkRemindDatabase(path: dbURL.path)
    }

    public init(path: String) throws {
        dbQueue = try DatabaseQueue(path: path)
        try migrator.migrate(dbQueue)
        // Rows written by an older app version after this migration ran
        // (e.g. a downgrade) have no sync id; give them one so they sync.
        try dbQueue.write { db in
            for table in SyncSchema.tableNames {
                try db.execute(sql: "UPDATE \(table) SET uuid = lower(hex(randomblob(16))) WHERE uuid IS NULL")
            }
        }
        TLog.info(.stats, "database opened", fields: ["path": path])
    }

    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_initial_schema") { db in
            try db.create(table: "minute_stats") { t in
                t.column("minute_start", .integer).notNull()
                t.column("bundle_id", .text).notNull()
                t.column("human_chars", .integer).notNull().defaults(to: 0)
                t.column("injected_chars", .integer).notNull().defaults(to: 0)
                t.column("dictation_ms", .integer).notNull().defaults(to: 0)
                t.primaryKey(["minute_start", "bundle_id"])
            }

            try db.create(table: "typing_runs") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("started_at", .integer).notNull()
                t.column("ended_at", .integer).notNull()
                t.column("bundle_id", .text).notNull()
                t.column("chars", .integer).notNull()
                t.column("field_kind", .text).notNull()
                t.column("after_paste", .boolean).notNull()
                t.column("nudged", .boolean).notNull()
            }
            try db.create(index: "idx_runs_time", on: "typing_runs", columns: ["started_at"])

            try db.create(table: "nudges") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("at", .integer).notNull()
                t.column("bundle_id", .text).notNull()
                t.column("style", .text).notNull()
                t.column("fell_back", .boolean).notNull().defaults(to: false)
                t.column("suppressed_by", .text)
                t.column("followed", .boolean)
            }

            try db.create(table: "dictation_events") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("at", .integer).notNull()
                t.column("bundle_id", .text).notNull()
                t.column("source_app", .text).notNull()
                t.column("words", .integer).notNull()
                t.column("tier", .integer).notNull()
                t.column("confidence", .double).notNull()
            }

            try db.create(table: "speed_samples") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("at", .integer).notNull()
                t.column("mode", .text).notNull() // 'typed' | 'dictated'
                t.column("words", .integer).notNull()
                t.column("seconds", .double).notNull()
            }
        }

        // iCloud sync: a globally unique id per row (the CloudKit record
        // name) and where the row came from, so rows received from another
        // Mac are never uploaded again.
        migrator.registerMigration("v2_sync_identity") { db in
            for table in SyncSchema.tableNames {
                try db.alter(table: table) { t in
                    t.add(column: "uuid", .text)
                    t.add(column: "origin", .text).notNull().defaults(to: SyncSchema.localOrigin)
                }
                try db.execute(sql: "UPDATE \(table) SET uuid = lower(hex(randomblob(16))) WHERE uuid IS NULL")
                try db.create(index: "idx_\(table)_uuid", on: table, columns: ["uuid"], unique: true)
            }
        }

        return migrator
    }

    // MARK: - Writes

    /// Inserts one locally observed row with a fresh sync id and tells the
    /// sync observer about it.
    private func insertLocal(into table: String, _ columns: [(String, DatabaseValueConvertible?)]) throws {
        let uuid = UUID().uuidString.lowercased()
        let names = columns.map(\.0) + ["uuid"]
        let placeholders = Array(repeating: "?", count: names.count).joined(separator: ", ")
        let sql = "INSERT INTO \(table) (\(names.joined(separator: ", "))) VALUES (\(placeholders))"
        try dbQueue.write { db in
            try db.execute(sql: sql, arguments: StatementArguments(columns.map(\.1) + [uuid]))
        }
        notifyLocalRecord(SyncSchema.recordName(table: table, uuid: uuid))
    }

    public func recordTypingRun(_ run: TypingRun, nudged: Bool) {
        do {
            try insertLocal(into: "typing_runs", [
                ("started_at", run.startedAt.timeIntervalSince1970), ("ended_at", run.lastCharAt.timeIntervalSince1970),
                ("bundle_id", run.bundleID), ("chars", run.charCount), ("field_kind", run.fieldKind.rawValue),
                ("after_paste", run.isCorrectionAfterPaste), ("nudged", nudged)
            ])
        } catch {
            TLog.error(.stats, "failed to record typing run", fields: ["error": String(describing: error)])
        }
    }

    public func recordNudge(_ record: NudgeRecord, suppressedBy: String? = nil, fellBack: Bool = false) {
        do {
            try insertLocal(into: "nudges", [
                ("at", record.at.timeIntervalSince1970), ("bundle_id", record.bundleID), ("style", record.style.rawValue),
                ("fell_back", fellBack), ("suppressed_by", suppressedBy), ("followed", record.followed)
            ])
        } catch {
            TLog.error(.stats, "failed to record nudge", fields: ["error": String(describing: error)])
        }
    }

    public func recordDictationEvent(_ event: DictationEvent) {
        do {
            try insertLocal(into: "dictation_events", [
                ("at", event.at.timeIntervalSince1970), ("bundle_id", event.targetBundleID), ("source_app", event.sourceApp),
                ("words", event.estimatedWords), ("tier", event.tier.rawValue), ("confidence", event.confidence)
            ])
        } catch {
            TLog.error(.stats, "failed to record dictation event", fields: ["error": String(describing: error)])
        }
    }

    public func recordSpeedSample(mode: String, words: Int, seconds: TimeInterval) {
        do {
            try insertLocal(into: "speed_samples", [
                ("at", Date().timeIntervalSince1970), ("mode", mode), ("words", words), ("seconds", seconds)
            ])
        } catch {
            TLog.error(.stats, "failed to record speed sample", fields: ["error": String(describing: error)])
        }
    }

    // MARK: - Reads (F-STAT / F-SET-3 groundwork)

    public struct DailyTotals {
        public let typedWords: Int
        public let dictatedWords: Int
        public var dictationShare: Double? {
            let total = typedWords + dictatedWords
            guard total > 0 else { return nil }
            return Double(dictatedWords) / Double(total)
        }
    }

    /// F-STAT-1 groundwork: today's typed vs. dictated word counts.
    /// Typed words are estimated from `typing_runs.chars` using the fixed
    /// 5.7 chars/word default until enough `speed_samples` exist to refine
    /// it (F-DICT-3) — the same average the DictationDetector uses.
    public func todaysTotals(now: Date = Date(), averageWordLength: Double = 5.7) -> DailyTotals {
        let startOfDay = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        do {
            return try dbQueue.read { db in
                let typedChars = try Int.fetchOne(db, sql:
                    "SELECT COALESCE(SUM(chars), 0) FROM typing_runs WHERE started_at >= ? AND after_paste = 0",
                    arguments: [startOfDay]) ?? 0
                let dictatedWords = try Int.fetchOne(db, sql:
                    "SELECT COALESCE(SUM(words), 0) FROM dictation_events WHERE at >= ?",
                    arguments: [startOfDay]) ?? 0
                let typedWords = Int(Double(typedChars) / averageWordLength)
                return DailyTotals(typedWords: typedWords, dictatedWords: dictatedWords)
            }
        } catch {
            TLog.error(.stats, "failed to read today's totals", fields: ["error": String(describing: error)])
            return DailyTotals(typedWords: 0, dictatedWords: 0)
        }
    }

    /// F-STAT-2: the minimum total words per mode before a words-per-second
    /// figure is trusted enough to show a time-savings number — matches
    /// the PRD's "vor 2.000 gemessenen Wörtern je Modus wird keine Zahl
    /// angezeigt." Below this, `timeSaved(...)` returns `nil` rather than
    /// a number built on too little data.
    public static let minimumWordsForSpeedEstimate = 2000

    /// Words-per-second for one mode ("typed" or "dictated"), computed
    /// from all stored `speed_samples` — not just today's, so the estimate
    /// stays stable rather than jumping around on a slow day. `nil` until
    /// `minimumWordsForSpeedEstimate` words have been recorded for that mode.
    public func wordsPerSecond(mode: String) -> Double? {
        do {
            return try dbQueue.read { db in
                guard let row = try Row.fetchOne(db, sql:
                    "SELECT COALESCE(SUM(words), 0) as total_words, COALESCE(SUM(seconds), 0) as total_seconds FROM speed_samples WHERE mode = ?",
                    arguments: [mode]) else { return nil }
                let totalWords: Int = row["total_words"]
                let totalSeconds: Double = row["total_seconds"]
                guard totalWords >= Self.minimumWordsForSpeedEstimate, totalSeconds > 0 else { return nil }
                return Double(totalWords) / totalSeconds
            }
        } catch {
            TLog.error(.stats, "failed to read words-per-second", fields: ["mode": mode, "error": String(describing: error)])
            return nil
        }
    }

    /// F-STAT-2: seconds saved by dictating `dictatedWords` instead of
    /// typing them, using this person's own measured speeds for both
    /// modes. `nil` until both speeds are known (see
    /// `minimumWordsForSpeedEstimate`) — the PRD is explicit that an
    /// unproven number must never be shown as if it were measured.
    public func timeSaved(dictatedWords: Int) -> TimeInterval? {
        guard dictatedWords > 0,
              let typedWPS = wordsPerSecond(mode: "typed"),
              let dictatedWPS = wordsPerSecond(mode: "dictated"),
              typedWPS > 0, dictatedWPS > 0 else { return nil }
        let timeIfTyped = Double(dictatedWords) / typedWPS
        let timeActuallyDictating = Double(dictatedWords) / dictatedWPS
        return max(0, timeIfTyped - timeActuallyDictating)
    }

    /// Convenience for the stats popover: time saved on this week's actual
    /// dictated words, using `weeklyTotals` for the word count.
    public func timeSavedThisWeek(now: Date = Date()) -> TimeInterval? {
        timeSaved(dictatedWords: weeklyTotals(now: now).dictatedWords)
    }

    // MARK: - Export & erase (F-STAT-5)

    /// Exports every table as JSON, one array per table, under a single
    /// top-level object. Chosen over a multi-file CSV bundle for
    /// simplicity — F-STAT-5 asks for "CSV und JSON", so `exportCSV()`
    /// below covers the tabular case for spreadsheet use.
    public func exportJSON() -> Data {
        do {
            return try dbQueue.read { db in
                var root: [String: [[String: String]]] = [:]
                for table in ["typing_runs", "nudges", "dictation_events", "speed_samples", "minute_stats"] {
                    let rows = try Row.fetchAll(db, sql: "SELECT * FROM \(table)")
                    root[table] = rows.map(Self.rowAsStringDictionary)
                }
                return (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])) ?? Data()
            }
        } catch {
            TLog.error(.stats, "export (JSON) failed", fields: ["error": String(describing: error)])
            return Data()
        }
    }

    /// Every column rendered as its string form — numbers included. Loses
    /// nothing meaningful for an export whose fields are already just
    /// counts, timestamps and enum-case strings (no free text ever lives
    /// in this schema), and sidesteps juggling GRDB's internal storage
    /// representation for a one-off export feature.
    // MARK: - Live inspection (developer window)

    /// The tables a developer can inspect. The name is interpolated into
    /// SQL, so only these exact names are ever accepted.
    public static let inspectableTables = ["typing_runs", "nudges", "dictation_events", "speed_samples", "minute_stats"]

    public struct TableSnapshot: Equatable {
        public let columns: [String]
        public let rows: [[String]]

        public init(columns: [String], rows: [[String]]) {
            self.columns = columns
            self.rows = rows
        }
    }

    /// Pushes the newest `limit` rows of `table` to `onChange` (on the main
    /// queue) now and after every commit that touches it. Observation runs
    /// as long as the returned token is retained; nil for unknown tables.
    public func observeRecentRows(of table: String, limit: Int = 200, onChange: @escaping (TableSnapshot) -> Void) -> AnyObject? {
        guard Self.inspectableTables.contains(table) else { return nil }
        let observation = ValueObservation.tracking { db in try Self.recentRows(db, table: table, limit: limit) }
        return observation.start(
            in: dbQueue,
            onError: { error in TLog.error(.stats, "live table observation failed", fields: ["table": table, "error": String(describing: error)]) },
            onChange: onChange
        )
    }

    static func recentRows(_ db: Database, table: String, limit: Int) throws -> TableSnapshot {
        let rows = try Row.fetchAll(db, sql: "SELECT rowid AS \"#\", * FROM \(table) ORDER BY rowid DESC LIMIT ?", arguments: [limit])
        let columns = try rows.first.map { Array($0.columnNames) } ?? (["#"] + db.columns(in: table).map(\.name))
        return TableSnapshot(columns: columns, rows: rows.map { $0.databaseValues.map(Self.displayString) })
    }

    private static func displayString(_ value: DatabaseValue) -> String {
        switch value.storage {
        case .null: return ""
        case .int64(let int): return String(int)
        case .double(let double): return String(double)
        case .string(let string): return string
        case .blob(let data): return "<\(data.count) bytes>"
        }
    }

    private static func rowAsStringDictionary(_ row: Row) -> [String: String] {
        var dict: [String: String] = [:]
        for column in row.columnNames {
            let value: DatabaseValueConvertible? = row[column]
            dict[column] = value.map { "\($0)" } ?? ""
        }
        return dict
    }

    /// One CSV per table, concatenated with a header line naming each
    /// section — simplest format that still opens cleanly in a
    /// spreadsheet app section by section.
    public func exportCSV() -> String {
        do {
            return try dbQueue.read { db in
                var output = ""
                for table in ["typing_runs", "nudges", "dictation_events", "speed_samples", "minute_stats"] {
                    output += "# \(table)\n"
                    let rows = try Row.fetchAll(db, sql: "SELECT * FROM \(table)")
                    guard let first = rows.first else {
                        output += "\n"
                        continue
                    }
                    let columns = first.columnNames
                    output += columns.joined(separator: ",") + "\n"
                    for row in rows {
                        let dict = Self.rowAsStringDictionary(row)
                        let values = columns.map { column -> String in
                            let stringValue = dict[column] ?? ""
                            if stringValue.contains(",") || stringValue.contains("\"") {
                                return "\"\(stringValue.replacingOccurrences(of: "\"", with: "\"\""))\""
                            }
                            return stringValue
                        }
                        output += values.joined(separator: ",") + "\n"
                    }
                    output += "\n"
                }
                return output
            }
        } catch {
            TLog.error(.stats, "export (CSV) failed", fields: ["error": String(describing: error)])
            return ""
        }
    }

    /// F-STAT-5: full, irreversible erase of every stored table. Does not
    /// touch the log file (that's TLog's own retention) or Preferences
    /// (onboarding choice, chosen app) — this is specifically "my typing
    /// and nudge history," not "reset the app."
    public func eraseAllData() {
        do {
            try dbQueue.write { db in
                for table in ["typing_runs", "nudges", "dictation_events", "speed_samples", "minute_stats"] {
                    try db.execute(sql: "DELETE FROM \(table)")
                }
            }
            TLog.notice(.stats, "all stored data erased on user request")
        } catch {
            TLog.error(.stats, "erase failed", fields: ["error": String(describing: error)])
        }
    }

    /// F-STAT-3: same shape as `todaysTotals`, over the last 7 days —
    /// what the weekly summary notification actually reports.
    public func weeklyTotals(now: Date = Date(), averageWordLength: Double = 5.7) -> DailyTotals {
        let weekAgo = now.addingTimeInterval(-7 * 86400).timeIntervalSince1970
        do {
            return try dbQueue.read { db in
                let typedChars = try Int.fetchOne(db, sql:
                    "SELECT COALESCE(SUM(chars), 0) FROM typing_runs WHERE started_at >= ? AND after_paste = 0",
                    arguments: [weekAgo]) ?? 0
                let dictatedWords = try Int.fetchOne(db, sql:
                    "SELECT COALESCE(SUM(words), 0) FROM dictation_events WHERE at >= ?",
                    arguments: [weekAgo]) ?? 0
                let typedWords = Int(Double(typedChars) / averageWordLength)
                return DailyTotals(typedWords: typedWords, dictatedWords: dictatedWords)
            }
        } catch {
            TLog.error(.stats, "failed to read weekly totals", fields: ["error": String(describing: error)])
            return DailyTotals(typedWords: 0, dictatedWords: 0)
        }
    }

    public struct DayTotals {
        public let date: Date
        public let typedWords: Int
        public let dictatedWords: Int
        public var dictationShare: Double? {
            let total = typedWords + dictatedWords
            guard total > 0 else { return nil }
            return Double(dictatedWords) / Double(total)
        }
    }

    /// Stats-popover week bar chart + streak: one `DayTotals` per calendar
    /// day, oldest first, `days` entries ending today. Reuses the same
    /// typed/dictated accounting as `todaysTotals`/`weeklyTotals`, just
    /// bucketed per day instead of summed over the whole window.
    public func dailyBreakdown(days: Int = 7, now: Date = Date(), averageWordLength: Double = 5.7) -> [DayTotals] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        do {
            return try dbQueue.read { db in
                var result: [DayTotals] = []
                for offset in stride(from: days - 1, through: 0, by: -1) {
                    guard let dayStart = calendar.date(byAdding: .day, value: -offset, to: todayStart) else { continue }
                    let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
                    let typedChars = try Int.fetchOne(db, sql:
                        "SELECT COALESCE(SUM(chars), 0) FROM typing_runs WHERE started_at >= ? AND started_at < ? AND after_paste = 0",
                        arguments: [dayStart.timeIntervalSince1970, dayEnd.timeIntervalSince1970]) ?? 0
                    let dictatedWords = try Int.fetchOne(db, sql:
                        "SELECT COALESCE(SUM(words), 0) FROM dictation_events WHERE at >= ? AND at < ?",
                        arguments: [dayStart.timeIntervalSince1970, dayEnd.timeIntervalSince1970]) ?? 0
                    let typedWords = Int(Double(typedChars) / averageWordLength)
                    result.append(DayTotals(date: dayStart, typedWords: typedWords, dictatedWords: dictatedWords))
                }
                return result
            }
        } catch {
            TLog.error(.stats, "failed to read daily breakdown", fields: ["error": String(describing: error)])
            return []
        }
    }

    public struct AppNudgeCount {
        public let bundleID: String
        public let count: Int
    }

    /// Stats-popover "Apps" tab: how many times each app got nudged since
    /// `since`, most-nudged first — `since` is the caller's choice of
    /// "today" (`Calendar.startOfDay`) or "7 days ago", same today/week
    /// split `todaysTotals`/`weeklyTotals` already use. Only nudges that
    /// were actually shown count: suppressed rows (`suppressed_by`, e.g. the
    /// 24h calibration window) are diagnostics, not reminders.
    public func nudgeCountsByApp(since: Date) -> [AppNudgeCount] {
        do {
            return try dbQueue.read { db in
                let rows = try Row.fetchAll(db, sql:
                    "SELECT bundle_id, COUNT(*) as cnt FROM nudges WHERE at >= ? AND suppressed_by IS NULL GROUP BY bundle_id ORDER BY cnt DESC",
                    arguments: [since.timeIntervalSince1970])
                return rows.map { AppNudgeCount(bundleID: $0["bundle_id"], count: $0["cnt"]) }
            }
        } catch {
            TLog.error(.stats, "failed to read nudge counts by app", fields: ["error": String(describing: error)])
            return []
        }
    }

    /// F-SET-3: fetch the last N days of raw typing_runs rows for the
    /// Rückspiel-Simulator to replay through TriggerEvaluator unchanged.
    public func recentTypingRuns(days: Int = 7, now: Date = Date()) -> [TypingRun] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400).timeIntervalSince1970
        do {
            return try dbQueue.read { db in
                let rows = try Row.fetchAll(db, sql:
                    "SELECT started_at, ended_at, bundle_id, chars, field_kind, after_paste FROM typing_runs WHERE started_at >= ? ORDER BY started_at ASC",
                    arguments: [cutoff])
                return rows.map { row in
                    TypingRun(
                        bundleID: row["bundle_id"],
                        startedAt: Date(timeIntervalSince1970: row["started_at"]),
                        lastCharAt: Date(timeIntervalSince1970: row["ended_at"]),
                        charCount: row["chars"],
                        fieldKind: FieldKind(rawValue: row["field_kind"]) ?? .unknown,
                        state: .ended,
                        isCorrectionAfterPaste: row["after_paste"]
                    )
                }
            }
        } catch {
            TLog.error(.stats, "failed to read recent typing runs", fields: ["error": String(describing: error)])
            return []
        }
    }
}
