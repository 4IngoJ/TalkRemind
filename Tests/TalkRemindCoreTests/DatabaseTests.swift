import XCTest
@testable import TalkRemindCore

final class DatabaseTests: XCTestCase {
    func makeInMemoryDB() throws -> TalkRemindDatabase {
        try TalkRemindDatabase(path: ":memory:")
    }

    func testRecordAndReadBackTypingRun() throws {
        let db = try makeInMemoryDB()
        let now = Date()
        let run = TypingRun(bundleID: "com.example.App", startedAt: now.addingTimeInterval(-10), lastCharAt: now, charCount: 250)
        db.recordTypingRun(run, nudged: true)

        let recent = db.recentTypingRuns(days: 1, now: now)
        XCTAssertEqual(recent.count, 1)
        XCTAssertEqual(recent.first?.charCount, 250)
        XCTAssertEqual(recent.first?.bundleID, "com.example.App")
    }

    func testRecentTypingRunsExcludesOldRows() throws {
        let db = try makeInMemoryDB()
        let now = Date()
        let oldRun = TypingRun(bundleID: "com.example.App", startedAt: now.addingTimeInterval(-10 * 86400), lastCharAt: now.addingTimeInterval(-10 * 86400), charCount: 100)
        let recentRun = TypingRun(bundleID: "com.example.App", startedAt: now.addingTimeInterval(-3600), lastCharAt: now, charCount: 200)
        db.recordTypingRun(oldRun, nudged: false)
        db.recordTypingRun(recentRun, nudged: false)

        let recent = db.recentTypingRuns(days: 7, now: now)
        XCTAssertEqual(recent.count, 1)
        XCTAssertEqual(recent.first?.charCount, 200)
    }

    func testTodaysTotalsComputesShareFromTypedAndDictated() throws {
        let db = try makeInMemoryDB()
        let now = Date()
        // 570 chars / 5.7 avg = 100 typed words
        let run = TypingRun(bundleID: "com.example.App", startedAt: now, lastCharAt: now, charCount: 570)
        db.recordTypingRun(run, nudged: false)
        let event = DictationEvent(at: now, targetBundleID: "com.example.App", sourceApp: "com.example.Dictation", estimatedWords: 100, tier: .tier1CharCountJump, confidence: 0.9)
        db.recordDictationEvent(event)

        let totals = db.todaysTotals(now: now)
        XCTAssertEqual(totals.typedWords, 100)
        XCTAssertEqual(totals.dictatedWords, 100)
        XCTAssertEqual(totals.dictationShare, 0.5)
    }

    func testTodaysTotalsExcludesCorrectionRunsFromTypedCount() throws {
        let db = try makeInMemoryDB()
        let now = Date()
        var correctionRun = TypingRun(bundleID: "com.example.App", startedAt: now, lastCharAt: now, charCount: 570)
        correctionRun.isCorrectionAfterPaste = true
        db.recordTypingRun(correctionRun, nudged: false)

        let totals = db.todaysTotals(now: now)
        XCTAssertEqual(totals.typedWords, 0, "correction-after-paste runs shouldn't inflate the 'typed instead of dictated' count")
    }

    func testTodaysTotalsReturnsNilShareWithNoData() throws {
        let db = try makeInMemoryDB()
        let totals = db.todaysTotals(now: Date())
        XCTAssertNil(totals.dictationShare)
    }

    func testDailyBreakdownBucketsByCalendarDay() throws {
        let db = try makeInMemoryDB()
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!.addingTimeInterval(3600)

        db.recordTypingRun(TypingRun(bundleID: "com.example.App", startedAt: today.addingTimeInterval(3600), lastCharAt: today.addingTimeInterval(3600), charCount: 57), nudged: false)
        db.recordDictationEvent(DictationEvent(at: yesterday, targetBundleID: "com.example.App", sourceApp: "com.example.Dictation", estimatedWords: 20, tier: .tier1CharCountJump, confidence: 0.9))

        let breakdown = db.dailyBreakdown(days: 7, now: now)
        XCTAssertEqual(breakdown.count, 7)
        XCTAssertEqual(breakdown.last?.typedWords, 10) // 57 chars / 5.7
        XCTAssertEqual(breakdown.last?.dictatedWords, 0)
        XCTAssertEqual(breakdown[breakdown.count - 2].dictatedWords, 20)
    }

    func testDailyBreakdownExcludesRowsOutsideWindow() throws {
        let db = try makeInMemoryDB()
        let now = Date()
        let longAgo = now.addingTimeInterval(-30 * 86400)
        db.recordTypingRun(TypingRun(bundleID: "com.example.App", startedAt: longAgo, lastCharAt: longAgo, charCount: 570), nudged: false)

        let breakdown = db.dailyBreakdown(days: 7, now: now)
        XCTAssertEqual(breakdown.reduce(0) { $0 + $1.typedWords }, 0)
    }

    func testRecordNudgeWithSuppressionReason() throws {
        let db = try makeInMemoryDB()
        let record = NudgeRecord(at: Date(), bundleID: "com.example.App", style: .notable)
        db.recordNudge(record, suppressedBy: "exemptApp")
        // No crash, no throw — this test mainly guards against a schema/SQL mismatch regression.
    }

    func testNudgeCountsByAppCountsOnlyShownNudges() throws {
        let db = try makeInMemoryDB()
        let now = Date()
        let shown = NudgeRecord(at: now, bundleID: "com.example.App", style: .notable)
        db.recordNudge(shown)
        db.recordNudge(shown)
        db.recordNudge(shown, suppressedBy: "calibrationActive")
        db.recordNudge(NudgeRecord(at: now, bundleID: "com.example.Other", style: .notable), suppressedBy: "exemptApp")

        let counts = db.nudgeCountsByApp(since: now.addingTimeInterval(-60))

        XCTAssertEqual(counts.count, 1)
        XCTAssertEqual(counts.first?.bundleID, "com.example.App")
        XCTAssertEqual(counts.first?.count, 2)
    }

    func testRecentRowsAreNewestFirstWithRowIDColumn() throws {
        let db = try makeInMemoryDB()
        db.recordNudge(NudgeRecord(at: Date(), bundleID: "com.example.First", style: .notable))
        db.recordNudge(NudgeRecord(at: Date(), bundleID: "com.example.Second", style: .notable), suppressedBy: "exemptApp")

        let snapshot = try db.dbQueue.read { try TalkRemindDatabase.recentRows($0, table: "nudges", limit: 10) }

        XCTAssertEqual(snapshot.columns.first, "#")
        XCTAssertTrue(snapshot.columns.contains("bundle_id"))
        XCTAssertEqual(snapshot.rows.count, 2)
        XCTAssertTrue(snapshot.rows[0].contains("com.example.Second"))
        XCTAssertTrue(snapshot.rows[0].contains("exemptApp"))
    }

    func testObserveRecentRowsRejectsUnknownTable() throws {
        let db = try makeInMemoryDB()
        XCTAssertNil(db.observeRecentRows(of: "nudges; DROP TABLE nudges") { _ in })
    }

    func testObserveRecentRowsPushesNewRows() throws {
        let db = try makeInMemoryDB()
        let sawInsert = expectation(description: "observation delivers the inserted row")
        let token = db.observeRecentRows(of: "nudges") { snapshot in
            if snapshot.rows.count == 1 { sawInsert.fulfill() }
        }
        XCTAssertNotNil(token)

        db.recordNudge(NudgeRecord(at: Date(), bundleID: "com.example.Live", style: .notable))

        wait(for: [sawInsert], timeout: 2)
        withExtendedLifetime(token) {}
    }

    func testExportJSONContainsRecordedRun() throws {
        let db = try makeInMemoryDB()
        let run = TypingRun(bundleID: "com.example.App", startedAt: Date(), lastCharAt: Date(), charCount: 321)
        db.recordTypingRun(run, nudged: false)

        let data = db.exportJSON()
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let typingRuns = try XCTUnwrap(json["typing_runs"] as? [[String: Any]])
        XCTAssertEqual(typingRuns.count, 1)
        XCTAssertEqual(typingRuns.first?["bundle_id"] as? String, "com.example.App")
        XCTAssertEqual(typingRuns.first?["chars"] as? String, "321")
    }

    func testExportCSVContainsHeaderAndRow() throws {
        let db = try makeInMemoryDB()
        let run = TypingRun(bundleID: "com.example.App", startedAt: Date(), lastCharAt: Date(), charCount: 321)
        db.recordTypingRun(run, nudged: false)

        let csv = db.exportCSV()
        XCTAssertTrue(csv.contains("# typing_runs"))
        XCTAssertTrue(csv.contains("bundle_id"))
        XCTAssertTrue(csv.contains("com.example.App"))
        XCTAssertTrue(csv.contains("321"))
    }

    func testEraseAllDataRemovesEverything() throws {
        let db = try makeInMemoryDB()
        let run = TypingRun(bundleID: "com.example.App", startedAt: Date(), lastCharAt: Date(), charCount: 100)
        db.recordTypingRun(run, nudged: false)
        db.recordDictationEvent(DictationEvent(at: Date(), targetBundleID: "com.example.App", sourceApp: "com.example.Dict", estimatedWords: 10, tier: .tier1CharCountJump, confidence: 0.9))
        db.recordNudge(NudgeRecord(at: Date(), bundleID: "com.example.App", style: .notable))

        XCTAssertFalse(db.recentTypingRuns(days: 1).isEmpty)

        db.eraseAllData()

        XCTAssertTrue(db.recentTypingRuns(days: 1).isEmpty)
        let totals = db.todaysTotals()
        XCTAssertEqual(totals.typedWords, 0)
        XCTAssertEqual(totals.dictatedWords, 0)
    }

    // MARK: V13 time savings

    func testWordsPerSecondNilBelowMinimumWords() throws {
        let db = try makeInMemoryDB()
        db.recordSpeedSample(mode: "typed", words: 500, seconds: 100) // below the 2000-word floor
        XCTAssertNil(db.wordsPerSecond(mode: "typed"))
    }

    func testWordsPerSecondComputedAboveMinimumWords() throws {
        let db = try makeInMemoryDB()
        // 2500 words over 500 seconds = 5 words/sec, split across two samples.
        db.recordSpeedSample(mode: "typed", words: 1500, seconds: 300)
        db.recordSpeedSample(mode: "typed", words: 1000, seconds: 200)
        XCTAssertEqual(db.wordsPerSecond(mode: "typed") ?? -1, 5.0, accuracy: 0.001)
    }

    func testTimeSavedNilWithoutBothSpeeds() throws {
        let db = try makeInMemoryDB()
        db.recordSpeedSample(mode: "typed", words: 3000, seconds: 600) // only typed speed known
        XCTAssertNil(db.timeSaved(dictatedWords: 100))
    }

    func testTimeSavedComputesRealDifference() throws {
        let db = try makeInMemoryDB()
        db.recordSpeedSample(mode: "typed", words: 3000, seconds: 3000)     // 1 word/sec typed
        db.recordSpeedSample(mode: "dictated", words: 3000, seconds: 1000) // 3 words/sec dictated
        // 300 dictated words: typing them would take 300s, dictating took 100s -> 200s saved.
        let saved = db.timeSaved(dictatedWords: 300)
        XCTAssertEqual(saved ?? -1, 200, accuracy: 0.01)
    }

    func testTimeSavedNeverNegative() throws {
        let db = try makeInMemoryDB()
        // Deliberately implausible: "dictated" faster is normal, but guard
        // against a negative result if dictated ever measured slower.
        db.recordSpeedSample(mode: "typed", words: 3000, seconds: 1000)    // 3 words/sec
        db.recordSpeedSample(mode: "dictated", words: 3000, seconds: 3000) // 1 word/sec
        let saved = db.timeSaved(dictatedWords: 100)
        XCTAssertEqual(saved ?? -1, 0, accuracy: 0.01)
    }

    func testMigrationIsIdempotent() throws {
        // Opening the same on-disk file twice must not fail (migrator re-runs safely).
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("talkremind-test-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        _ = try TalkRemindDatabase(path: tempURL.path)
        _ = try TalkRemindDatabase(path: tempURL.path) // second open, same file
    }
}
