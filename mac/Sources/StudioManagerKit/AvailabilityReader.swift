import Foundation

/// The one path from a source of events to a day-by-day answer.
///
/// The panel and the MCP server both read through here, so they cannot disagree
/// about how far around a range to look or how the rules are applied. Each
/// decides for itself what to do about a mapping problem: the panel warns and
/// still answers, the server refuses (see `AvailabilityService.requireComplete`).
public struct AvailabilityReader {
    private let source: any EventSource
    private let calendar: Calendar
    private let holds: HoldWording

    /// No default for `holds`: a caller that forgot it would label days in
    /// words other than the ones chosen in settings.
    public init(source: any EventSource, calendar: Calendar = .current, holds: HoldWording) {
        self.source = source
        self.calendar = calendar
        self.holds = holds
    }

    public func days(from start: Date, through end: Date,
                     includeWeekends: Bool) throws -> [DayAvailability] {
        // A day before and two after, so an event that starts the evening
        // before or runs past the end is still counted against the days shown.
        let events = try source.events(
            from: calendar.date(byAdding: .day, value: -1, to: start) ?? start,
            to: calendar.date(byAdding: .day, value: 2, to: end) ?? end
        )
        return AvailabilityEngine(rules: AvailabilityRules(includeWeekends: includeWeekends),
                                  calendar: calendar, holds: holds)
            .days(from: start, through: end, events: events)
    }
}
