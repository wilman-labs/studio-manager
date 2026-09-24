import XCTest
@testable import StudioManagerKit

/// Does a birthday or a bin-day reminder block a working day on its own,
/// with no wedding involved? Isolates each event so the answer can't be
/// confused by something else landing on the same day.
final class AllDayPersonalTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    /// Friday 25 September 2026.
    private var fri: Date { d(2026, 9, 25) }

    private func allDay(_ title: String) -> StudioEvent {
        StudioEvent(title: title, tier: .personal, start: fri, end: fri, isAllDay: true)
    }

    private func kind(_ events: [StudioEvent]) -> DayAvailability.Kind {
        AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: fri, through: fri, events: events)[0].kind
    }

    func testBinDayAloneBlocksTheWholeWorkingDay() {
        XCTAssertEqual(kind([allDay("Black binday")]), .personalBlock(["Black binday"]),
                       "a bin-day reminder takes the day out")
    }

    func testBirthdayAloneBlocksTheWholeWorkingDay() {
        XCTAssertEqual(kind([allDay("Deelys bday")]), .personalBlock(["Deelys bday"]))
    }

    func testWeddingAloneBlocks() {
        XCTAssertEqual(kind([allDay("Kitty & Ruth Wedding")]), .personalBlock(["Kitty & Ruth Wedding"]))
    }

    /// All three together: every one of them is named as a blocker, so the
    /// day gives no clue that only the wedding is a real commitment.
    func testAllThreeTogetherAreAllTreatedAsBlockers() {
        let k = kind([allDay("Black binday"), allDay("Deelys bday"), allDay("Kitty & Ruth Wedding")])
        XCTAssertEqual(k, .personalBlock(["Black binday", "Deelys bday", "Kitty & Ruth Wedding"]))
    }

    /// The contrast: a timed personal event short enough to leave the day
    /// usable stays available.
    func testShortTimedPersonalEventDoesNotBlock() {
        let e = StudioEvent(title: "Climbing", tier: .personal,
                            start: d(2026, 9, 25, 19), end: d(2026, 9, 25, 21))
        XCTAssertEqual(kind([e]), .availableWithNote(["Climbing"]))
    }
}

/// The Italy trip as it actually sits in the calendar:
/// 25 Sep 2026 07:00 to 29 Sep 2026 20:00 BST.
extension AllDayPersonalTests {
    private var italy: StudioEvent {
        StudioEvent(title: "Italy", tier: .personal,
                    start: d(2026, 9, 25, 7), end: d(2026, 9, 29, 20))
    }

    func testItalyBlocksTheFridayItDepartsOn() {
        // Starting at 07:00 it covers the whole of 09:00-18:00, so Friday goes
        // regardless of what else is on. The bin day and birthday sharing that
        // Friday change nothing.
        let days = AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: fri, through: d(2026, 9, 29), events: [italy])
        XCTAssertEqual(days.first?.kind, .personalBlock(["Italy"]))
    }

    func testItalyStillBlocksFridayWithTheAllDayRuleRemoved() {
        // The point of the above: if all-day personal events stopped blocking,
        // Italy would carry on blocking Friday anyway, through the 4-hour
        // overlap rule. It's a timed event.
        XCTAssertFalse(italy.isAllDay)
        XCTAssertTrue(italy.blocksWorkingDay(fri, rules: .default, calendar: cal))
    }

    /// Friday 9 October: bin day and nothing else. This is the case that is
    /// actually wrong, and it recurs every fortnight.
    func testBinDayAloneStillLosesAFridayWithNoTripInvolved() {
        let binDay = StudioEvent(title: "Black binday", tier: .personal,
                                 start: d(2026, 10, 9), end: d(2026, 10, 9), isAllDay: true)
        let day = AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: d(2026, 10, 9), through: d(2026, 10, 9), events: [binDay])[0]
        XCTAssertEqual(day.kind, .personalBlock(["Black binday"]))
        XCTAssertEqual(day.clientLabel, "Unavailable",
                       "a client would be told this Friday is booked")
    }
}

extension AllDayPersonalTests {
    /// Friday 25 as it really is: the trip plus two all-day reminders.
    func testTimedEventsAreListedBeforeAllDayReminders() {
        let binDay = StudioEvent(title: "Black binday", tier: .personal,
                                 start: fri, end: fri, isAllDay: true)
        let bday = StudioEvent(title: "Deelys bday", tier: .personal,
                               start: fri, end: fri, isAllDay: true)
        let trip = StudioEvent(title: "Italy", tier: .personal,
                               start: d(2026, 9, 25, 7), end: d(2026, 9, 29, 20))

        let day = AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: fri, through: fri, events: [binDay, bday, trip])[0]

        XCTAssertEqual(day.note,
                       "Personal: Italy; Personal: Black binday; Personal: Deelys bday",
                       "the trip that blocked the day has to come first")
        XCTAssertEqual(day.kind, .personalBlock(["Italy", "Black binday", "Deelys bday"]))
    }

    func testTimedEventsStayInTimeOrderAmongThemselves() {
        let morning = StudioEvent(title: "Morning thing", tier: .personal,
                                  start: d(2026, 9, 25, 9), end: d(2026, 9, 25, 10))
        let evening = StudioEvent(title: "Evening thing", tier: .personal,
                                  start: d(2026, 9, 25, 19), end: d(2026, 9, 25, 20))
        let reminder = StudioEvent(title: "Bin day", tier: .personal,
                                   start: fri, end: fri, isAllDay: true)

        let day = AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: fri, through: fri, events: [reminder, evening, morning])[0]
        XCTAssertEqual(day.events.map(\.title), ["Morning thing", "Evening thing", "Bin day"])
    }
}
