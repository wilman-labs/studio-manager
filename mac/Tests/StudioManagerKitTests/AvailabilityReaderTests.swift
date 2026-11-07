import XCTest
@testable import StudioManagerKit

/// The one path from events to days, shared by the panel and the MCP server.
final class AvailabilityReaderTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    /// Records the window it was asked for, so the padding can be checked.
    private final class RecordingSource: EventSource {
        var window: (from: Date, to: Date)?
        var events: [StudioEvent] = []
        func events(from: Date, to: Date) throws -> [StudioEvent] {
            window = (from, to)
            return events
        }
    }

    private struct Failing: EventSource {
        struct Boom: Error {}
        func events(from: Date, to: Date) throws -> [StudioEvent] { throw Boom() }
    }

    func testLooksADayBeforeAndTwoAfterTheRange() throws {
        let source = RecordingSource()
        _ = try AvailabilityReader(source: source, calendar: cal, holds: .standard)
            .days(from: d(2026, 11, 2), through: d(2026, 11, 6), includeWeekends: false)
        XCTAssertEqual(source.window?.from, d(2026, 11, 1))
        XCTAssertEqual(source.window?.to, d(2026, 11, 8))
    }

    func testAnEventStartingBeforeTheRangeStillCounts() throws {
        let source = RecordingSource()
        source.events = [StudioEvent(title: "Long job", tier: .confirmed,
                                     start: d(2026, 10, 30, 9), end: d(2026, 11, 3, 18))]
        let days = try AvailabilityReader(source: source, calendar: cal, holds: .standard)
            .days(from: d(2026, 11, 2), through: d(2026, 11, 4), includeWeekends: false)
        XCTAssertEqual(days.map(\.kind), [.confirmed, .confirmed, .available])
    }

    func testWeekendsFollowTheRequest() throws {
        let reader = AvailabilityReader(source: RecordingSource(), calendar: cal, holds: .standard)
        // Fri 6 Nov to Mon 9 Nov 2026.
        let without = try reader.days(from: d(2026, 11, 6), through: d(2026, 11, 9), includeWeekends: false)
        let with = try reader.days(from: d(2026, 11, 6), through: d(2026, 11, 9), includeWeekends: true)
        XCTAssertEqual(without.count, 2)
        XCTAssertEqual(with.count, 4)
    }

    func testASourceFailureIsNotSwallowed() {
        // Swallowing this would answer from no events, which reads as free.
        XCTAssertThrowsError(try AvailabilityReader(source: Failing(), calendar: cal, holds: .standard)
            .days(from: d(2026, 11, 2), through: d(2026, 11, 6), includeWeekends: false))
    }
}
