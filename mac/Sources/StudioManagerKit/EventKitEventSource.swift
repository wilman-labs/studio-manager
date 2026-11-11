import Foundation
import EventKit

/// Pulls events from EventKit and tags each with the tier its calendar feeds.
///
/// `events(matching:)` expands recurring events itself and hands back real
/// `Date`s, so there is no recurrence or timezone handling to do here.
public final class EventKitEventSource: EventSource {
    private let store: EKEventStore
    private let tiersByCalendarID: [String: CalendarTier]

    public init(store: EKEventStore, resolved: ResolvedMapping) {
        self.store = store
        var lookup: [String: CalendarTier] = [:]
        for (tier, ids) in resolved.identifiers {
            for id in ids { lookup[id] = tier }
        }
        self.tiersByCalendarID = lookup
    }

    public func events(from: Date, to: Date) throws -> [StudioEvent] {
        let ids = Set(tiersByCalendarID.keys)
        guard !ids.isEmpty else { return [] }

        let calendars = store.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }

        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: calendars)
        // One lookup per series, not per occurrence: a daily event would
        // otherwise ask once for every day in the range.
        var seriesStarts: [String: Date?] = [:]
        func seriesStart(of ek: EKEvent) -> Date? {
            guard ek.hasRecurrenceRules, !ek.isDetached, let id = ek.eventIdentifier else { return nil }
            if let known = seriesStarts[id] { return known }
            // Documented to return a repeating event's first occurrence.
            let first = store.event(withIdentifier: id)?.startDate
            seriesStarts[id] = first
            return first
        }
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
                link: Self.link(externalIdentifier: ek.calendarItemExternalIdentifier,
                                calendarIdentifier: ek.calendar.calendarIdentifier,
                                hasRecurrenceRules: ek.hasRecurrenceRules,
                                isDetached: ek.isDetached,
                                seriesStart: seriesStart(of: ek))
            )
        }
    }
}

extension EventKitEventSource {
    /// Nil without both identifiers, so the panel opens the day instead.
    /// A moved occurrence is still part of a series, so it counts as
    /// repeating whatever its own rules say, and never carries the series'
    /// start: `show` can't select it, so it stays plain text.
    static func link(externalIdentifier: String?, calendarIdentifier: String,
                     hasRecurrenceRules: Bool, isDetached: Bool, seriesStart: Date?) -> EventLink? {
        guard let id = externalIdentifier, !id.isEmpty, !calendarIdentifier.isEmpty else { return nil }
        let isRepeating = hasRecurrenceRules || isDetached
        return EventLink(externalIdentifier: id, calendarIdentifier: calendarIdentifier,
                         isRepeating: isRepeating,
                         seriesStart: isRepeating && !isDetached ? seriesStart : nil)
    }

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

extension EventKitEventSource {
    /// A source for answering someone else, which refuses rather than answers
    /// if access is missing or the mapping is incomplete. Any repair the
    /// mapping needs is saved on the way through.
    public static func forAnswering(store: EKEventStore,
                                    mappingStore: TierMappingStore) throws -> EventKitEventSource {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw AvailabilityService.Failure.noCalendarAccess
        }
        let available = (try? EventKitCalendarSource(store: store).calendars()) ?? []
        let (mapping, resolved) = mappingStore.reconcile(mappingStore.load(), against: available)
        try AvailabilityService.requireComplete(mapping, resolved,
                                                holds: mappingStore.holdWording(for: mapping))
        return EventKitEventSource(store: store, resolved: resolved)
    }
}
