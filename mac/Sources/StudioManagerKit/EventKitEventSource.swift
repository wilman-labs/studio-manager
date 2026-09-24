import Foundation
import EventKit

/// Pulls events from EventKit and tags each with the tier its calendar feeds.
///
/// `events(matching:)` expands recurring events itself, which is the whole
/// `recurring_ical_events` dependency gone, and hands back real `Date`s already
/// in the local zone, which is the timezone conversion gone too.
public final class EventKitEventSource: EventSource {
    private let store: EKEventStore
    private let tiersByCalendarID: [String: CalendarTier]

    public init(store: EKEventStore = EKEventStore(), resolved: ResolvedMapping) {
        self.store = store
        var lookup: [String: CalendarTier] = [:]
        for (tier, ids) in resolved.identifiers {
            for id in ids { lookup[id] = tier }
        }
        self.tiersByCalendarID = lookup
    }

    /// Tiers that resolved to no calendar at all. An empty tier reads as
    /// "nothing on", so the caller should warn rather than answer.
    public var emptyTiers: [CalendarTier] {
        CalendarTier.allCases.filter { tier in
            !tiersByCalendarID.values.contains(tier)
        }
    }

    public func events(from: Date, to: Date) throws -> [StudioEvent] {
        let ids = Set(tiersByCalendarID.keys)
        guard !ids.isEmpty else { return [] }

        let calendars = store.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }

        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: calendars)
        return store.events(matching: predicate).compactMap { ek in
            guard let tier = tiersByCalendarID[ek.calendar.calendarIdentifier],
                  let start = ek.startDate,
                  let end = ek.endDate
            else { return nil }
            return StudioEvent(
                title: ek.title ?? "(untitled)",
                tier: tier,
                start: start,
                end: end,
                isAllDay: ek.isAllDay,
                busyState: Self.busyState(ek.availability),
                calendarTitle: ek.calendar.title,
                isRecurring: ek.hasRecurrenceRules
            )
        }
    }
}

extension EventKitEventSource {
    static func busyState(_ availability: EKEventAvailability) -> EventBusyState {
        switch availability {
        case .busy:        return .busy
        case .free:        return .free
        case .tentative:   return .tentative
        case .unavailable: return .unavailable
        case .notSupported: return .unspecified
        @unknown default:  return .unspecified
        }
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
