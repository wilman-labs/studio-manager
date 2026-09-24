import XCTest
@testable import StudioManagerKit

/// Task feeds put zero-duration events in the calendar: the real VAT return
/// comes from a Capsule Tasks subscription as 15:00-15:00, repeating
/// quarterly. Whether one of those costs a working day depends entirely on
/// which tier its calendar is mapped to.
final class ZeroDurationTaskTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    private var mon: Date { d(2026, 10, 5) }

    private func task(_ tier: CalendarTier) -> StudioEvent {
        // 15:00 to 15:00, inside working hours but occupying none of them.
        StudioEvent(title: "VAT return", tier: tier,
                    start: d(2026, 10, 5, 15), end: d(2026, 10, 5, 15),
                    calendarTitle: "Capsule Tasks")
    }

    private func day(_ events: [StudioEvent]) -> DayAvailability {
        AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: mon, through: mon, events: events)[0]
    }

    func testOnPersonalAZeroDurationTaskIsOnlyANote() {
        // Nothing of the working day is taken, so the 4-hour rule can't fire.
        XCTAssertFalse(task(.personal).blocksWorkingDay(mon, rules: .default, calendar: cal))
        XCTAssertEqual(day([task(.personal)]).kind, .availableWithNote(["VAT return"]))
        XCTAssertEqual(day([task(.personal)]).clientLabel, "Available")
    }

    /// The trap. Duration is only consulted for personal events. On the
    /// bookings or options calendars, presence alone decides the day, so a
    /// task with no duration at all takes it out.
    func testOnConfirmedAZeroDurationTaskStillTakesTheWholeDay() {
        XCTAssertEqual(day([task(.confirmed)]).kind, .confirmed)
        XCTAssertEqual(day([task(.confirmed)]).clientLabel, "Unavailable")
    }

    func testOnFirstOptionAZeroDurationTaskStillTakesTheWholeDay() {
        XCTAssertEqual(day([task(.firstOption)]).clientLabel, "Unavailable (1st optioned)")
    }

    func testOnSecondOptionAZeroDurationTaskTellsAClientItIsPencilled() {
        XCTAssertEqual(day([task(.secondOption)]).clientLabel, "Available (2nd optioned)")
    }

    /// Repeating quarterly, so the cost of mapping a task feed to the wrong
    /// tier is four lost days a year per task.
    func testAQuarterlyTaskCostsFourDaysAYearOnTheWrongTier() {
        let quarters = [d(2026, 10, 5), d(2027, 1, 5), d(2027, 4, 5), d(2027, 7, 5)]
        let blocked = quarters.filter { q in
            let t = StudioEvent(title: "VAT return", tier: .confirmed,
                                start: cal.date(bySettingHour: 15, minute: 0, second: 0, of: q)!,
                                end: cal.date(bySettingHour: 15, minute: 0, second: 0, of: q)!)
            return !AvailabilityEngine(rules: .default, calendar: cal)
                .days(from: q, through: q, events: [t])[0].kind.isAvailable
        }
        XCTAssertEqual(blocked.count, 4)
    }
}
