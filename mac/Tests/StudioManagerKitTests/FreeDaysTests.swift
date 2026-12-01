import XCTest
@testable import StudioManagerKit

/// The free-days copy: only what a client could book, in the client's words.
final class FreeDaysTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        c.locale = Locale(identifier: "en_GB")
        return c
    }()

    private func d(_ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: m, day: day, hour: h))!
    }

    private func event(_ title: String, _ tier: CalendarTier, _ day: Int, from: Int = 9, to: Int = 18) -> StudioEvent {
        StudioEvent(title: title, tier: tier, start: d(11, day, from), end: d(11, day, to))
    }

    /// Mon 2 to Fri 13 Nov 2026, one of every kind of day.
    private var fortnight: [DayAvailability] {
        let events = [
            event("Fabrikam editorial", .confirmed, 2),
            event("Contoso lookbook", .firstOption, 3),
            event("Northwind campaign", .secondOption, 4),
            event("Dentist", .personal, 5, from: 10, to: 11),
            StudioEvent(title: "Lisbon trip", tier: .personal, start: d(11, 9), end: d(11, 11), isAllDay: true),
        ]
        return AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: d(11, 2), through: d(11, 13), events: events)
    }

    func testOnlyFreeDaysAreCopiedWithSecondOptionsIncluded() throws {
        let text = try XCTUnwrap(EmailBlock.freeOnly(days: fortnight, calendar: cal))
        XCTAssertEqual(text, """
            🟡 Wed 4 Nov: Available (2nd optioned)
            🟢 Thu 5 Nov: Available
            🟢 Fri 6 Nov: Available

            🟢 Wed 11 Nov: Available
            🟢 Thu 12 Nov: Available
            🟢 Fri 13 Nov: Available
            """)
    }

    func testNothingPrivateGoesWithIt() throws {
        let text = try XCTUnwrap(EmailBlock.freeOnly(days: fortnight, calendar: cal))
        for private_ in ["Fabrikam", "Contoso", "Northwind", "Dentist", "Lisbon", EmailBlock.notesHeading] {
            XCTAssertFalse(text.contains(private_), "\(private_) reached the client: \(text)")
        }
    }

    func testNoFreeDaysGivesNothingToCopy() {
        let booked = (2...6).map { event("Fabrikam editorial", .confirmed, $0) }
        let days = AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: d(11, 2), through: d(11, 6), events: booked)
        XCTAssertNil(EmailBlock.freeOnly(days: days, calendar: cal))
    }

    /// Pencils with one hold: a held day reads "Unavailable (pencilled)" and
    /// stays out, whatever it's called.
    func testAHeldDayStaysOutInPencilWords() throws {
        let days = AvailabilityEngine(rules: .default, calendar: cal,
                                      holds: HoldWording(style: .pencils, usesWeaker: false))
            .days(from: d(11, 2), through: d(11, 3),
                  events: [event("Contoso lookbook", .firstOption, 2)])
        let text = try XCTUnwrap(EmailBlock.freeOnly(days: days, calendar: cal))
        XCTAssertEqual(text, "🟢 Tue 3 Nov: Available")
    }
}
