import XCTest
@testable import StudioManagerKit

/// Events marked Free in Calendar.app.
///
/// Free counts only on the personal calendar. On a booking or hold calendar it
/// is ignored: a 1st option marked Free once went to a client as Available.
/// Feeds can mark all-day events Free without anyone choosing it, so Free there
/// can't be trusted to mean "not a hold".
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

    /// The bug that reached a client: an all-day 1st option, marked Free.
    func testAFreeFirstOptionStillHoldsTheDay() {
        let held = StudioEvent(title: "Contoso hold", tier: .firstOption,
                               start: mon, end: mon, isAllDay: true, busyState: .free)
        let result = day([held])
        XCTAssertEqual(result.kind, .firstOption)
        XCTAssertEqual(result.clientLabel, "Unavailable (1st optioned)")
        XCTAssertFalse(result.kind.isAvailable)
    }

    func testFreeNeverLoosensABookingOrHoldCalendar() {
        let expected: [CalendarTier: DayAvailability.Kind] = [
            .confirmed: .confirmed, .firstOption: .firstOption, .secondOption: .secondOption,
        ]
        for (tier, kind) in expected {
            for allDay in [true, false] {
                let event = StudioEvent(title: "Fabrikam editorial", tier: tier,
                                        start: allDay ? mon : d(2026, 10, 5, 9),
                                        end: allDay ? mon : d(2026, 10, 5, 18),
                                        isAllDay: allDay, busyState: .free)
                XCTAssertEqual(day([event]).kind, kind, "\(tier), all-day \(allDay)")
            }
        }
    }

    func testAFreeBookingStillOutranksAPersonalBlock() {
        let job = StudioEvent(title: "Fabrikam editorial", tier: .confirmed,
                              start: mon, end: mon, isAllDay: true, busyState: .free)
        let trip = StudioEvent(title: "Trip", tier: .personal,
                               start: mon, end: d(2026, 10, 7), isAllDay: true)
        XCTAssertEqual(day([job, trip]).kind, .confirmed)
    }

    func testTheFreeEventStillAppearsInTheNotes() {
        let deadline = StudioEvent(title: "Tax deadline", tier: .personal,
                              start: mon, end: d(2026, 10, 7), isAllDay: true, busyState: .free)
        XCTAssertTrue(day([deadline]).note.contains("Personal: Tax deadline"),
                      "kept from blocking, not hidden")
    }

    // MARK: - Show As unset or busy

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

    func testAFreePersonalEventIsANote() {
        // Free still counts on personal: a long Free event there is a marker.
        let open = StudioEvent(title: "Open studio", tier: .personal,
                               start: d(2026, 10, 5, 9), end: d(2026, 10, 5, 18), busyState: .free)
        XCTAssertEqual(day([open]).kind, .availableWithNote(["Open studio"]))
    }
}

/// What happens to the tax deadline depending on which calendar it is moved to,
/// and what a client would be told in each case.
extension FreeEventTests {
    private func deadline(_ tier: CalendarTier, _ state: EventBusyState) -> StudioEvent {
        StudioEvent(title: "Tax deadline", tier: tier,
                    start: mon, end: mon, isAllDay: true, busyState: state)
    }

    /// On a booking or hold calendar the deadline is read as what the
    /// calendar says it is, Free or not. Reminders belong on personal.
    func testOnABookingOrHoldCalendarShowAsChangesNothing() {
        for state in [EventBusyState.free, .busy] {
            XCTAssertEqual(day([deadline(.confirmed, state)]).clientLabel, "Unavailable", state.rawValue)
            XCTAssertEqual(day([deadline(.secondOption, state)]).clientLabel, "Available (2nd optioned)",
                           state.rawValue)
        }
    }

    /// Personal survives both, because a single-day all-day event is a note
    /// whatever Show As says.
    func testOnPersonalTheClientIsToldAvailableEitherWay() {
        for state in [EventBusyState.free, .busy, .unspecified] {
            let result = day([deadline(.personal, state)])
            XCTAssertEqual(result.clientLabel, "Available", "broke with \(state.rawValue)")
            XCTAssertTrue(result.note.contains("Tax deadline"), "still visible to you")
        }
    }
}
