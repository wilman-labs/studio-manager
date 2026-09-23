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
