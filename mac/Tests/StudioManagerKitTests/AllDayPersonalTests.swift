import XCTest
@testable import StudioManagerKit

/// The all-day rule.
///
/// An all-day entry carries no time information. It says something pertains to
/// that day, not that it consumes it. Reading it as a full-day commitment made
/// the least informative entries the most restrictive, so a bin-day reminder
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

    /// Friday 25 September 2026, the day Italy departs.
    private var fri: Date { d(2026, 9, 25) }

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

    /// Italy as it really sits in the calendar: 25 Sep 07:00 to 29 Sep 20:00.
    private var italy: StudioEvent {
        StudioEvent(title: "Italy", tier: .personal,
                    start: d(2026, 9, 25, 7), end: d(2026, 9, 29, 20))
    }

    // MARK: - Reminders no longer take the day

    func testBinDayDoesNotBlock() {
        XCTAssertFalse(reminder("Black binday", on: fri)
            .blocksWorkingDay(fri, rules: .default, calendar: cal))
    }

    func testBirthdayDoesNotBlock() {
        XCTAssertFalse(reminder("Deelys bday", on: fri)
            .blocksWorkingDay(fri, rules: .default, calendar: cal))
    }

    func testBinDayLeavesTheDayAvailableWithANote() {
        let result = day([reminder("Black binday", on: fri)], on: fri)
        XCTAssertEqual(result.kind, .availableWithNote(["Black binday"]))
        XCTAssertEqual(result.gridLabel, "Available (Note: Black binday)")
        XCTAssertEqual(result.clientLabel, "Available")
    }

    /// Friday 9 October in the real diary: bin day and nothing else. This was
    /// reported as Unavailable, losing a working Friday every fortnight.
    func testFridayWithOnlyRemindersIsAvailable() {
        let oct9 = d(2026, 10, 9)
        let result = day([reminder("Black binday", on: oct9)], on: oct9)
        XCTAssertTrue(result.kind.isAvailable)
        XCTAssertEqual(result.clientLabel, "Available")
    }

    // MARK: - Real commitments still take the day

    func testItalyBlocksTheFridayItDepartsOn() {
        // Departing at 07:00 covers the whole of 09:00-18:00.
        XCTAssertEqual(day([italy], on: fri).kind, .personalBlock(["Italy"]))
    }

    func testItalyBlocksFridayEvenSurroundedByReminders() {
        // The real Friday 25: the trip plus a bin day and a birthday. Only the
        // trip is a reason to be unavailable, and it is reason enough.
        let result = day([reminder("Black binday", on: fri),
                          reminder("Deelys bday", on: fri),
                          italy], on: fri)
        XCTAssertEqual(result.kind, .personalBlock(["Italy"]),
                       "only the trip should be named as the blocker")
        XCTAssertEqual(result.note,
                       "Personal: Italy; Personal: Black binday; Personal: Deelys bday")
    }

    func testMultiDayAllDayHolidayStillBlocks() {
        // A week off entered as all-day genuinely takes the days.
        let holiday = StudioEvent(title: "Holiday", tier: .personal,
                                  start: fri, end: d(2026, 9, 30), isAllDay: true)
        XCTAssertEqual(holiday.dayCount(in: cal), 5)
        XCTAssertEqual(day([holiday], on: fri).kind, .personalBlock(["Holiday"]))
    }

    func testTwoDayAllDayEventIsTheSmallestThatBlocks() {
        let twoDay = StudioEvent(title: "Long weekend", tier: .personal,
                                 start: fri, end: d(2026, 9, 27), isAllDay: true)
        XCTAssertEqual(twoDay.dayCount(in: cal), 2)
        XCTAssertTrue(twoDay.blocksWorkingDay(fri, rules: .default, calendar: cal))
    }

    func testShortTimedPersonalEventDoesNotBlock() {
        let climbing = StudioEvent(title: "Climbing", tier: .personal,
                                   start: d(2026, 9, 25, 19), end: d(2026, 9, 25, 21))
        XCTAssertEqual(day([climbing], on: fri).kind, .availableWithNote(["Climbing"]))
    }

    // MARK: - The threshold is a setting, not a constant

    func testThresholdOfOneRestoresTheOldBehaviour() {
        var rules = AvailabilityRules.default
        rules.allDayBlockMinimumDays = 1
        XCTAssertEqual(day([reminder("Black binday", on: fri)], on: fri, rules: rules).kind,
                       .personalBlock(["Black binday"]))
    }

    func testRaisingTheThresholdLetsLongerEventsThrough() {
        var rules = AvailabilityRules.default
        rules.allDayBlockMinimumDays = 4
        let threeDay = StudioEvent(title: "Short break", tier: .personal,
                                   start: fri, end: d(2026, 9, 28), isAllDay: true)
        XCTAssertEqual(threeDay.dayCount(in: cal), 3)
        XCTAssertFalse(threeDay.blocksWorkingDay(fri, rules: rules, calendar: cal))
    }
}
