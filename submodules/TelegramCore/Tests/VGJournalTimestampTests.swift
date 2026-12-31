import XCTest
import Foundation
@testable import TelegramCore

final class VGJournalTimestampTests: XCTestCase {
    func testEventTimestampRetainsSecondsAndLocalDate() throws {
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let moscow = try XCTUnwrap(TimeZone(secondsFromGMT: 10800))
        XCTAssertEqual(vgJournalTimestampText(1735689599, ru: true, timeZone: utc), "31.12.2024 23:59:59")
        XCTAssertEqual(vgJournalTimestampText(1735689599, ru: true, timeZone: moscow), "01.01.2025 02:59:59")
        XCTAssertEqual(vgJournalTimestampText(1735689599, ru: false, timeZone: utc), "2024-12-31 23:59:59")
        XCTAssertEqual(vgJournalTimestampText(0, ru: false, timeZone: utc), "Time unknown")
    }
}
