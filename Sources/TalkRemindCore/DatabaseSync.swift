import Foundation
import GRDB

/// What iCloud sync mirrors: four append-only tables, one CloudKit record
/// per row. Kept free of CloudKit so it stays unit-testable; the app layer
/// (`CloudDataSync`) maps `Value`s to and from `CKRecord` fields.
/// `minute_stats` is not synced (no writers). Keep in step with
/// `Scripts/cloudkit-schema.ckdb`.
public enum SyncSchema {
    public enum ColumnType { case integer, double, text }

    /// A non-NULL column value; NULL is represented by the key being absent.
    public enum Value: Equatable {
        case integer(Int64)
        case double(Double)
        case text(String)
    }

    public static let columns: [String: [String: ColumnType]] = [
        "typing_runs": [
            "started_at": .double, "ended_at": .double, "bundle_id": .text, "chars": .integer,
            "field_kind": .text, "after_paste": .integer, "nudged": .integer
        ],
        "nudges": [
            "at": .double, "bundle_id": .text, "style": .text, "fell_back": .integer,
            "suppressed_by": .text, "followed": .integer
        ],
        "dictation_events": [
            "at": .double, "bundle_id": .text, "source_app": .text, "words": .integer,
            "tier": .integer, "confidence": .double
        ],
        "speed_samples": ["at": .double, "mode": .text, "words": .integer, "seconds": .double]
    ]

    public static let tableNames = ["typing_runs", "nudges", "dictation_events", "speed_samples"]
    static let localOrigin = "local"
    static let remoteOrigin = "remote"
    private static let separator: Character = ":"

    /// CloudKit record name for a row: "<table>:<uuid>".
    public static func recordName(table: String, uuid: String) -> String {
        "\(table)\(separator)\(uuid)"
    }

    /// nil unless the name belongs to a synced table — table names from
    /// the cloud are interpolated into SQL, so only known ones pass.
    public static func parse(recordName: String) -> (table: String, uuid: String)? {
        guard let index = recordName.firstIndex(of: separator) else { return nil }
        let table = String(recordName[..<index])
        let uuid = String(recordName[recordName.index(after: index)...])
        guard columns[table] != nil, !uuid.isEmpty else { return nil }
        return (table, uuid)
    }

    static func value(from dbValue: DatabaseValue, as type: ColumnType) -> Value? {
        switch (dbValue.storage, type) {
        case (.null, _): return nil
        case (.int64(let int), .integer): return .integer(int)
        case (.int64(let int), .double): return .double(Double(int))
        case (.double(let double), .double): return .double(double)
        case (.double(let double), .integer): return .integer(Int64(double))
        case (.string(let string), .text): return .text(string)
        case (.int64(let int), .text): return .text(String(int))
        case (.double(let double), .text): return .text(String(double))
        case (.string, _), (.blob, _): return nil
        }
    }

    static func databaseValue(_ value: Value) -> DatabaseValueConvertible {
        switch value {
        case .integer(let int): return int
        case .double(let double): return double
        case .text(let string): return string
        }
    }
}

/// Settings sync policy: the other Mac's settings win, except state that
/// only makes sense on the Mac it was set on.
public enum SettingsSync {
    public static func merge(remote: Settings, into local: Settings) -> Settings {
        var merged = remote
        merged.pausedUntil = local.pausedUntil
        merged.snoozedUntil = local.snoozedUntil
        return merged
    }
}

extension TalkRemindDatabase {
    /// The row behind a record name, as CloudKit-ready values.
    public func syncFields(forRecordName name: String) -> (table: String, fields: [String: SyncSchema.Value])? {
        guard let (table, uuid) = SyncSchema.parse(recordName: name), let columns = SyncSchema.columns[table] else { return nil }
        do {
            return try dbQueue.read { db in
                guard let row = try Row.fetchOne(db, sql: "SELECT * FROM \(table) WHERE uuid = ?", arguments: [uuid]) else { return nil }
                var fields: [String: SyncSchema.Value] = [:]
                for (column, type) in columns {
                    let dbValue: DatabaseValue = row[column] ?? .null
                    if let value = SyncSchema.value(from: dbValue, as: type) { fields[column] = value }
                }
                return (table, fields)
            }
        } catch {
            TLog.error(.sync, "sync: failed to read row", fields: ["record": name, "error": String(describing: error)])
            return nil
        }
    }

    /// Inserts a row received from iCloud. Idempotent (same record twice is
    /// a no-op) and never reported as a local change. False when the record
    /// is unknown or incomplete.
    @discardableResult
    public func applyRemoteRecord(named name: String, fields: [String: SyncSchema.Value]) -> Bool {
        guard let (table, uuid) = SyncSchema.parse(recordName: name), let columns = SyncSchema.columns[table] else { return false }
        let known = fields.filter { columns[$0.key] != nil }.sorted { $0.key < $1.key }
        let names = known.map(\.key) + ["uuid", "origin"]
        let placeholders = Array(repeating: "?", count: names.count).joined(separator: ", ")
        let values: [DatabaseValueConvertible?] = known.map { SyncSchema.databaseValue($0.value) } + [uuid, SyncSchema.remoteOrigin]
        let arguments = StatementArguments(values)
        do {
            try dbQueue.write { db in
                try db.execute(
                    // Only a duplicate uuid is ignored — unlike INSERT OR IGNORE, a
                    // record missing a NOT NULL column still fails loudly.
                    sql: "INSERT INTO \(table) (\(names.joined(separator: ", "))) VALUES (\(placeholders)) ON CONFLICT(uuid) DO NOTHING",
                    arguments: arguments
                )
            }
            return true
        } catch {
            TLog.error(.sync, "sync: rejected remote record", fields: ["record": name, "error": String(describing: error)])
            return false
        }
    }

    public func deleteRecord(named name: String) {
        guard let (table, uuid) = SyncSchema.parse(recordName: name) else { return }
        do {
            try dbQueue.write { db in try db.execute(sql: "DELETE FROM \(table) WHERE uuid = ?", arguments: [uuid]) }
        } catch {
            TLog.error(.sync, "sync: failed to delete row", fields: ["record": name, "error": String(describing: error)])
        }
    }

    /// Record names of every row created on this Mac — uploaded in full
    /// when sync is switched on.
    public func localRecordNames() -> [String] {
        do {
            return try dbQueue.read { db in
                try SyncSchema.tableNames.flatMap { table in
                    try String.fetchAll(db, sql: "SELECT uuid FROM \(table) WHERE origin = ? AND uuid IS NOT NULL", arguments: [SyncSchema.localOrigin])
                        .map { SyncSchema.recordName(table: table, uuid: $0) }
                }
            }
        } catch {
            TLog.error(.sync, "sync: failed to list local rows", fields: ["error": String(describing: error)])
            return []
        }
    }

    /// Drops everything that came from other Macs, e.g. after the iCloud
    /// account changes — another account's data must not linger here.
    public func removeRemoteOriginRows() {
        do {
            try dbQueue.write { db in
                for table in SyncSchema.tableNames {
                    try db.execute(sql: "DELETE FROM \(table) WHERE origin = ?", arguments: [SyncSchema.remoteOrigin])
                }
            }
        } catch {
            TLog.error(.sync, "sync: failed to remove remote rows", fields: ["error": String(describing: error)])
        }
    }
}
