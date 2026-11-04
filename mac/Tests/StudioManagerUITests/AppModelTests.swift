import EventKit
import XCTest
import StudioManagerKit
@testable import StudioManagerUI

/// AppModel against fake calendars. Nothing here reads a real calendar or the
/// real mapping.
@MainActor
final class AppModelTests: XCTestCase {

    /// A calendar list that can change while the model is running.
    private final class ChangingCalendars: CalendarSource {
        var refs: [CalendarRef]
        var error: Error?
        init(_ refs: [CalendarRef]) { self.refs = refs }
        func calendars() throws -> [CalendarRef] {
            if let error { throw error }
            return refs
        }
    }

    private let bookings = CalendarRef(id: "c", title: "Bookings", sourceTitle: "iCloud", isSubscribed: true)
    private let first = CalendarRef(id: "1", title: "First", sourceTitle: "iCloud", isSubscribed: true)
    private let second = CalendarRef(id: "2", title: "Second", sourceTitle: "iCloud", isSubscribed: true)
    private let diary = CalendarRef(id: "p", title: "Diary", sourceTitle: "iCloud", isSubscribed: false)

    private var suiteName = ""

    override func setUp() async throws {
        suiteName = "test-\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    private func model(calendars: ChangingCalendars) throws -> AppModel {
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        var mapping = TierMapping()
        mapping.assign(bookings, to: .confirmed)
        mapping.assign(first, to: .firstOption)
        mapping.assign(second, to: .secondOption)
        mapping.assign(diary, to: .personal)
        store.save(mapping)
        return AppModel(store: EKEventStore(),
                        mappingStore: store,
                        calendarSource: calendars,
                        makeEventSource: { _ in FakeEventSource(events: []) },
                        access: .granted)
    }

    private var all: [CalendarRef] { [bookings, first, second, diary] }

    /// The change notification arrives on the main queue and then hops to the
    /// main actor, so give it a moment rather than assuming it has landed.
    private func waitUntil(_ condition: () -> Bool,
                           file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(condition(), "never happened", file: file, line: line)
    }

    // MARK: - A calendar disappearing while the app runs

    func testACalendarRemovedWhileRunningIsReportedWhenTheStoreChanges() async throws {
        let calendars = ChangingCalendars(all)
        let model = try model(calendars: calendars)
        model.refresh()
        XCTAssertEqual(model.problems?.missing.count, 0)

        calendars.refs = [bookings, first, second]
        NotificationCenter.default.post(name: .EKEventStoreChanged, object: model.store)

        try await waitUntil { model.problems?.missing.map(\.title) == ["Diary"] }
    }

    func testChangingTheRangeNoticesARemovedCalendarToo() throws {
        let calendars = ChangingCalendars(all)
        let model = try model(calendars: calendars)
        model.refresh()

        calendars.refs = [bookings, first, second]
        model.preset = .nextWeek

        XCTAssertEqual(model.problems?.missing.map(\.title), ["Diary"])
    }

    func testACalendarComingBackClearsTheProblem() throws {
        let calendars = ChangingCalendars([bookings, first, second])
        let model = try model(calendars: calendars)
        model.refresh()
        XCTAssertEqual(model.problems?.missing.count, 1)

        calendars.refs = all
        model.refresh()

        XCTAssertEqual(model.problems?.missing.count, 0)
    }

    func testANewCalendarBecomesOfferedWithoutARestart() throws {
        let calendars = ChangingCalendars(all)
        let model = try model(calendars: calendars)
        model.refresh()

        let added = CalendarRef(id: "n", title: "New", sourceTitle: "iCloud", isSubscribed: true)
        calendars.refs = all + [added]
        model.refresh()

        XCTAssertTrue(model.calendars.contains(added))
    }

    // MARK: - The calendar list being unreadable

    func testAnUnreadableCalendarListAnswersNothingRatherThanSomethingWrong() throws {
        let calendars = ChangingCalendars(all)
        let model = try model(calendars: calendars)
        model.refresh()
        XCTAssertFalse(model.days.isEmpty)

        calendars.error = CalendarAccessError.denied
        model.refresh()

        XCTAssertTrue(model.days.isEmpty, "no calendars must not read as a free diary")
        XCTAssertEqual(model.errorText, CalendarAccessError.denied.localizedDescription)
    }
}
