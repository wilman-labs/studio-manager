import XCTest
@testable import StudioManagerKit

final class DateRangePresetTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        // Deliberately a Sunday-first locale, to prove week starts don't
        // follow the Mac's region setting.
        c.locale = Locale(identifier: "en_US")
        c.firstWeekday = 1
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day))!
    }

    // 2026-09-21 Mon ... 2026-09-27 Sun. Wednesday is the 23rd.
    private var wed: Date { d(2026, 9, 23) }

    func testWeekStartsOnMondayEvenInASundayFirstLocale() {
        XCTAssertEqual(DateRangePreset.startOfWeek(wed, calendar: cal), d(2026, 9, 21))
        XCTAssertEqual(DateRangePreset.startOfWeek(d(2026, 9, 27), calendar: cal), d(2026, 9, 21),
                       "Sunday belongs to the week that started the Monday before")
        XCTAssertEqual(DateRangePreset.startOfWeek(d(2026, 9, 21), calendar: cal), d(2026, 9, 21))
    }

    func testThisWeekStartsTodayNotLastMonday() {
        let r = DateRangePreset.thisWeek.range(from: wed, calendar: cal)
        XCTAssertEqual(r.start, wed, "days already gone aren't useful and invite misreading")
        XCTAssertEqual(r.end, d(2026, 9, 27))
    }

    func testNextWeekIsTheWholeFollowingMondayToSunday() {
        let r = DateRangePreset.nextWeek.range(from: wed, calendar: cal)
        XCTAssertEqual(r.start, d(2026, 9, 28))
        XCTAssertEqual(r.end, d(2026, 10, 4))
    }

    func testNextTwoWeeksRunsToTheEndOfTheFollowingWeek() {
        let r = DateRangePreset.nextTwoWeeks.range(from: wed, calendar: cal)
        XCTAssertEqual(r.start, wed)
        XCTAssertEqual(r.end, d(2026, 10, 4))
    }

    /// Week of Mon 21 Sep 2026. Asked on a Monday or Tuesday this week counts
    /// as one of the four, so it ends Sun 18 Oct. From Wednesday on it doesn't,
    /// and four whole weeks are added after it, ending Sun 25 Oct.
    func testNextFourWeeksCountsThisWeekOnMondayAndTuesday() {
        for day in [d(2026, 9, 21), d(2026, 9, 22)] {
            let r = DateRangePreset.nextFourWeeks.range(from: day, calendar: cal)
            XCTAssertEqual(r.start, day, "must run from today, not from Monday")
            XCTAssertEqual(r.end, d(2026, 10, 18),
                           "\(day) is early enough for this week to count")
        }
    }

    func testNextFourWeeksAddsAWholeExtraWeekFromWednesdayOn() {
        // Wed, Thu, Fri, and the weekend, when this week has too little left
        // in it to be one of the four.
        for day in [d(2026, 9, 23), d(2026, 9, 24), d(2026, 9, 25),
                    d(2026, 9, 26), d(2026, 9, 27)] {
            let r = DateRangePreset.nextFourWeeks.range(from: day, calendar: cal)
            XCTAssertEqual(r.start, day, "must run from today")
            XCTAssertEqual(r.end, d(2026, 10, 25),
                           "\(day) is too late for this week to count")
        }
    }

    func testNextFourWeeksAlwaysEndsOnASunday() {
        for offset in 0..<14 {
            let day = DateRangePreset.addDays(offset, to: d(2026, 9, 21), calendar: cal)
            let r = DateRangePreset.nextFourWeeks.range(from: day, calendar: cal)
            XCTAssertEqual(cal.component(.weekday, from: r.end), 1,
                           "range from \(day) ended on a \(cal.component(.weekday, from: r.end))")
        }
    }

    func testTuesdayToWednesdayIsWhereTheExtraWeekAppears() {
        let tue = DateRangePreset.nextFourWeeks.range(from: d(2026, 9, 22), calendar: cal)
        let wed = DateRangePreset.nextFourWeeks.range(from: d(2026, 9, 23), calendar: cal)
        XCTAssertEqual(cal.dateComponents([.day], from: tue.end, to: wed.end).day, 7,
                       "one day later should buy exactly one more week")
    }

    func testThisMonthStartsTodayAndEndsOnTheLastDay() {
        let r = DateRangePreset.thisMonth.range(from: wed, calendar: cal)
        XCTAssertEqual(r.start, wed)
        XCTAssertEqual(r.end, d(2026, 9, 30))
    }

    func testNextMonthCoversTheWholeMonth() {
        let r = DateRangePreset.nextMonth.range(from: wed, calendar: cal)
        XCTAssertEqual(r.start, d(2026, 10, 1))
        XCTAssertEqual(r.end, d(2026, 10, 31))
    }

    func testNextMonthAcrossAYearBoundary() {
        let r = DateRangePreset.nextMonth.range(from: d(2026, 12, 14), calendar: cal)
        XCTAssertEqual(r.start, d(2027, 1, 1))
        XCTAssertEqual(r.end, d(2027, 1, 31))
    }

    func testFebruaryInALeapYear() {
        let r = DateRangePreset.nextMonth.range(from: d(2028, 1, 10), calendar: cal)
        XCTAssertEqual(r.end, d(2028, 2, 29))
    }

    func testRangesNeverStartBeforeToday() {
        for preset in DateRangePreset.allCases {
            let r = preset.range(from: wed, calendar: cal)
            XCTAssertGreaterThanOrEqual(r.start, wed, "\(preset.title) started in the past")
            XCTAssertLessThanOrEqual(r.start, r.end, "\(preset.title) produced an inverted range")
        }
    }
}
