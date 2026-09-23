import Foundation
import EventKit

/// Reads the calendars already subscribed in Calendar.app.
///
/// This replaces the whole fetch-and-parse layer of the Python script:
/// no feed URLs, no credentials on disk, no iCal parsing, no recurrence
/// expansion and no timezone conversion. The OS has done all of it.
public final class EventKitCalendarSource: CalendarSource {
    private let store: EKEventStore

    public init(store: EKEventStore = EKEventStore()) {
        self.store = store
    }

    public var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    /// Prompts on first run. Returns true if we ended up with full access.
    ///
    /// Write-only access is treated as a refusal: it can create events but
    /// can't read them, which for an availability tool is the same as nothing.
    @discardableResult
    public func requestAccess() async throws -> Bool {
        switch authorizationStatus {
        case .fullAccess:
            return true
        case .denied, .writeOnly:
            throw CalendarAccessError.denied
        case .restricted:
            throw CalendarAccessError.restricted
        case .notDetermined:
            return try await store.requestFullAccessToEvents()
        @unknown default:
            return try await store.requestFullAccessToEvents()
        }
    }

    public func calendars() throws -> [CalendarRef] {
        guard authorizationStatus == .fullAccess else {
            throw authorizationStatus == .notDetermined
                ? CalendarAccessError.notDetermined
                : CalendarAccessError.denied
        }
        return store.calendars(for: .event)
            .map {
                CalendarRef(
                    id: $0.calendarIdentifier,
                    title: $0.title,
                    sourceTitle: $0.source?.title ?? "Unknown",
                    // Subscribed webcal feeds land as .subscription, or
                    // .birthday/.calDAV depending on how they were added.
                    isSubscribed: $0.type == .subscription
                )
            }
            .sorted { ($0.sourceTitle, $0.title) < ($1.sourceTitle, $1.title) }
    }
}
