import CloudKit
import Foundation
import TalkRemindCore

/// iCloud sync of the statistics tables via `CKSyncEngine` (macOS 14): one
/// CloudKit record per row in a private-database zone. Rows are
/// append-only, so there are no conflicts to resolve — every Mac uploads
/// the rows it created and inserts the rows it receives
/// (`TalkRemindDatabase.applyRemoteRecord`). Only ever created when the
/// build carries the iCloud entitlement (`CloudSyncCoordinator`).
actor CloudDataSync: CKSyncEngineDelegate {
    static let zoneID = CKRecordZone.ID(zoneName: "TalkRemindData", ownerName: CKCurrentUserDefaultName)

    private let database: TalkRemindDatabase
    private let container: CKContainer
    private let stateURL: URL
    private let onActivity: @Sendable (_ error: String?) -> Void
    private let onRemoteErase: @Sendable () -> Void
    private var engine: CKSyncEngine?

    init(
        database: TalkRemindDatabase,
        containerIdentifier: String,
        onActivity: @escaping @Sendable (_ error: String?) -> Void,
        onRemoteErase: @escaping @Sendable () -> Void
    ) {
        self.database = database
        self.container = CKContainer(identifier: containerIdentifier)
        self.stateURL = Self.defaultStateURL()
        self.onActivity = onActivity
        self.onRemoteErase = onRemoteErase
    }

    // MARK: - Lifecycle

    /// `uploadExisting` queues every row this Mac created so far — used
    /// when sync is switched on, idempotent because record names are stable.
    func start(uploadExisting: Bool) {
        guard engine == nil else { return }
        let savedState = loadState()
        var configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: savedState,
            delegate: self
        )
        configuration.automaticallySync = true
        let engine = CKSyncEngine(configuration)
        self.engine = engine
        if savedState == nil {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
        }
        if uploadExisting {
            enqueue(recordNames: database.localRecordNames())
        }
        TLog.notice(.sync, "iCloud data sync started", fields: ["resumed": String(savedState != nil), "uploadExisting": String(uploadExisting)])
    }

    /// Stops syncing and forgets the engine state, so switching sync back
    /// on later starts from a clean fetch instead of a stale change token.
    func stop() {
        engine = nil
        try? FileManager.default.removeItem(at: stateURL)
        TLog.notice(.sync, "iCloud data sync stopped")
    }

    /// A newly created CloudKit container starts with a low per-second
    /// request quota that ramps up with sustained use (Apple's own
    /// behavior, not something we configure) — handing CKSyncEngine an
    /// entire backlog (hundreds of rows) in one call triggers "Quota
    /// Exceeded" immediately. Chunking with a pause between chunks spreads
    /// the burst out; a handful of records (the common case: one insert)
    /// still enqueues instantly.
    private static let enqueueChunkSize = 20
    private static let enqueueChunkDelay: UInt64 = 2_000_000_000

    func enqueue(recordNames: [String]) {
        guard let engine, !recordNames.isEmpty else { return }
        guard recordNames.count > Self.enqueueChunkSize else {
            engine.state.add(pendingRecordZoneChanges: recordNames.map { .saveRecord(CKRecord.ID(recordName: $0, zoneID: Self.zoneID)) })
            return
        }
        Task {
            for chunk in recordNames.chunked(by: Self.enqueueChunkSize) {
                guard let engine = self.engine else { return }
                engine.state.add(pendingRecordZoneChanges: chunk.map { .saveRecord(CKRecord.ID(recordName: $0, zoneID: Self.zoneID)) })
                try? await Task.sleep(nanoseconds: Self.enqueueChunkDelay)
            }
        }
    }

    /// Pulls and pushes right away. Without push notifications (not
    /// entitled) this plus the coordinator's timer is how other Macs'
    /// rows arrive.
    func syncNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            onActivity(nil)
        } catch {
            TLog.warning(.sync, "iCloud sync round failed", fields: ["error": String(describing: error)])
            onActivity(error.localizedDescription)
        }
    }

    /// "Alle Daten löschen" with sync on: deletes the zone, which every
    /// other Mac sees as a zone deletion and mirrors locally.
    func eraseEverywhere() {
        guard let engine else { return }
        engine.state.remove(pendingRecordZoneChanges: engine.state.pendingRecordZoneChanges)
        engine.state.add(pendingDatabaseChanges: [.deleteZone(Self.zoneID)])
    }

    // MARK: - CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        // In-flight work of an engine that `stop()` already dropped must not
        // write state or rows anymore.
        guard syncEngine === engine else { return }
        switch event {
        case .stateUpdate(let update):
            saveState(update.stateSerialization)

        case .accountChange(let change):
            handleAccountChange(change)

        case .fetchedDatabaseChanges(let changes):
            if changes.deletions.contains(where: { $0.zoneID == Self.zoneID }) {
                TLog.notice(.sync, "iCloud zone deleted elsewhere — erasing local statistics")
                database.eraseAllData()
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
                onRemoteErase()
            }

        case .fetchedRecordZoneChanges(let changes):
            for modification in changes.modifications { apply(modification.record) }
            for deletion in changes.deletions { database.deleteRecord(named: deletion.recordID.recordName) }

        case .sentRecordZoneChanges(let sent):
            handleFailedSaves(sent.failedRecordSaves, engine: syncEngine)

        case .sentDatabaseChanges(let sent):
            if sent.deletedZoneIDs.contains(Self.zoneID) {
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
            }

        case .didFetchChanges, .didSendChanges:
            onActivity(nil)

        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard syncEngine === engine else { return nil }
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !pending.isEmpty else { return nil }
        let database = self.database
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { recordID in
            guard let payload = database.syncFields(forRecordName: recordID.recordName) else {
                // Row gone (erased or never existed) — nothing to upload.
                syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
                return nil
            }
            let record = CKRecord(recordType: payload.table, recordID: recordID)
            for (column, value) in payload.fields { record[column] = Self.cloudValue(value) }
            return record
        }
    }

    // MARK: - Helpers

    private func apply(_ record: CKRecord) {
        guard let columns = SyncSchema.columns[record.recordType] else { return }
        var fields: [String: SyncSchema.Value] = [:]
        for (column, type) in columns {
            guard let raw = record[column] else { continue }
            switch type {
            case .integer: (raw as? NSNumber).map { fields[column] = .integer($0.int64Value) }
            case .double: (raw as? NSNumber).map { fields[column] = .double($0.doubleValue) }
            case .text: (raw as? String).map { fields[column] = .text($0) }
            }
        }
        database.applyRemoteRecord(named: record.recordID.recordName, fields: fields)
    }

    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange) {
        switch change.changeType {
        case .signIn:
            // The initial backlog upload is `start(uploadExisting:)`'s job
            // (fired explicitly when the user switches sync on) — this
            // event also fires on every cold start with no saved engine
            // state, which is not the same thing, and re-enqueueing the
            // whole backlog there would double the burst above.
            break
        case .signOut, .switchAccounts:
            // Another account's rows must not stay on this Mac; the engine
            // resets its own state for the new account.
            database.removeRemoteOriginRows()
            try? FileManager.default.removeItem(at: stateURL)
        @unknown default:
            break
        }
        TLog.notice(.sync, "iCloud account changed", fields: ["change": String(describing: change.changeType)])
    }

    private func handleFailedSaves(_ failures: [CKSyncEngine.Event.SentRecordZoneChanges.FailedRecordSave], engine: CKSyncEngine) {
        for failure in failures {
            let recordID = failure.record.recordID
            switch failure.error.code {
            case .zoneNotFound:
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            case .serverRecordChanged:
                // Append-only rows: the server copy is the same row.
                break
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited, .notAuthenticated:
                // Transient; the engine keeps these pending and retries.
                break
            default:
                TLog.error(.sync, "iCloud record save failed", fields: ["record": recordID.recordName, "error": String(describing: failure.error)])
                onActivity(failure.error.localizedDescription)
            }
        }
    }

    private static func cloudValue(_ value: SyncSchema.Value) -> CKRecordValue {
        switch value {
        case .integer(let int): return NSNumber(value: int)
        case .double(let double): return NSNumber(value: double)
        case .text(let string): return string as NSString
        }
    }

    private static func defaultStateURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("TalkRemind", isDirectory: true).appendingPathComponent("cloud-sync-state.json")
    }

    private func loadState() -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        do {
            return try JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
        } catch {
            TLog.warning(.sync, "iCloud sync state unreadable — starting fresh", fields: ["error": String(describing: error)])
            return nil
        }
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization) {
        do {
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        } catch {
            TLog.error(.sync, "failed to save iCloud sync state", fields: ["error": String(describing: error)])
        }
    }
}

private extension Array {
    func chunked(by size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
