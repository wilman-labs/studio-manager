import XCTest
@testable import StudioManagerKit

/// The all-day rule.
///
/// An all-day entry carries no time information. It says something pertains to
/// that day, not that it consumes it. Reading it as a full-day commitment made
/// the least informative entries the most restrictive, so a routine reminder
/// turned work away. Length is what separates a marker from a trip.
final class AllDayPersonalTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    /// A Friday, the day the trip departs.
    private var fri: Date { d(2026, 5, 15) }

    private func reminder(_ title: String, on day: Date) -> StudioEvent {
        StudioEvent(title: title, tier: .personal, start: day, end: day, isAllDay: true)
    }

    private func engine(_ rules: AvailabilityRules = .default) -> AvailabilityEngine {
        AvailabilityEngine(rules: rules, calendar: cal)
    }

    private func day(_ events: [StudioEvent], on day: Date,
                     rules: AvailabilityRules = .default) -> DayAvailability {
        engine(rules).days(from: day, through: day, events: events)[0]
    }

    /// Leaves at 07:00 on the Friday and returns the following Tuesday.
    private var trip: StudioEvent {
        StudioEvent(title: "Trip", tier: .personal,
                    start: d(2026, 5, 15, 7), end: d(2026, 5, 19, 20))
    }

    // MARK: - Reminders no longer take the day

    func testRoutineReminderDoesNotBlock() {
        XCTAssertFalse(reminder("Recycling out", on: fri)
            .blocksWorkingDay(fri, rules: .default, calendar: cal))
    }

    func testBirthdayDoesNotBlock() {
        XCTAssertFalse(reminder("Robins bday", on: fri)
            .blocksWorkingDay(fri, rules: .default, calendar: cal))
    }

    func testRoutineReminderLeavesTheDayAvailableWithANote() {
        let result = day([reminder("Recycling out", on: fri)], on: fri)
        XCTAssertEqual(result.kind, .availableWithNote(["Recycling out"]))
        XCTAssertEqual(result.gridLabel, "Available (Note: Recycling out)")
        XCTAssertEqual(result.clientLabel, "Available")
    }

    /// A Friday with one reminder and nothing else. This was reported as
    /// Unavailable, losing a working day to a routine reminder.
    func testFridayWithOnlyRemindersIsAvailable() {
        let quietFriday = d(2026, 5, 22)
        let result = day([reminder("Recycling out", on: quietFriday)], on: quietFriday)
        XCTAssertTrue(result.kind.isAvailable)
        XCTAssertEqual(result.clientLabel, "Available")
    }

    // MARK: - Real commitments still take the day

    func testTripBlocksTheFridayItDepartsOn() {
        // Departing at 07:00 covers the whole of 09:00-18:00.
        XCTAssertEqual(day([trip], on: fri).kind, .personalBlock(["Trip"]))
    }

    func testTripBlocksFridayEvenSurroundedByReminders() {
        // The trip plus a reminder and a birthday. Only the
        // trip is a reason to be unavailable, and it is reason enough.
        let result = day([reminder("Recycling out", on: fri),
                          reminder("Robins bday", on: fri),
                          trip], on: fri)
        XCTAssertEqual(result.kind, .personalBlock(["Trip"]),
                       "only the trip should be named as the blocker")
        XCTAssertEqual(result.note,
                       "Personal: Trip; Personal: Recycling out; Personal: Robins bday")
    }

    func testMultiDayAllDayHolidayStillBlocks() {
        // A week off entered as all-day genuinely takes the days.
        let holiday = StudioEvent(title: "Holiday", tier: .personal,
                                  start: fri, end: d(2026, 5, 20), isAllDay: true)
        XCTAssertEqual(holiday.dayCount(in: cal), 5)
        XCTAssertEqual(day([holiday], on: fri).kind, .personalBlock(["Holiday"]))
    }

    func testTwoDayAllDayEventIsTheSmallestThatBlocks() {
        let twoDay = StudioEvent(title: "Long weekend", tier: .personal,
                                 start: fri, end: d(2026, 5, 17), isAllDay: true)
        XCTAssertEqual(twoDay.dayCount(in: cal), 2)
        XCTAssertTrue(twoDay.blocksWorkingDay(fri, rules: .default, calendar: cal))
    }

    func testShortTimedPersonalEventDoesNotBlock() {
        let pottery = StudioEvent(title: "Pottery class", tier: .personal,
                                   start: d(2026, 5, 15, 19), end: d(2026, 5, 15, 21))
        XCTAssertEqual(day([pottery], on: fri).kind, .availableWithNote(["Pottery class"]))
    }

    // MARK: - The threshold is a setting, not a constant

    func testThresholdOfOneRestoresTheOldBehaviour() {
        var rules = AvailabilityRules.default
        rules.allDayBlockMinimumDays = 1
        XCTAssertEqual(day([reminder("Recycling out", on: fri)], on: fri, rules: rules).kind,
                       .personalBlock(["Recycling out"]))
    }

    func testRaisingTheThresholdLetsLongerEventsThrough() {
        var rules = AvailabilityRules.default
        rules.allDayBlockMinimumDays = 4
        let threeDay = StudioEvent(title: "Short break", tier: .personal,
                                   start: fri, end: d(2026, 5, 18), isAllDay: true)
        XCTAssertEqual(threeDay.dayCount(in: cal), 3)
        XCTAssertFalse(threeDay.blocksWorkingDay(fri, rules: rules, calendar: cal))
    }
}
