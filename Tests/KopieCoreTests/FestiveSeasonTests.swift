import XCTest
import KopieCore

final class FestiveSeasonTests: XCTestCase {

    private func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Midnight in the fixed UTC calendar.
    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        utcCalendar().date(from: DateComponents(year: year, month: month, day: day))!
    }

    func testWindowBoundaries() {
        let calendar = utcCalendar()
        XCTAssertFalse(FestiveSeason.isActive(on: date(2026, 11, 24), calendar: calendar))
        XCTAssertTrue(FestiveSeason.isActive(on: date(2026, 11, 25), calendar: calendar))
        XCTAssertTrue(FestiveSeason.isActive(on: date(2026, 11, 30), calendar: calendar))
        XCTAssertTrue(FestiveSeason.isActive(on: date(2026, 12, 1), calendar: calendar))
        XCTAssertTrue(FestiveSeason.isActive(on: date(2026, 12, 25), calendar: calendar))
        XCTAssertTrue(FestiveSeason.isActive(on: date(2026, 12, 31), calendar: calendar))
        XCTAssertTrue(FestiveSeason.isActive(on: date(2027, 1, 1), calendar: calendar))
        XCTAssertTrue(FestiveSeason.isActive(on: date(2027, 1, 6), calendar: calendar))
        XCTAssertFalse(FestiveSeason.isActive(on: date(2027, 1, 7), calendar: calendar))
        XCTAssertFalse(FestiveSeason.isActive(on: date(2026, 7, 4), calendar: calendar))
    }

    func testModes() {
        let calendar = utcCalendar()
        let inSeason = date(2026, 12, 15)
        let outOfSeason = date(2026, 7, 4)

        XCTAssertTrue(FestiveSeason.shouldShow(.automatic, on: inSeason, calendar: calendar))
        XCTAssertFalse(FestiveSeason.shouldShow(.automatic, on: outOfSeason, calendar: calendar))
        XCTAssertTrue(FestiveSeason.shouldShow(.always, on: outOfSeason, calendar: calendar))
        XCTAssertFalse(FestiveSeason.shouldShow(.off, on: inSeason, calendar: calendar))
    }

    func testRawModeFallsBackToAutomatic() {
        let calendar = utcCalendar()
        let inSeason = date(2026, 12, 15)
        let outOfSeason = date(2026, 7, 4)

        XCTAssertTrue(FestiveSeason.shouldShow(rawMode: "nonsense", on: inSeason, calendar: calendar))
        XCTAssertFalse(FestiveSeason.shouldShow(rawMode: "nonsense", on: outOfSeason, calendar: calendar))
        XCTAssertTrue(FestiveSeason.shouldShow(rawMode: "always", on: outOfSeason, calendar: calendar))
        XCTAssertFalse(FestiveSeason.shouldShow(rawMode: "off", on: inSeason, calendar: calendar))
    }

    func testGreeting() {
        let calendar = utcCalendar()
        XCTAssertEqual(FestiveSeason.greeting(on: date(2026, 12, 25), calendar: calendar),
                       "Merry Christmas! 🎄")
        XCTAssertEqual(FestiveSeason.greeting(on: date(2027, 1, 1), calendar: calendar),
                       "Happy New Year! ✨")
        XCTAssertEqual(FestiveSeason.greeting(on: date(2026, 11, 25), calendar: calendar),
                       "Happy Holidays! ❄️")
        XCTAssertNil(FestiveSeason.greeting(on: date(2026, 7, 4), calendar: calendar))
    }

    func testNextTransition() {
        let calendar = utcCalendar()
        XCTAssertEqual(FestiveSeason.nextTransition(after: date(2026, 11, 20), calendar: calendar),
                       date(2026, 11, 25))
        XCTAssertEqual(FestiveSeason.nextTransition(after: date(2026, 11, 26), calendar: calendar),
                       date(2027, 1, 7))
        XCTAssertEqual(FestiveSeason.nextTransition(after: date(2026, 12, 31), calendar: calendar),
                       date(2027, 1, 7))
        XCTAssertEqual(FestiveSeason.nextTransition(after: date(2027, 1, 3), calendar: calendar),
                       date(2027, 1, 7))
        XCTAssertEqual(FestiveSeason.nextTransition(after: date(2027, 1, 7), calendar: calendar),
                       date(2027, 11, 25))
        XCTAssertEqual(FestiveSeason.nextTransition(after: date(2026, 7, 4), calendar: calendar),
                       date(2026, 11, 25))
    }
}
