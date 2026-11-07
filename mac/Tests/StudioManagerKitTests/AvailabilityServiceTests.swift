import XCTest
@testable import StudioManagerKit

/// What the MCP server can answer. This logic used to live in the server's own
/// executable, where only the stdio harness could reach it.
final class AvailabilityServiceTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    /// Wednesday 4 November 2026, mid-morning.
    private var now: Date { d(2026, 11, 4, 10) }

    private var diary: [StudioEvent] {
        [
            StudioEvent(title: "Fabrikam editorial", tier: .confirmed,
                        start: d(2026, 11, 4, 9), end: d(2026, 11, 4, 18)),
            StudioEvent(title: "Contoso hold", tier: .firstOption,
                        start: d(2026, 11, 5, 9), end: d(2026, 11, 5, 18)),
            StudioEvent(title: "Northwind catalogue", tier: .secondOption,
                        start: d(2026, 11, 6, 9), end: d(2026, 11, 6, 18)),
        ]
    }

    private func service(events: [StudioEvent]? = nil) -> AvailabilityService {
        let source = FakeEventSource(events: events ?? diary)
        return AvailabilityService(calendar: cal, now: { [now] in now }, holds: { .standard }, makeSource: { source })
    }

    // MARK: - Range handling

    func testDefaultsToStartingToday() throws {
        let days = try service().days(fromISO: nil, days: 3, includeWeekends: false)
        XCTAssertEqual(days.map(\.date), ["2026-11-04", "2026-11-05", "2026-11-06"])
    }

    func testAPastStartIsClampedToToday() throws {
        // A stale "Available" reads as a current one.
        let days = try service().days(fromISO: "2020-01-01", days: 1, includeWeekends: false)
        XCTAssertEqual(days.map(\.date), ["2026-11-04"])
    }

    func testOneRequestCoversAtMostTheHorizon() throws {
        let days = try service(events: []).days(fromISO: nil, days: 9999, includeWeekends: true)
        XCTAssertEqual(days.count, PublicAvailability.maximumHorizonDays)
    }

    /// Today is 4 Nov 2026, so day 90, counting today, is Mon 1 Feb 2027.
    func testTheLastDayOfTheHorizonCanBeAskedAbout() throws {
        let days = try service(events: []).days(fromISO: "2027-02-01", days: 1, includeWeekends: true)
        XCTAssertEqual(days.map(\.date), ["2027-02-01"])
    }

    func testAStartBeyondTheHorizonIsRefused() {
        XCTAssertThrowsError(try service().days(fromISO: "2027-02-02", days: 1, includeWeekends: true)) {
            XCTAssertEqual($0 as? AvailabilityService.Failure, .beyondHorizon(lastDay: "2027-02-01"))
        }
        XCTAssertThrowsError(try service().days(fromISO: "2030-01-07", days: 5, includeWeekends: false))
    }

    func testARequestRunningPastTheHorizonStopsAtIt() throws {
        let days = try service(events: []).days(fromISO: "2027-01-30", days: 90, includeWeekends: true)
        XCTAssertEqual(days.map(\.date), ["2027-01-30", "2027-01-31", "2027-02-01"])
    }

    func testFreeDaysCannotLookPastTheHorizonEither() throws {
        XCTAssertThrowsError(try service().freeDays(count: 1, fromISO: "2030-01-07", includeWeekends: false))
        let days = try service(events: []).freeDays(count: 30, fromISO: "2027-01-29", includeWeekends: false)
        XCTAssertEqual(days.map(\.date), ["2027-01-29", "2027-02-01"])
    }

    func testAStartBeyondTheHorizonIsRefusedBeforeTheCalendarsAreTouched() {
        var sourceWasMade = false
        let service = AvailabilityService(calendar: cal, now: { [now] in now }, holds: { .standard }, makeSource: {
            sourceWasMade = true
            return FakeEventSource(events: [])
        })
        XCTAssertThrowsError(try service.days(fromISO: "2030-01-07", days: 1, includeWeekends: false))
        XCTAssertFalse(sourceWasMade)
    }

    func testAskingForNoDaysStillCoversOne() throws {
        let days = try service().days(fromISO: nil, days: 0, includeWeekends: false)
        XCTAssertEqual(days.count, 1)
    }

    func testAMalformedDateIsRefusedBeforeTheCalendarsAreTouched() {
        var sourceWasMade = false
        let service = AvailabilityService(calendar: cal, now: { [now] in now }, holds: { .standard }, makeSource: {
            sourceWasMade = true
            return FakeEventSource(events: [])
        })
        XCTAssertThrowsError(try service.days(fromISO: "not-a-date", days: 1, includeWeekends: false)) {
            XCTAssertEqual($0 as? AvailabilityService.Failure, .badDate("not-a-date"))
        }
        XCTAssertFalse(sourceWasMade)
    }

    // MARK: - What comes back

    func testStatusesCarryNoDiaryContent() throws {
        let days = try service().days(fromISO: nil, days: 3, includeWeekends: false)
        XCTAssertEqual(days.map(\.status),
                       ["Unavailable", "Unavailable (1st optioned)", "Available (2nd optioned)"])
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(days), encoding: .utf8))
        for secret in ["Fabrikam", "Contoso", "Northwind"] {
            XCTAssertFalse(json.contains(secret), "\(secret) escaped: \(json)")
        }
    }

    func testFreeDaysSkipsWhatCannotBeBooked() throws {
        let days = try service().freeDays(count: 2, fromISO: nil, includeWeekends: false)
        // Wed is booked and Thu is held. Fri is 2nd optioned, still bookable.
        XCTAssertEqual(days.map(\.date), ["2026-11-06", "2026-11-09"])
        XCTAssertEqual(days.first?.status, "Available (2nd optioned)")
    }

    func testFreeDaysHonoursItsCeiling() throws {
        let days = try service(events: []).freeDays(count: 999, fromISO: nil, includeWeekends: false)
        XCTAssertEqual(days.count, AvailabilityService.maximumFreeDays)
    }

    func testARefusalFromTheSourceReachesTheCaller() {
        let service = AvailabilityService(calendar: cal, now: { [now] in now }, holds: { .standard }, makeSource: {
            throw AvailabilityService.Failure.noCalendarAccess
        })
        XCTAssertThrowsError(try service.freeDays(count: 1, fromISO: nil, includeWeekends: false)) {
            XCTAssertEqual($0 as? AvailabilityService.Failure, .noCalendarAccess)
        }
    }

    // MARK: - Refusing an incomplete mapping

    private func ref(_ id: String, _ title: String) -> CalendarRef {
        CalendarRef(id: id, title: title, sourceTitle: "iCloud", isSubscribed: true)
    }

    private var fullMapping: TierMapping {
        var m = TierMapping()
        m.assign(ref("c", "Bookings"), to: .confirmed)
        m.assign(ref("1", "First"), to: .firstOption)
        m.assign(ref("2", "Second"), to: .secondOption)
        m.assign(ref("p", "Private Diary"), to: .personal)
        return m
    }

    private var allCalendars: [CalendarRef] {
        [ref("c", "Bookings"), ref("1", "First"), ref("2", "Second"), ref("p", "Private Diary")]
    }

    func testACompleteMappingIsAccepted() throws {
        let (mapping, resolved) = fullMapping.resolve(against: allCalendars)
        XCTAssertNoThrow(try AvailabilityService.requireComplete(mapping, resolved, holds: .standard))
    }

    func testAnUnmappedTierIsRefused() {
        var m = fullMapping
        m.unassign(identifier: "2")
        let (mapping, resolved) = m.resolve(against: allCalendars)
        XCTAssertThrowsError(try AvailabilityService.requireComplete(mapping, resolved, holds: .standard)) {
            XCTAssertEqual($0 as? AvailabilityService.Failure, .notConfigured(["2nd option"]))
        }
    }

    func testAMissingCalendarIsRefusedWithoutNamingIt() {
        let (mapping, resolved) = fullMapping.resolve(against: allCalendars.filter { $0.id != "p" })
        XCTAssertThrowsError(try AvailabilityService.requireComplete(mapping, resolved, holds: .standard)) { error in
            XCTAssertEqual(error as? AvailabilityService.Failure, .mappingBroken(missing: 1))
            XCTAssertFalse(error.localizedDescription.contains("Private Diary"),
                           "this message reaches the caller")
        }
    }

    func testAHealedCalendarDoesNotBlockAnAnswer() throws {
        // Same title, new identifier: it still reads the right calendar.
        let moved = allCalendars.map { $0.id == "p" ? ref("p2", "Private Diary") : $0 }
        let (mapping, resolved) = fullMapping.resolve(against: moved)
        XCTAssertEqual(resolved.healed.count, 1)
        XCTAssertNoThrow(try AvailabilityService.requireComplete(mapping, resolved, holds: .standard))
    }

    // MARK: - Date parsing

    func testDateParsingRefusesWhatIsNotADate() {
        XCTAssertEqual(PublicAvailability.date(fromISO: "2026-11-04", calendar: cal), d(2026, 11, 4))
        XCTAssertNil(PublicAvailability.date(fromISO: "not-a-date", calendar: cal))
    }

    func testAnImpossibleDateIsRefusedRatherThanRolledForward() {
        for impossible in ["2027-02-31", "2027-02-29", "2026-13-01", "2026-11-31", "2026-00-10"] {
            XCTAssertNil(PublicAvailability.date(fromISO: impossible, calendar: cal), impossible)
        }
        XCTAssertEqual(PublicAvailability.date(fromISO: "2028-02-29", calendar: cal), d(2028, 2, 29),
                       "a real leap day still works")
    }

    func testOnlyTheExactFormatIsAccepted() {
        for sloppy in ["2026-1-5", "2026-11-4", "04-11-2026", "2026-11-04T10:00", " 2026-11-04"] {
            XCTAssertNil(PublicAvailability.date(fromISO: sloppy, calendar: cal), sloppy)
        }
    }
}
