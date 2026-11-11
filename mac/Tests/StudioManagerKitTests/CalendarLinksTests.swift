import XCTest
@testable import StudioManagerKit

/// Opening Calendar.app at an event or a day. Only the scripts are tested
/// here; whether Calendar.app honours them can only be seen by clicking.
final class CalendarLinksTests: XCTestCase {
    private let london: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        london.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    private let link = EventLink(externalIdentifier: "ABC-123@example.com", calendarIdentifier: "CAL-1")

    private func event(_ link: EventLink?, start: Date, end: Date, allDay: Bool = false) -> StudioEvent {
        StudioEvent(title: "Contoso hold", tier: .firstOption, start: start, end: end, isAllDay: allDay, link: link)
    }

    private func position(_ text: String, in script: String) throws -> String.Index {
        try XCTUnwrap(script.range(of: text), "\(text) missing from\n\(script)").lowerBound
    }

    func testAOneOffEventIsShownAfterItsDay() throws {
        let script = CalendarLinks.showEventScript(event(link, start: d(2026, 11, 6, 9), end: d(2026, 11, 6, 18)),
                                                   on: d(2026, 11, 6), calendar: london)
        XCTAssertTrue(script.contains(#"show event id "ABC-123@example.com" of calendar id "CAL-1""#), script)
        XCTAssertLessThan(try position("view calendar at d", in: script), try position("show event", in: script),
                          "the day first, so moving to it can't undo the selection")
    }

    func testAMultiDayEventOpensOnTheRowClicked() {
        let trip = event(link, start: d(2026, 11, 6, 15), end: d(2026, 11, 8, 12))
        XCTAssertTrue(CalendarLinks.showEventScript(trip, on: d(2026, 11, 7), calendar: london)
            .contains("set day of d to 7"))
    }

    func testAMissingEventStillLeavesTheDay() throws {
        // Without the try, an event Calendar.app can't find fails the whole
        // script and the day view goes with it.
        let script = CalendarLinks.showEventScript(event(link, start: d(2026, 11, 6, 9), end: d(2026, 11, 6, 18)),
                                                   on: d(2026, 11, 6), calendar: london)
        let tryStart = try XCTUnwrap(script.range(of: "try\n"))
        let show = try XCTUnwrap(script.range(of: "show event"))
        let tryEnd = try XCTUnwrap(script.range(of: "end try"))
        XCTAssertTrue(tryStart.upperBound <= show.lowerBound && show.upperBound <= tryEnd.lowerBound, script)
    }

    func testAOneOffEventWithALinkOpensInCalendar() {
        let start = d(2026, 11, 6, 9), end = d(2026, 11, 6, 18)
        XCTAssertTrue(event(link, start: start, end: end).opensInCalendar(calendar: london))
        XCTAssertFalse(event(nil, start: start, end: end).opensInCalendar(calendar: london))
    }

    func testARepeatingEventIsALinkOnlyWithinTwoWeeksOfItsStart() {
        // Seen in Calendar.app: show takes a repeating event to its first
        // occurrence, sometimes years back. Within two weeks of the start,
        // that's near enough to the one clicked.
        func occurrence(_ day: Int, month: Int = 11) -> StudioEvent {
            event(EventLink(externalIdentifier: "weekly", calendarIdentifier: "c",
                            isRepeating: true, seriesStart: d(2026, 11, 17, 18)),
                  start: d(2026, month, day, 18), end: d(2026, month, day, 19))
        }
        XCTAssertTrue(occurrence(17).opensInCalendar(calendar: london), "the first occurrence")
        XCTAssertTrue(occurrence(1, month: 12).opensInCalendar(calendar: london), "day 14")
        XCTAssertFalse(occurrence(2, month: 12).opensInCalendar(calendar: london), "day 15")
        XCTAssertFalse(occurrence(10).opensInCalendar(calendar: london), "before the start isn't a real occurrence")
    }

    func testARepeatingEventWithNoKnownStartIsNotALink() {
        let unknown = EventLink(externalIdentifier: "x", calendarIdentifier: "c", isRepeating: true)
        XCTAssertFalse(event(unknown, start: d(2026, 11, 6, 9), end: d(2026, 11, 6, 10)).opensInCalendar(calendar: london))
    }

    func testAnEventThatCantBeShownIsTheDayAlone() {
        var repeating = link
        repeating.isRepeating = true
        repeating.seriesStart = d(2025, 1, 6, 9)
        for l in [nil, repeating] {
            let script = CalendarLinks.showEventScript(event(l, start: d(2026, 11, 6, 9), end: d(2026, 11, 6, 18)),
                                                       on: d(2026, 11, 6), calendar: london)
            XCTAssertEqual(script, CalendarLinks.showDayScript(d(2026, 11, 6), calendar: london))
        }
    }

    func testAnIDCannotBreakOutOfItsString() throws {
        // Feed UIDs are written by whoever publishes the feed.
        // Harmless if it does run: injected, it reads back as "x3".
        let hostile = #"x" & (count "abc") & "\"#
        let source = "return " + CalendarLinks.quoted(hostile)
        var error: NSDictionary?
        // Evaluating a string literal sends nothing to any app.
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        XCTAssertNil(error)
        XCTAssertEqual(result?.stringValue, hostile, "read back as text, not run")
    }

    func testOnlyAnEventWithBothIDsGetsALink() {
        func link(_ id: String?, _ cal: String) -> EventLink? {
            EventKitEventSource.link(externalIdentifier: id, calendarIdentifier: cal,
                                     hasRecurrenceRules: false, isDetached: false, seriesStart: nil)
        }
        XCTAssertEqual(link("x", "c"), EventLink(externalIdentifier: "x", calendarIdentifier: "c"))
        XCTAssertNil(link(nil, "c"))
        XCTAssertNil(link("", "c"))
        XCTAssertNil(link("x", ""))
    }

    func testAMovedOccurrenceIsRepeatingAndNeverALink() {
        let start = d(2026, 11, 17, 18)
        func link(rules: Bool, detached: Bool) -> EventLink? {
            EventKitEventSource.link(externalIdentifier: "x", calendarIdentifier: "c",
                                     hasRecurrenceRules: rules, isDetached: detached, seriesStart: start)
        }
        XCTAssertEqual(link(rules: false, detached: false)?.isRepeating, false)
        XCTAssertNil(link(rules: false, detached: false)?.seriesStart, "a one-off has no series")
        XCTAssertEqual(link(rules: true, detached: false)?.seriesStart, start)
        let moved = link(rules: false, detached: true)
        XCTAssertEqual(moved?.isRepeating, true)
        XCTAssertNil(moved?.seriesStart, "show can't select a moved occurrence")
        XCTAssertFalse(event(moved, start: start, end: d(2026, 11, 17, 19)).opensInCalendar(calendar: london))
    }

    // MARK: - The day

    func testTheDayScriptBuildsTheDateFromNumbers() {
        let script = CalendarLinks.showDayScript(d(2026, 11, 30, 15), calendar: london)
        XCTAssertTrue(script.contains("set year of d to 2026"), script)
        XCTAssertTrue(script.contains("set month of d to 11"), script)
        XCTAssertTrue(script.contains("set day of d to 30"), script)
        XCTAssertTrue(script.contains("view calendar at d"), script)
    }

    func testTheDayGoesToOneBeforeTheMonthChanges() throws {
        // On 31 October, setting the month to November without this lands in
        // December. Checked against osascript.
        let script = CalendarLinks.showDayScript(d(2026, 11, 30), calendar: london)
        let toOne = try XCTUnwrap(script.range(of: "set day of d to 1\n"))
        let month = try XCTUnwrap(script.range(of: "set month of d to"))
        XCTAssertLessThan(toOne.lowerBound, month.lowerBound)
    }

    // MARK: - Privacy

    func testTheLinkNeverLeavesTheApp() throws {
        let event = StudioEvent(title: "Contoso hold", tier: .firstOption,
                                start: d(2026, 11, 5, 9), end: d(2026, 11, 5, 18),
                                link: EventLink(externalIdentifier: "uid-should-stay-home",
                                                calendarIdentifier: "cal-should-stay-home"))
        let days = try AvailabilityReader(source: FakeEventSource(events: [event]), calendar: london,
                                          holds: .standard)
            .days(from: d(2026, 11, 5), through: d(2026, 11, 5), includeWeekends: false)
        XCTAssertEqual(days[0].events.first?.link?.externalIdentifier, "uid-should-stay-home",
                       "the panel needs it")
        let email = try XCTUnwrap(EmailBlock.build(days: days, calendar: london))
        XCTAssertFalse(email.contains("uid-should-stay-home"))
        let projected = String(describing: days[0].publicProjection(calendar: london))
        for id in ["uid-should-stay-home", "cal-should-stay-home"] {
            XCTAssertFalse(email.contains(id))
            XCTAssertFalse(projected.contains(id))
        }
    }

    func testNotePartsAreTheNoteOneEventAtATime() {
        let events = [("Fabrikam editorial", CalendarTier.confirmed), ("Dentist", .personal)].map {
            StudioEvent(title: $0.0, tier: $0.1, start: d(2026, 11, 5, 9), end: d(2026, 11, 5, 10))
        }
        let day = DayAvailability(date: d(2026, 11, 5), kind: .confirmed, events: events)
        XCTAssertEqual(day.noteParts, ["Confirmed: Fabrikam editorial", "Personal: Dentist"])
        XCTAssertEqual(day.noteParts.joined(separator: "; "), day.note)
    }
}
