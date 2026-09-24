import Foundation

/// An event, reduced to what availability depends on.
///
/// Deliberately not an `EKEvent`, for the same reason the Python rules were
/// tested against events built in code: the rules can then be exercised
/// exhaustively without reading anyone's real calendar.
public struct StudioEvent: Hashable, Sendable {
    public var title: String
    public var tier: CalendarTier
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// The event's own Busy/Free setting. Recorded but not yet acted on.
    public var busyState: EventBusyState
    /// Which calendar it came from. Several calendars feed one tier, so the
    /// tier alone doesn't say where an event originated.
    public var calendarTitle: String
    /// Part of a repeating series. A recurring all-day entry is nearly always
    /// a marker (bin day, a birthday) rather than something that occupies the
    /// day. Recorded for the audit; not yet consulted by the rules.
    public var isRecurring: Bool

    public init(title: String, tier: CalendarTier, start: Date, end: Date,
                isAllDay: Bool = false, busyState: EventBusyState = .unspecified,
                calendarTitle: String = "", isRecurring: Bool = false) {
        self.title = title
        self.tier = tier
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.busyState = busyState
        self.calendarTitle = calendarTitle
        self.isRecurring = isRecurring
    }
}

/// Where events come from for a date range. EventKit in production, synthetic
/// events in tests.
public protocol EventSource {
    func events(from: Date, to: Date) throws -> [StudioEvent]
}

extension StudioEvent {
    /// First and last day this event covers, as start-of-day dates.
    ///
    /// The end is treated as exclusive only when it lands exactly on midnight.
    /// That one rule covers both conventions at once: iCal's exclusive DTEND
    /// (an all-day event ending on the 30th covers up to the 29th) and
    /// EventKit's habit of reporting an all-day end as 23:59:59 on the last
    /// covered day. Neither needs special-casing, and a timed event finishing
    /// at exactly 00:00 correctly doesn't claim the new day.
    public func daySpan(in calendar: Calendar) -> (first: Date, last: Date) {
        let first = calendar.startOfDay(for: start)
        var last = calendar.startOfDay(for: end)

        if end > start && end == last {
            // Ends exactly at midnight, so the final day isn't touched.
            last = calendar.startOfDay(for: end.addingTimeInterval(-1))
        }
        return (first, max(first, last))
    }

    /// Whether a personal event should make `day` unavailable rather than just
    /// leave a note: it's all-day, or it eats at least `blockHours` of the
    /// working day. A wedding running Fri 17:00 to Tue 18:00 leaves Friday
    /// available with a note and blocks the rest.
    /// Number of days this event covers, inclusive.
    public func dayCount(in calendar: Calendar) -> Int {
        let span = daySpan(in: calendar)
        return (calendar.dateComponents([.day], from: span.first, to: span.last).day ?? 0) + 1
    }

    public func blocksWorkingDay(_ day: Date, rules: AvailabilityRules, calendar: Calendar) -> Bool {
        // Marked Free in Calendar.app: a marker, not an occupation. A VAT
        // return is a deadline sitting on a day, not a day spent working on
        // it. Nothing is Free by default, so this only ever fires where it
        // was chosen deliberately.
        guard busyState.blocksByDefault else { return false }

        if isAllDay {
            // An all-day entry carries no time information at all, so reading
            // it as a full-day commitment treats the least informative entries
            // as the most restrictive. A bin-day reminder is not a reason to
            // turn work down. Length is what separates a marker from a trip.
            return dayCount(in: calendar) >= rules.allDayBlockMinimumDays
        }

        guard let workStart = calendar.date(bySettingHour: rules.workStartHour, minute: 0, second: 0, of: day),
              let workEnd = calendar.date(bySettingHour: rules.workEndHour, minute: 0, second: 0, of: day)
        else { return false }

        let overlap = min(end, workEnd).timeIntervalSince(max(start, workStart))
        return overlap >= rules.personalBlockHours * 3600
    }
}
