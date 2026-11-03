import XCTest
@testable import StudioManagerKit

/// A blank line between weeks in the copied block.
final class EmailBlockWeekBreakTests: XCTestCase {
    /// Deliberately Sunday-first, to prove the grouping doesn't follow the
    /// Mac's region: a Sunday must stay with the week it ends, not start one.
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        c.locale = Locale(identifier: "en_US")
        c.firstWeekday = 1
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    private func days(from: Date, to: Date, events: [StudioEvent] = [],
                      weekends: Bool = false) -> [DayAvailability] {
        var rules = AvailabilityRules.default
        rules.includeWeekends = weekends
        return AvailabilityEngine(rules: rules, calendar: cal).days(from: from, through: to, events: events)
    }

    /// Mon 2 Nov to Fri 27 Nov 2026: four working weeks.
    func testFourWeeksAreSeparatedByBlankLines() throws {
        let block = try XCTUnwrap(
            EmailBlock.clientOnly(days: days(from: d(2026, 11, 2), to: d(2026, 11, 27)),
                                  calendar: cal))

        let groups = block.components(separatedBy: "\n\n")
        XCTAssertEqual(groups.count, 4, "one group per week")
        for group in groups {
            XCTAssertEqual(group.components(separatedBy: "\n").count, 5, "Mon to Fri")
        }
        XCTAssertTrue(groups[0].hasPrefix("Mon 2 Nov:"))
        XCTAssertTrue(groups[1].hasPrefix("Mon 9 Nov:"))
        XCTAssertTrue(groups[2].hasPrefix("Mon 16 Nov:"))
        XCTAssertTrue(groups[3].hasPrefix("Mon 23 Nov:"))
    }

    func testASingleWeekHasNoBlankLine() throws {
        let block = try XCTUnwrap(
            EmailBlock.clientOnly(days: days(from: d(2026, 11, 2), to: d(2026, 11, 6)),
                                  calendar: cal))
        XCTAssertFalse(block.contains("\n\n"))
        XCTAssertEqual(block.components(separatedBy: "\n").count, 5)
    }

    /// Starting mid-week still breaks at the following Monday.
    func testAPartialFirstWeekIsItsOwnGroup() throws {
        let block = try XCTUnwrap(
            EmailBlock.clientOnly(days: days(from: d(2026, 11, 4), to: d(2026, 11, 10)),
                                  calendar: cal))
        let groups = block.components(separatedBy: "\n\n")
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].components(separatedBy: "\n").count, 3, "Wed, Thu, Fri")
        XCTAssertTrue(groups[1].hasPrefix("Mon 9 Nov:"))
    }

    func testSundayStaysWithTheWeekItEnds() throws {
        // With weekends on, Sun 8 Nov belongs to the week starting Mon 2 Nov.
        let block = try XCTUnwrap(
            EmailBlock.clientOnly(days: days(from: d(2026, 11, 2), to: d(2026, 11, 9), weekends: true),
                                  calendar: cal))
        let groups = block.components(separatedBy: "\n\n")
        XCTAssertEqual(groups.count, 2)
        XCTAssertTrue(groups[0].hasSuffix("Sun 8 Nov: Available"),
                      "Sunday should close the first week, not open the second")
        XCTAssertEqual(groups[1], "Mon 9 Nov: Available")
    }

    /// The notes section is grouped the same way, so the two halves line up.
    func testNotesAreGroupedByWeekToo() throws {
        let events = [
            StudioEvent(title: "Vogue editorial", tier: .confirmed,
                        start: d(2026, 11, 3, 9), end: d(2026, 11, 3, 18)),
            StudioEvent(title: "Agency hold", tier: .firstOption,
                        start: d(2026, 11, 10, 9), end: d(2026, 11, 10, 18)),
        ]
        let block = try XCTUnwrap(
            EmailBlock.build(days: days(from: d(2026, 11, 2), to: d(2026, 11, 13), events: events),
                             calendar: cal))
        let notes = try XCTUnwrap(block.components(separatedBy: EmailBlock.notesHeading + "\n").last)
        XCTAssertEqual(notes, "Tue 3 Nov: Confirmed: Vogue editorial\n\nTue 10 Nov: 1st option: Agency hold")
    }

    /// The notes are split off by the heading, not by a blank line, so the new
    /// breaks can't bleed into the client half.
    func testClientOnlyStillStripsNotesWithWeekBreaksPresent() throws {
        let events = [StudioEvent(title: "Vogue editorial", tier: .confirmed,
                                  start: d(2026, 11, 3, 9), end: d(2026, 11, 3, 18))]
        let rows = days(from: d(2026, 11, 2), to: d(2026, 11, 13), events: events)
        let client = try XCTUnwrap(EmailBlock.clientOnly(days: rows, calendar: cal))

        XCTAssertFalse(client.contains(EmailBlock.notesHeading))
        XCTAssertFalse(client.contains("Vogue"), "a job name must not reach the client")
        XCTAssertEqual(client.components(separatedBy: "\n\n").count, 2, "two weeks")
    }
}
