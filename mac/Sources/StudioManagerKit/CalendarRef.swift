import Foundation

/// A calendar as offered by the system, stripped to what the mapping UI needs.
/// Deliberately not an `EKCalendar` so the mapping logic can be tested without
/// calendar access.
public struct CalendarRef: Identifiable, Hashable, Sendable {
    public let id: String        // EKCalendar.calendarIdentifier
    public let title: String     // e.g. "Confirmed Bookings"
    public let sourceTitle: String  // the account it lives under
    public let isSubscribed: Bool   // true for webcal subscriptions

    public init(id: String, title: String, sourceTitle: String, isSubscribed: Bool) {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.isSubscribed = isSubscribed
    }
}

/// Where the list of calendars comes from. The real one is EventKit; tests
/// use a fake so they never touch a real calendar.
public protocol CalendarSource {
    func calendars() throws -> [CalendarRef]
}

public enum CalendarAccessError: Error, LocalizedError {
    case denied
    case restricted
    case notDetermined

    public var errorDescription: String? {
        switch self {
        case .denied:
            return "Calendar access was denied. Grant it in System Settings > Privacy & Security > Calendars."
        case .restricted:
            return "Calendar access is restricted on this Mac, so the calendars can't be read."
        case .notDetermined:
            return "Calendar access hasn't been requested yet."
        }
    }
}
