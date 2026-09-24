import XCTest
@testable import TalkRemindCore

final class DatabaseSyncTests: XCTestCase {
    private func makeDB() throws -> TalkRemindDatabase {
        try TalkRemindDatabase(path: ":memory:")
    }

    func testRecordNameRoundTrip() {
        let name = SyncSchema.recordName(table: "nudges", uuid: "abc")
        XCTAssertEqual(SyncSchema.parse(recordName: name)?.table, "nudges")
        XCTAssertEqual(SyncSchema.parse(recordName: name)?.uuid, "abc")
        XCTAssertNil(SyncSchema.parse(recordName: "minute_stats:abc"))
        XCTAssertNil(SyncSchema.parse(recordName: "garbage"))
    }

    func testLocalInsertNotifiesWithRecordNameAndExposesFields() throws {
        let db = try makeDB()
        var created: [String] = []
        db.setLocalRecordObserver { created.append($0) }

        db.recordNudge(NudgeRecord(at: Date(timeIntervalSince1970: 1_800_000_000), bundleID: "com.example.App", style: .notable), suppressedBy: "exemptApp")

        XCTAssertEqual(created.count, 1)
        let payload = try XCTUnwrap(db.syncFields(forRecordName: created[0]))
        XCTAssertEqual(payload.table, "nudges")
        XCTAssertEqual(payload.fields["bundle_id"], .text("com.example.App"))
        XCTAssertEqual(payload.fields["at"], .double(1_800_000_000))
        XCTAssertEqual(payload.fields["suppressed_by"], .text("exemptApp"))
        XCTAssertEqual(payload.fields["fell_back"], .integer(0))
        XCTAssertNil(payload.fields["followed"], "NULL columns are omitted")
    }

    func testApplyRemoteInsertsOnceAndCountsInStats() throws {
        let db = try makeDB()
        var created: [String] = []
        db.setLocalRecordObserver { created.append($0) }
        let name = SyncSchema.recordName(table: "nudges", uuid: "remote-1")
        let fields: [String: SyncSchema.Value] = [
            "at": .double(Date().timeIntervalSince1970), "bundle_id": .text("com.example.Remote"),
            "style": .text("notable"), "fell_back": .integer(0)
        ]

        XCTAssertTrue(db.applyRemoteRecord(named: name, fields: fields))
        XCTAssertTrue(db.applyRemoteRecord(named: name, fields: fields), "re-applying the same record is a no-op, not an error")

        XCTAssertTrue(created.isEmpty, "remote rows must not be echoed back as local changes")
        XCTAssertEqual(db.nudgeCountsByApp(since: Date().addingTimeInterval(-60)).first?.count, 1)
        XCTAssertTrue(db.localRecordNames().isEmpty, "remote rows are not re-uploaded")
    }

    func testApplyRemoteRejectsUnknownTableAndMissingRequiredColumns() throws {
        let db = try makeDB()
        XCTAssertFalse(db.applyRemoteRecord(named: "minute_stats:x", fields: [:]))
        XCTAssertFalse(db.applyRemoteRecord(named: SyncSchema.recordName(table: "nudges", uuid: "y"), fields: ["bundle_id": .text("a")]))
    }

    func testDeleteRecordAndRemoveRemoteOriginRows() throws {
        let db = try makeDB()
        db.recordSpeedSample(mode: "typed", words: 10, seconds: 5)
        let local = try XCTUnwrap(db.localRecordNames().first)
        let remote = SyncSchema.recordName(table: "speed_samples", uuid: "remote-2")
        XCTAssertTrue(db.applyRemoteRecord(named: remote, fields: ["at": .double(1), "mode": .text("typed"), "words": .integer(3), "seconds": .double(2)]))

        db.removeRemoteOriginRows()
        XCTAssertNil(db.syncFields(forRecordName: remote))
        XCTAssertNotNil(db.syncFields(forRecordName: local))

        db.deleteRecord(named: local)
        XCTAssertNil(db.syncFields(forRecordName: local))
    }

    func testSettingsMergeKeepsPerMacState() {
        var local = Settings.default
        local.pausedUntil = Date(timeIntervalSince1970: 100)
        local.snoozedUntil = ["com.example.App": Date(timeIntervalSince1970: 200)]
        var remote = Settings.default
        remote.style = .screenBlock
        remote.exemptBundleIDs = ["com.example.Exempt"]
        remote.pausedUntil = nil

        let merged = SettingsSync.merge(remote: remote, into: local)

        XCTAssertEqual(merged.style, .screenBlock)
        XCTAssertEqual(merged.exemptBundleIDs, ["com.example.Exempt"])
        XCTAssertEqual(merged.pausedUntil, local.pausedUntil)
        XCTAssertEqual(merged.snoozedUntil, local.snoozedUntil)
    }
}
