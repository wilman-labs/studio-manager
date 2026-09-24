import Foundation

/// Turns events into a day-by-day answer.
///
/// Every date, weekday and status is settled here, never by a language model.
/// That was the fix for the original bug where the model paired dates with the
/// wrong weekdays, and the rule survives the move to Swift.
public struct AvailabilityEngine {
    public var rules: AvailabilityRules
    public var calendar: Calendar

    public init(rules: AvailabilityRules = .default, calendar: Calendar = .current) {
        self.rules = rules
        self.calendar = calendar
    }

    /// One entry per working day from `start`, for `rules.lookaheadDays` days.
    public func days(from start: Date, events: [StudioEvent]) -> [DayAvailability] {
        let first = calendar.startOfDay(for: start)
        let last = calendar.date(byAdding: .day, value: rules.lookaheadDays - 1, to: first) ?? first
        return days(from: first, through: last, events: events)
    }

    public func days(from start: Date, through end: Date, events: [StudioEvent]) -> [DayAvailability] {
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        guard first <= last else { return [] }

        let byDay = index(events, from: first, through: last)

        var result: [DayAvailability] = []
        var day = first
        while day <= last {
            defer { day = calendar.date(byAdding: .day, value: 1, to: day) ?? last.addingTimeInterval(86_400) }
            if !rules.includeWeekends && isWeekend(day) { continue }
            result.append(resolve(day: day, entries: byDay[day] ?? []))
        }
        return result
    }

    public func isWeekend(_ day: Date) -> Bool {
        let weekday = calendar.component(.weekday, from: day)
        return weekday == calendar.firstWeekdayOfWeekend || weekday == calendar.secondWeekdayOfWeekend
    }

    // MARK: - Internals

    /// An event as it lands on one particular day. A personal event is judged
    /// per day, because the same event can block Monday and merely annotate
    /// the Friday it started on.
    private struct Entry {
        var event: StudioEvent
        var blocksDay: Bool
    }

    /// Spreads every event across each day it covers. A multi-day job or a
    /// wedding weekend has to occupy all of its days, not just the one it
    /// starts on, or the middle days read as free.
    private func index(_ events: [StudioEvent], from first: Date, through last: Date) -> [Date: [Entry]] {
        var byDay: [Date: [Entry]] = [:]
        for event in events {
            let span = event.daySpan(in: calendar)
            var day = max(span.first, first)
            let stop = min(span.last, last)
            while day <= stop {
                let blocks = event.tier == .personal
                    && event.blocksWorkingDay(day, rules: rules, calendar: calendar)
                byDay[day, default: []].append(Entry(event: event, blocksDay: blocks))
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return byDay
    }

    private func resolve(day: Date, entries: [Entry]) -> DayAvailability {
        // Real events first, reminders after. All-day entries start at
        // midnight, so sorting purely by time put bin day and birthdays ahead
        // of the trip that actually took the day out. Within each group, the
        // order the day happens in.
        let ordered = entries.sorted {
            (($0.event.isAllDay ? 1 : 0), $0.event.start, $0.event.title)
                < (($1.event.isAllDay ? 1 : 0), $1.event.start, $1.event.title)
        }
        let events = ordered.map(\.event)

        // Anything marked Free is excluded from deciding the status, whatever
        // tier it sits on. A tax deadline on the bookings calendar shouldn't
        // read as a booking. It still shows up in the notes.
        let committing = ordered.filter { $0.event.busyState.blocksByDefault }

        func titles(_ tier: CalendarTier) -> [String] {
            committing.filter { $0.event.tier == tier }.map(\.event.title)
        }

        let kind: DayAvailability.Kind
        if !titles(.confirmed).isEmpty {
            kind = .confirmed
        } else if !titles(.firstOption).isEmpty {
            kind = .firstOption
        } else if case let blocking = committing.filter({ $0.blocksDay }), !blocking.isEmpty {
            // Personal blocks outrank a 2nd option: the day is genuinely gone,
            // even though a pencilled job would otherwise read as available.
            kind = .personalBlock(blocking.map(\.event.title))
        } else if !titles(.secondOption).isEmpty {
            kind = .secondOption
        } else if case let notes = ordered.filter({ $0.event.tier == .personal }).map(\.event.title),
                  !notes.isEmpty {
            kind = .availableWithNote(notes)
        } else {
            kind = .available
        }

        return DayAvailability(date: day, kind: kind, events: events)
    }
}

private extension Calendar {
    var firstWeekdayOfWeekend: Int { 7 }  // Saturday
    var secondWeekdayOfWeekend: Int { 1 } // Sunday
}
