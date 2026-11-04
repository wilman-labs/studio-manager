import XCTest
@testable import StudioManagerKit

/// The shape of the copied block: week breaks and traffic lights.
final class EmailBlockTests: XCTestCase {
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

    /// Week grouping is about structure, so the traffic lights are stripped
    /// before comparing. Their own behaviour is covered further down.
    private func unmarked(_ text: String) -> String {
        markers.reduce(text) { $0.replacingOccurrences(of: $1 + " ", with: "") }
    }

    private var markers: [String] { ["\u{1F7E2}", "\u{1F7E1}", "\u{1F7E0}", "\u{1F534}"] }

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

        let groups = unmarked(block).components(separatedBy: "\n\n")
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
        let groups = unmarked(block).components(separatedBy: "\n\n")
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].components(separatedBy: "\n").count, 3, "Wed, Thu, Fri")
        XCTAssertTrue(groups[1].hasPrefix("Mon 9 Nov:"))
    }

    func testSundayStaysWithTheWeekItEnds() throws {
        // With weekends on, Sun 8 Nov belongs to the week starting Mon 2 Nov.
        let block = try XCTUnwrap(
            EmailBlock.clientOnly(days: days(from: d(2026, 11, 2), to: d(2026, 11, 9), weekends: true),
                                  calendar: cal))
        let groups = unmarked(block).components(separatedBy: "\n\n")
        XCTAssertEqual(groups.count, 2)
        XCTAssertTrue(groups[0].hasSuffix("Sun 8 Nov: Available"),
                      "Sunday should close the first week, not open the second")
        XCTAssertEqual(groups[1], "Mon 9 Nov: Available")
    }

    /// The notes section is grouped the same way, so the two halves line up.
    func testNotesAreGroupedByWeekToo() throws {
        let events = [
            StudioEvent(title: "Fabrikam editorial", tier: .confirmed,
                        start: d(2026, 11, 3, 9), end: d(2026, 11, 3, 18)),
            StudioEvent(title: "Agency hold", tier: .firstOption,
                        start: d(2026, 11, 10, 9), end: d(2026, 11, 10, 18)),
        ]
        let block = try XCTUnwrap(
            EmailBlock.build(days: days(from: d(2026, 11, 2), to: d(2026, 11, 13), events: events),
                             calendar: cal))
        let notes = try XCTUnwrap(block.components(separatedBy: EmailBlock.notesHeading + "\n").last)
        XCTAssertEqual(notes, "Tue 3 Nov: Confirmed: Fabrikam editorial\n\nTue 10 Nov: 1st option: Agency hold")
    }

    /// The notes are split off by the heading, not by a blank line, so the new
    /// breaks can't bleed into the client half.
    func testClientOnlyStillStripsNotesWithWeekBreaksPresent() throws {
        let events = [StudioEvent(title: "Fabrikam editorial", tier: .confirmed,
                                  start: d(2026, 11, 3, 9), end: d(2026, 11, 3, 18))]
        let rows = days(from: d(2026, 11, 2), to: d(2026, 11, 13), events: events)
        let client = try XCTUnwrap(EmailBlock.clientOnly(days: rows, calendar: cal))

        XCTAssertFalse(client.contains(EmailBlock.notesHeading))
        XCTAssertFalse(client.contains("Fabrikam"), "a job name must not reach the client")
        XCTAssertEqual(client.components(separatedBy: "\n\n").count, 2, "two weeks")
    }
}

/// The traffic lights on the client list.
extension EmailBlockTests {
    private func mixedWeek() -> [DayAvailability] {
        let events = [
            StudioEvent(title: "Fabrikam editorial", tier: .confirmed,
                        start: d(2026, 11, 2, 9), end: d(2026, 11, 2, 18)),
            StudioEvent(title: "Agency hold", tier: .firstOption,
                        start: d(2026, 11, 3, 9), end: d(2026, 11, 3, 18)),
            StudioEvent(title: "Catalogue pencil", tier: .secondOption,
                        start: d(2026, 11, 4, 9), end: d(2026, 11, 4, 18)),
            // Blocks Thursday, and must be indistinguishable from a booking.
            StudioEvent(title: "Trip", tier: .personal,
                        start: d(2026, 11, 5, 7), end: d(2026, 11, 5, 20)),
        ]
        return days(from: d(2026, 11, 2), to: d(2026, 11, 6), events: events)
    }

    func testEachStatusGetsItsLight() throws {
        let block = try XCTUnwrap(EmailBlock.clientOnly(days: mixedWeek(), calendar: cal))
        let lines = block.components(separatedBy: "\n")

        XCTAssertEqual(lines[0], "\u{1F534} Mon 2 Nov: Unavailable")
        XCTAssertEqual(lines[1], "\u{1F7E0} Tue 3 Nov: Unavailable (1st optioned)")
        XCTAssertEqual(lines[2], "\u{1F7E1} Wed 4 Nov: Available (2nd optioned)")
        XCTAssertEqual(lines[3], "\u{1F534} Thu 5 Nov: Unavailable")
        XCTAssertEqual(lines[4], "\u{1F7E2} Fri 6 Nov: Available")
    }

    /// Red covers a booking and a personal block alike. The colour must not
    /// say which, any more than the label does.
    func testAPersonalBlockLooksExactlyLikeABooking() throws {
        let block = try XCTUnwrap(EmailBlock.clientOnly(days: mixedWeek(), calendar: cal))
        let lines = block.components(separatedBy: "\n")
        let booking = try XCTUnwrap(lines.first { $0.contains("Mon 2 Nov") })
        let personal = try XCTUnwrap(lines.first { $0.contains("Thu 5 Nov") })

        XCTAssertEqual(booking.dropFirst(booking.count - "Unavailable".count),
                       personal.dropFirst(personal.count - "Unavailable".count))
        XCTAssertEqual(String(booking.prefix(1)), String(personal.prefix(1)),
                       "same light, or the colour gives away which it was")
    }

    func testEveryClientLineCarriesALight() throws {
        let block = try XCTUnwrap(EmailBlock.clientOnly(days: mixedWeek(), calendar: cal))
        for line in block.components(separatedBy: "\n") where !line.isEmpty {
            XCTAssertTrue(markers.contains { line.hasPrefix($0) }, "unmarked: \(line)")
        }
    }

    func testTheNotesSectionIsNotMarked() throws {
        let block = try XCTUnwrap(EmailBlock.build(days: mixedWeek(), calendar: cal))
        let notes = try XCTUnwrap(block.components(separatedBy: EmailBlock.notesHeading + "\n").last)
        for marker in markers {
            XCTAssertFalse(notes.contains(marker),
                           "the notes are for David, not a client scanning for free days")
        }
    }

    func testTheMarkersDoNotDisturbTheNotesSplit() throws {
        let client = try XCTUnwrap(EmailBlock.clientOnly(days: mixedWeek(), calendar: cal))
        XCTAssertFalse(client.contains(EmailBlock.notesHeading))
        XCTAssertFalse(client.contains("Fabrikam"), "a job name must not reach the client")
        XCTAssertFalse(client.contains("Trip"), "nor a personal plan")
    }
}
