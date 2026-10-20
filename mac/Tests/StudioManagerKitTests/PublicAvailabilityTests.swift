import XCTest
@testable import StudioManagerKit

/// What may leave the machine.
///
/// The diary stays private; availability is readable. These tests are the
/// boundary: if one fails, something private has reached an endpoint an agent
/// can call.
final class PublicAvailabilityTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    private var mon: Date { d(2026, 10, 5) }

    /// Every tier, every status, each with a title that must never escape.
    private var sensitiveDiary: [StudioEvent] {
        [
            StudioEvent(title: "Vogue editorial", tier: .confirmed,
                        start: d(2026, 10, 5, 9), end: d(2026, 10, 5, 18)),
            StudioEvent(title: "Burberry hold", tier: .firstOption,
                        start: d(2026, 10, 6, 9), end: d(2026, 10, 6, 18)),
            StudioEvent(title: "Tescos GSP", tier: .secondOption,
                        start: d(2026, 10, 7, 9), end: d(2026, 10, 7, 18)),
            StudioEvent(title: "Kitty & Ruth Wedding", tier: .personal,
                        start: d(2026, 10, 8, 7), end: d(2026, 10, 9, 20)),
            StudioEvent(title: "Deelys bday", tier: .personal,
                        start: d(2026, 10, 9), end: d(2026, 10, 9), isAllDay: true),
        ]
    }

    private var secrets: [String] {
        ["Vogue", "Burberry", "Tescos", "GSP", "Kitty", "Ruth", "Wedding",
         "Deely", "editorial", "hold", "bday"]
    }

    private func projected() -> [PublicDay] {
        AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: mon, through: d(2026, 10, 9), events: sensitiveDiary)
            .map { $0.publicProjection(calendar: cal) }
    }

    // MARK: - Nothing private escapes

    func testNoEventTitleSurvivesTheProjection() throws {
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(projected()), encoding: .utf8))
        for secret in secrets {
            XCTAssertFalse(json.localizedCaseInsensitiveContains(secret),
                           "'\(secret)' reached the public projection: \(json)")
        }
    }

    func testTheNotesFieldHasNoRouteOut() throws {
        // The grid label and the note are where the diary lives. Neither has a
        // corresponding property on PublicDay, so this is really asserting the
        // type hasn't grown one.
        let day = AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: mon, through: mon, events: sensitiveDiary)[0]
        XCTAssertTrue(day.note.contains("Vogue editorial"), "the note does hold it")
        XCTAssertTrue(day.gridLabel.contains("Confirmed"), "the grid label does too")

        let json = try XCTUnwrap(String(data: JSONEncoder().encode(day.publicProjection(calendar: cal)),
                                        encoding: .utf8))
        XCTAssertFalse(json.contains("Vogue"))
        XCTAssertEqual(Set(try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(day.publicProjection(calendar: cal)))
                as? [String: Any]).keys),
            ["date", "weekday", "status", "available"],
            "PublicDay grew a field; check it can't carry diary data")
    }

    // MARK: - What it does say

    func testConfirmedJobReadsAsPlainUnavailable() {
        let monday = projected()[0]
        XCTAssertEqual(monday.status, "Unavailable")
        XCTAssertFalse(monday.available)
    }

    func testOptionsAreDisclosedDeliberately() {
        // Agreed to keep the client wording as is, so option status is shared.
        XCTAssertEqual(projected()[1].status, "Unavailable (1st optioned)")
        XCTAssertEqual(projected()[2].status, "Available (2nd optioned)")
        XCTAssertTrue(projected()[2].available, "a 2nd option is still bookable")
    }

    func testPersonalTripReadsAsPlainUnavailableWithNoHintOfWhy() {
        let thursday = projected()[3]
        XCTAssertEqual(thursday.status, "Unavailable")
        XCTAssertFalse(thursday.available)
    }

    func testWeekdayIsSuppliedSoNoCallerDerivesItsOwn() {
        // Pairing a date with the wrong weekday is the bug this project was
        // built to fix. An agent must not get the chance to repeat it.
        XCTAssertEqual(projected().map(\.weekday),
                       ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"])
        XCTAssertEqual(projected().map(\.date),
                       ["2026-10-05", "2026-10-06", "2026-10-07", "2026-10-08", "2026-10-09"])
    }

    func testHorizonIsCapped() {
        XCTAssertEqual(PublicAvailability.maximumHorizonDays, 90)
    }
}
