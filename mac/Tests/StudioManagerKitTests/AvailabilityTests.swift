import XCTest
@testable import StudioManagerKit

/// Ported from the Python synthetic-event tests. They encode the rules, so
/// they are the specification the Swift port has to satisfy.
final class AvailabilityTests: XCTestCase {

    // Fixed zone and locale so a DST boundary or a Mac's region setting can't
    // quietly change an answer.
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        c.locale = Locale(identifier: "en_GB")
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h, minute: min))!
    }

    private func engine(includeWeekends: Bool = false) -> AvailabilityEngine {
        var rules = AvailabilityRules.default
        rules.includeWeekends = includeWeekends
        return AvailabilityEngine(rules: rules, calendar: cal)
    }

    private func event(_ title: String, _ tier: CalendarTier,
                       _ start: Date, _ end: Date, allDay: Bool = false) -> StudioEvent {
        StudioEvent(title: title, tier: tier, start: start, end: end, isAllDay: allDay)
    }

    // 2026-09-21 is a Monday.
    private var mon: Date { d(2026, 9, 21) }
    private var thu: Date { d(2026, 9, 24) }
    private var fri: Date { d(2026, 9, 25) }
    private var sat: Date { d(2026, 9, 26) }
    private var sun: Date { d(2026, 9, 27) }
    private var nextMon: Date { d(2026, 9, 28) }
    private var nextTue: Date { d(2026, 9, 29) }

    // MARK: - Day spans

    func testSingleAllDayEventCoversOneDay() {
        let e = event("Day off", .personal, d(2026, 9, 24), d(2026, 9, 24, 23, 59), allDay: true)
        let span = e.daySpan(in: cal)
        XCTAssertEqual(span.first, thu)
        XCTAssertEqual(span.last, thu)
    }

    func testICalStyleExclusiveEndDoesNotClaimTheFinalDay() {
        // iCal all-day DTEND is exclusive: ending on the 27th covers to the 26th.
        let e = event("Trip", .personal, d(2026, 9, 24), d(2026, 9, 27), allDay: true)
        XCTAssertEqual(e.daySpan(in: cal).last, sat)
    }

    func testEventKitStyleInclusiveEndCoversTheFinalDay() {
        // EventKit reports an all-day end as 23:59:59 on the last covered day.
        // The same midnight rule has to handle it without special-casing.
        let e = event("Trip", .personal, d(2026, 9, 24), d(2026, 9, 26, 23, 59), allDay: true)
        XCTAssertEqual(e.daySpan(in: cal).last, sat)
    }

    func testTimedEventEndingExactlyAtMidnightDoesNotClaimNextDay() {
        let e = event("Late shoot", .confirmed, d(2026, 9, 24, 10), d(2026, 9, 25))
        XCTAssertEqual(e.daySpan(in: cal).last, thu)
    }

    func testAllDayEventOnDSTChangeCoversExactlyOneDay() {
        // Clocks go back on 25 Oct 2026, making the day 25 hours long.
        let e = event("Clocks change", .personal, d(2026, 10, 25), d(2026, 10, 25, 23, 59), allDay: true)
        let span = e.daySpan(in: cal)
        XCTAssertEqual(span.first, d(2026, 10, 25))
        XCTAssertEqual(span.last, d(2026, 10, 25))
    }

    // MARK: - Personal blocking

    func testSingleDayAllDayEventDoesNotBlock() {
        // A bin-day reminder or a birthday. It pertains to the day, it doesn't
        // consume it, and it is not a reason to turn work down.
        let e = event("Black binday", .personal, thu, thu, allDay: true)
        XCTAssertFalse(e.blocksWorkingDay(thu, rules: .default, calendar: cal))
    }

    func testMultiDayAllDayEventBlocks() {
        // A holiday entered as all-day genuinely takes the days out.
        let e = event("Holiday", .personal, thu, d(2026, 9, 28), allDay: true)
        XCTAssertEqual(e.dayCount(in: cal), 4)
        XCTAssertTrue(e.blocksWorkingDay(thu, rules: .default, calendar: cal))
    }

    func testSixHoursOfTheWorkingDayBlocks() {
        let e = event("Thing", .personal, d(2026, 9, 24, 10), d(2026, 9, 24, 16))
        XCTAssertTrue(e.blocksWorkingDay(thu, rules: .default, calendar: cal))
    }

    func testTwoHoursDoesNotBlock() {
        let e = event("Dentist", .personal, d(2026, 9, 24, 10), d(2026, 9, 24, 12))
        XCTAssertFalse(e.blocksWorkingDay(thu, rules: .default, calendar: cal))
    }

    func testEveningEventOutsideWorkingHoursDoesNotBlock() {
        let e = event("Dinner", .personal, d(2026, 9, 24, 19), d(2026, 9, 24, 23))
        XCTAssertFalse(e.blocksWorkingDay(thu, rules: .default, calendar: cal))
    }

    func testExactlyFourHoursBlocksAtTheThreshold() {
        let e = event("Half day", .personal, d(2026, 9, 24, 9), d(2026, 9, 24, 13))
        XCTAssertTrue(e.blocksWorkingDay(thu, rules: .default, calendar: cal))
    }

    func testJustUnderFourHoursDoesNotBlock() {
        let e = event("Almost", .personal, d(2026, 9, 24, 9), d(2026, 9, 24, 12, 59))
        XCTAssertFalse(e.blocksWorkingDay(thu, rules: .default, calendar: cal))
    }

    // MARK: - Priority

    private func kind(_ events: [StudioEvent], on day: Date, weekends: Bool = false) -> DayAvailability.Kind {
        engine(includeWeekends: weekends).days(from: day, through: day, events: events)[0].kind
    }

    func testConfirmedBeatsSecondOption() {
        let day = engine().days(from: thu, through: thu, events: [
            event("Maybe job", .secondOption, d(2026, 9, 24, 9), d(2026, 9, 24, 17)),
            event("Vogue shoot", .confirmed, d(2026, 9, 24, 9), d(2026, 9, 24, 17)),
        ])[0]
        XCTAssertEqual(day.kind, .confirmed)
        XCTAssertEqual(day.gridLabel, "Unavailable (Confirmed)")
        XCTAssertEqual(day.clientLabel, "Unavailable", "a confirmed job must not leak as an option")
    }

    func testFirstOptionLabels() {
        let day = engine().days(from: thu, through: thu, events: [
            event("Big client", .firstOption, d(2026, 9, 24, 9), d(2026, 9, 24, 17))
        ])[0]
        XCTAssertEqual(day.gridLabel, "Unavailable (1st optioned)")
        XCTAssertEqual(day.clientLabel, "Unavailable (1st optioned)")
    }

    func testSecondOptionLabels() {
        let day = engine().days(from: thu, through: thu, events: [
            event("Pencilled", .secondOption, d(2026, 9, 24, 9), d(2026, 9, 24, 17))
        ])[0]
        XCTAssertEqual(day.gridLabel, "Available (2nd optioned)")
        XCTAssertEqual(day.clientLabel, "Available (2nd optioned)")
        XCTAssertTrue(day.kind.isAvailable)
    }

    func testPersonalBlockNamesEventInGridButNotToClient() {
        let day = engine().days(from: thu, through: thu, events: [
            event("Holiday", .personal, thu, d(2026, 9, 28), allDay: true)
        ])[0]
        XCTAssertEqual(day.gridLabel, "Unavailable (Personal: Holiday)")
        XCTAssertEqual(day.clientLabel, "Unavailable")
        XCTAssertFalse(day.kind.isAvailable)
    }

    func testPersonalBlockOutranksSecondOption() {
        // The day is genuinely gone, even though a pencilled job alone would
        // read as available.
        let k = kind([
            event("Pencilled", .secondOption, d(2026, 9, 24, 9), d(2026, 9, 24, 17)),
            event("Holiday", .personal, thu, d(2026, 9, 28), allDay: true),
        ], on: thu)
        XCTAssertEqual(k, .personalBlock(["Holiday"]))
    }

    func testFirstOptionOutranksPersonalBlock() {
        let k = kind([
            event("Holiday", .personal, thu, d(2026, 9, 28), allDay: true),
            event("Big client", .firstOption, d(2026, 9, 24, 9), d(2026, 9, 24, 17)),
        ], on: thu)
        XCTAssertEqual(k, .firstOption)
    }

    func testShortPersonalEventLeavesDayAvailableWithNote() {
        let day = engine().days(from: thu, through: thu, events: [
            event("Dentist", .personal, d(2026, 9, 24, 10), d(2026, 9, 24, 12))
        ])[0]
        XCTAssertEqual(day.gridLabel, "Available (Note: Dentist)")
        XCTAssertEqual(day.clientLabel, "Available")
        XCTAssertEqual(day.note, "Personal: Dentist")
    }

    func testEmptyDayIsAvailable() {
        let day = engine().days(from: thu, through: thu, events: [])[0]
        XCTAssertEqual(day.kind, .available)
        XCTAssertEqual(day.gridLabel, "Available")
        XCTAssertTrue(day.note.isEmpty)
    }

    // MARK: - Weekends

    func testWeekendsExcludedByDefault() {
        let days = engine().days(from: fri, through: nextMon, events: [])
        XCTAssertEqual(days.map(\.date), [fri, nextMon])
    }

    func testWeekendsIncludedWhenAsked() {
        let days = engine(includeWeekends: true).days(from: fri, through: nextMon, events: [])
        XCTAssertEqual(days.map(\.date), [fri, sat, sun, nextMon])
    }

    // MARK: - Multi-day spanning

    func testMultiDayJobOccupiesEveryDayNotJustTheFirst() {
        let job = event("3 day shoot", .confirmed, d(2026, 9, 21, 9), d(2026, 9, 23, 18))
        let days = engine().days(from: mon, through: thu, events: [job])
        XCTAssertEqual(days.map(\.kind), [.confirmed, .confirmed, .confirmed, .available])
    }

    func testWeddingWeekendBlocksTheWorkingDaysButNotTheFridayItStartsOn() {
        // The documented headline case: Fri 17:00 to Tue 18:00.
        let wedding = event("Wedding", .personal, d(2026, 9, 25, 17), d(2026, 9, 29, 18))
        let days = engine(includeWeekends: true).days(from: fri, through: nextTue, events: [wedding])

        XCTAssertEqual(days.map(\.date), [fri, sat, sun, nextMon, nextTue])
        XCTAssertEqual(days[0].kind, .availableWithNote(["Wedding"]),
                       "Friday only loses its evening, so it stays available")
        for day in days.dropFirst() {
            XCTAssertEqual(day.kind, .personalBlock(["Wedding"]), "\(day.date) should be blocked")
        }
    }

    func testEventStartingBeforeTheRangeStillCoversDaysInsideIt() {
        let job = event("Long job", .confirmed, d(2026, 9, 18, 9), d(2026, 9, 22, 18))
        let days = engine().days(from: mon, through: d(2026, 9, 23), events: [job])
        XCTAssertEqual(days.map(\.kind), [.confirmed, .confirmed, .available])
    }

    // MARK: - Notes

    func testNoteListsEveryEventInTimeOrder() {
        let day = engine().days(from: thu, through: thu, events: [
            event("Late option", .secondOption, d(2026, 9, 24, 14), d(2026, 9, 24, 17)),
            event("Dentist", .personal, d(2026, 9, 24, 9), d(2026, 9, 24, 10)),
        ])[0]
        XCTAssertEqual(day.note, "Personal: Dentist; 2nd option: Late option")
    }

    // MARK: - Email block

    func testEmailBlockHidesJobNamesButKeepsThemInNotes() throws {
        let days = engine().days(from: thu, through: fri, events: [
            event("Vogue shoot", .confirmed, d(2026, 9, 24, 9), d(2026, 9, 24, 17))
        ])
        let block = try XCTUnwrap(EmailBlock.build(days: days, calendar: cal))
        let clientPart = try XCTUnwrap(block.components(separatedBy: "\n\n").first)

        XCTAssertEqual(clientPart,
                       "\u{1F534} Thu 24 Sep: Unavailable\n\u{1F7E2} Fri 25 Sep: Available")
        XCTAssertFalse(clientPart.contains("Vogue shoot"), "job name must not reach the client")
        XCTAssertTrue(block.contains("Notes (your reference only):"))
        XCTAssertTrue(block.contains("Thu 24 Sep: Confirmed: Vogue shoot"))
    }

    func testClientOnlyDropsTheNotesSection() throws {
        let days = engine().days(from: thu, through: thu, events: [
            event("Holiday", .personal, thu, d(2026, 9, 28), allDay: true)
        ])
        let client = try XCTUnwrap(EmailBlock.clientOnly(days: days, calendar: cal))
        XCTAssertEqual(client, "\u{1F534} Thu 24 Sep: Unavailable")
        XCTAssertFalse(client.contains("Holiday"))
    }

    func testEmailBlockWithNoNotesHasNoNotesSection() throws {
        let days = engine().days(from: thu, through: thu, events: [])
        let block = try XCTUnwrap(EmailBlock.build(days: days, calendar: cal))
        XCTAssertEqual(block, "\u{1F7E2} Thu 24 Sep: Available")
    }

    func testEmailBlockIsNilForNoDays() {
        XCTAssertNil(EmailBlock.build(days: [], calendar: cal))
    }

    func testDayNumberHasNoLeadingZero() throws {
        let days = engine().days(from: d(2026, 10, 1), through: d(2026, 10, 1), events: [])
        let block = try XCTUnwrap(EmailBlock.build(days: days, calendar: cal))
        XCTAssertEqual(block, "\u{1F7E2} Thu 1 Oct: Available")
    }

    // MARK: - Lookahead

    func testLookaheadCoversNinetyDaysOfWorkingDays() {
        let days = engine().days(from: mon, events: [])
        XCTAssertEqual(days.count, 65,
                       "90 days from a Monday is 12 whole weeks (60 weekdays) plus Mon-Sat (5)")
        XCTAssertEqual(days.first?.date, mon)
        XCTAssertTrue(days.allSatisfy { !engine().isWeekend($0.date) })
    }
}
