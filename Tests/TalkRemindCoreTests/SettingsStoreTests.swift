import XCTest
@testable import TalkRemindCore

final class SettingsStoreTests: XCTestCase {
    func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("talkremind-settings-test-\(UUID().uuidString).json")
    }

    func testLoadReturnsDefaultsWhenFileDoesNotExist() {
        let url = tempURL()
        XCTAssertFalse(SettingsStore.fileExists(at: url))
        let settings = SettingsStore.load(from: url)
        XCTAssertEqual(settings.preset, Settings.default.preset)
        XCTAssertEqual(settings.style, Settings.default.style)
    }

    func testSaveAndLoadRoundTripsAllFields() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }

        var settings = Settings.default
        settings.style = .screenBlock
        settings.preset = .strict
        settings.sensitivity = SensitivityPreset.strict.defaults!
        settings.exemptBundleIDs.insert("com.example.TestApp")
        settings.snoozedUntil["com.example.Snoozed"] = Date(timeIntervalSince1970: 1_700_000_000)
        settings.pausedUntil = Date(timeIntervalSince1970: 1_700_001_000)
        settings.quietHours = QuietHours(enabled: true, startMinute: 60, endMinute: 120)
        settings.perAppOverrides["com.example.Override"] = AppOverride(style: .subtle, preset: .relaxed, disabled: false)

        SettingsStore.save(settings, to: url)
        XCTAssertTrue(SettingsStore.fileExists(at: url))

        let loaded = SettingsStore.load(from: url)
        XCTAssertEqual(loaded.style, .screenBlock)
        XCTAssertEqual(loaded.preset, .strict)
        XCTAssertEqual(loaded.sensitivity, SensitivityPreset.strict.defaults!)
        XCTAssertTrue(loaded.exemptBundleIDs.contains("com.example.TestApp"))
        XCTAssertEqual(loaded.snoozedUntil["com.example.Snoozed"], Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(loaded.pausedUntil, Date(timeIntervalSince1970: 1_700_001_000))
        XCTAssertEqual(loaded.quietHours, QuietHours(enabled: true, startMinute: 60, endMinute: 120))
        XCTAssertEqual(loaded.perAppOverrides["com.example.Override"], AppOverride(style: .subtle, preset: .relaxed, disabled: false))
    }

    func testCorruptedFileFallsBackToDefaultsRatherThanCrashing() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("not valid json { { {".utf8).write(to: url)

        let settings = SettingsStore.load(from: url)
        XCTAssertEqual(settings.preset, Settings.default.preset)
    }

    func testExemptionSurvivesARoundTrip() throws {
        // This is the exact bug from review-und-verbesserungen.md §1.1:
        // an exemption added in the Settings window must still be there
        // after a save/load cycle simulating a relaunch.
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }

        var settings = Settings.default
        settings.exemptBundleIDs.insert("com.apple.mail")
        SettingsStore.save(settings, to: url)

        let reloaded = SettingsStore.load(from: url)
        XCTAssertTrue(reloaded.exemptBundleIDs.contains("com.apple.mail"), "an exemption must survive a relaunch")
    }
}
