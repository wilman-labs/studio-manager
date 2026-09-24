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

    func testNextFourWeeksRunsToTheEndOfTheFourthWeek() {
        let r = DateRangePreset.nextFourWeeks.range(from: wed, calendar: cal)
        XCTAssertEqual(r.start, wed)
        // Week of 21 Sep is the first, so the fourth ends Sunday 18 Oct.
        XCTAssertEqual(r.end, d(2026, 10, 18))
        XCTAssertEqual(cal.component(.weekday, from: r.end), 1, "should end on a Sunday")
    }

    func testFourWeeksIsLongerThanTwoWeeks() {
        let two = DateRangePreset.nextTwoWeeks.range(from: wed, calendar: cal)
        let four = DateRangePreset.nextFourWeeks.range(from: wed, calendar: cal)
        XCTAssertEqual(two.start, four.start)
        XCTAssertEqual(cal.dateComponents([.day], from: two.end, to: four.end).day, 14)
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
