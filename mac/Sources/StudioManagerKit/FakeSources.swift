import Foundation

/// Stand-in for EventKit so the mapping logic can be exercised without
/// touching a real calendar. Lives in the library rather than the test target
/// because `layoutcheck` and the server's synthetic diary use these too.
public struct FakeCalendarSource: CalendarSource {
    public var refs: [CalendarRef]
    public var error: Error?

    public init(refs: [CalendarRef], error: Error? = nil) {
        self.refs = refs
        self.error = error
    }

    public func calendars() throws -> [CalendarRef] {
        if let error { throw error }
        return refs
    }

    /// A plausible spread: four studio calendars plus the noise any real Mac
    /// has, so the mapping UI gets exercised against more than a tidy list.
    public static var sample: FakeCalendarSource {
        FakeCalendarSource(refs: [
            CalendarRef(id: "cal-confirmed", title: "Confirmed Bookings", sourceTitle: "iCloud", isSubscribed: true),
            CalendarRef(id: "cal-first",     title: "1st Options",        sourceTitle: "iCloud", isSubscribed: true),
            CalendarRef(id: "cal-second",    title: "2nd Options",        sourceTitle: "iCloud", isSubscribed: true),
            CalendarRef(id: "cal-personal",  title: "Personal",           sourceTitle: "iCloud", isSubscribed: false),
            CalendarRef(id: "cal-family",    title: "Family",             sourceTitle: "iCloud", isSubscribed: false),
            CalendarRef(id: "cal-holidays",  title: "UK Holidays",        sourceTitle: "Other",  isSubscribed: true),
        ])
    }
}

/// Synthetic events, for exercising the rules without a calendar.
public struct FakeEventSource: EventSource {
    public var events: [StudioEvent]
    public init(events: [StudioEvent]) { self.events = events }
    public func events(from: Date, to: Date) throws -> [StudioEvent] {
        events.filter { $0.end >= from && $0.start <= to }
    }
}
