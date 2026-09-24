import XCTest
@testable import StudioManagerKit

/// Events marked Free in Calendar.app.
///
/// A VAT return is a deadline sitting on a day, not a day spent working on it,
/// and it lives on the bookings calendar where everything otherwise blocks
/// unconditionally. Free is excluded from deciding a status on every tier.
final class FreeEventTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h, minute: min))!
    }

    /// Monday 5 October 2026.
    private var mon: Date { d(2026, 10, 5) }

    private func day(_ events: [StudioEvent]) -> DayAvailability {
        AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: mon, through: mon, events: events)[0]
    }

    /// The real Monday 5 October: a quarterly VAT deadline on the bookings
    /// calendar, an Ocado delivery at 15:00 and a film night at 19:30.
    func testVATReturnDayIsAvailable() {
        let vat = StudioEvent(title: "VAT return", tier: .confirmed,
                              start: mon, end: mon, isAllDay: true, busyState: .free)
        let ocado = StudioEvent(title: "DO Ocado order", tier: .personal,
                                start: d(2026, 10, 5, 15), end: d(2026, 10, 5, 15, 30))
        let film = StudioEvent(title: "MFC", tier: .personal,
                               start: d(2026, 10, 5, 19, 30), end: d(2026, 10, 5, 22))

        let result = day([vat, ocado, film])
        XCTAssertTrue(result.kind.isAvailable, "a tax deadline is not a booking")
        XCTAssertEqual(result.clientLabel, "Available")
        XCTAssertEqual(result.kind, .availableWithNote(["DO Ocado order", "MFC"]))
    }

    func testTheFreeEventStillAppearsInTheNotes() {
        let vat = StudioEvent(title: "VAT return", tier: .confirmed,
                              start: mon, end: mon, isAllDay: true, busyState: .free)
        XCTAssertTrue(day([vat]).note.contains("Confirmed: VAT return"),
                      "excluded from the status, not hidden")
    }

    // MARK: - Nothing else loosens

    func testBusyConfirmedAllDayEventStillBlocks() {
        // A genuine all-day booking must keep blocking. Missing one of these
        // is a double-booking with a client.
        let job = StudioEvent(title: "Studio day", tier: .confirmed,
                              start: mon, end: mon, isAllDay: true, busyState: .busy)
        XCTAssertEqual(day([job]).kind, .confirmed)
    }

    func testUnspecifiedStillBlocks() {
        // EventKit's .notSupported, which is also what a new event starts as.
        // Only a deliberate Free should loosen anything.
        let job = StudioEvent(title: "Studio day", tier: .confirmed,
                              start: mon, end: mon, isAllDay: true, busyState: .unspecified)
        XCTAssertEqual(day([job]).kind, .confirmed)
        XCTAssertTrue(EventBusyState.unspecified.blocksByDefault)
        XCTAssertFalse(EventBusyState.free.blocksByDefault)
    }

    func testFreeBeatsDurationOnAPersonalEvent() {
        // Free wins over every other blocking rule, including a multi-day
        // all-day span and a long timed overlap.
        let longAllDay = StudioEvent(title: "Tax quarter", tier: .personal,
                                     start: mon, end: d(2026, 10, 9),
                                     isAllDay: true, busyState: .free)
        XCTAssertFalse(longAllDay.blocksWorkingDay(mon, rules: .default, calendar: cal))

        let longTimed = StudioEvent(title: "Open studio", tier: .personal,
                                    start: d(2026, 10, 5, 9), end: d(2026, 10, 5, 18),
                                    busyState: .free)
        XCTAssertFalse(longTimed.blocksWorkingDay(mon, rules: .default, calendar: cal))
    }

    func testFreeFirstOptionDoesNotHoldTheDay() {
        let held = StudioEvent(title: "Pencil", tier: .firstOption,
                               start: d(2026, 10, 5, 9), end: d(2026, 10, 5, 18),
                               busyState: .free)
        XCTAssertEqual(day([held]).kind, .available)
    }
}
