import XCTest
@testable import TalkRemindCore

final class QuietHoursTests: XCTestCase {
    var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    func date(hour: Int, minute: Int = 0) -> Date {
        utc.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
    }

    func testDisabledIsNeverActive() {
        let hours = QuietHours(enabled: false, startMinute: 0, endMinute: 23 * 60)
        XCTAssertFalse(hours.isActive(at: date(hour: 12), calendar: utc))
    }

    func testSimpleDaytimeWindow() {
        let hours = QuietHours(enabled: true, startMinute: 9 * 60, endMinute: 17 * 60)
        XCTAssertTrue(hours.isActive(at: date(hour: 12), calendar: utc))
        XCTAssertFalse(hours.isActive(at: date(hour: 8), calendar: utc))
        XCTAssertFalse(hours.isActive(at: date(hour: 17), calendar: utc)) // end is exclusive
    }

    func testStartBoundaryIsInclusive() {
        let hours = QuietHours(enabled: true, startMinute: 9 * 60, endMinute: 17 * 60)
        XCTAssertTrue(hours.isActive(at: date(hour: 9, minute: 0), calendar: utc))
    }

    func testOvernightWraparound() {
        let hours = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        XCTAssertTrue(hours.isActive(at: date(hour: 23), calendar: utc))
        XCTAssertTrue(hours.isActive(at: date(hour: 3), calendar: utc))
        XCTAssertTrue(hours.isActive(at: date(hour: 6, minute: 59), calendar: utc))
        XCTAssertFalse(hours.isActive(at: date(hour: 7, minute: 0), calendar: utc))
        XCTAssertFalse(hours.isActive(at: date(hour: 12), calendar: utc))
    }

    func testZeroLengthWindowIsNeverActive() {
        let hours = QuietHours(enabled: true, startMinute: 9 * 60, endMinute: 9 * 60)
        XCTAssertFalse(hours.isActive(at: date(hour: 9), calendar: utc))
        XCTAssertFalse(hours.isActive(at: date(hour: 23), calendar: utc))
    }
}
