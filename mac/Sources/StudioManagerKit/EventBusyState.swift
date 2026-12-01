import Foundation

/// An event's own Busy/Free setting, as EventKit reports it.
///
/// Only a personal event marked Free is kept from blocking a day. On a booking
/// or hold calendar Show As is ignored: a feed can mark a hold Free without
/// anyone choosing it, and that once sent a held day to a client as Available.
public enum EventBusyState: String, Sendable {
    case busy
    case free
    case tentative
    case unavailable
    /// EventKit's `.notSupported`, which is also what a new event starts as.
    /// Treated as busy: over-blocking is the safer error,
    /// since the alternative is telling a client you're free when you aren't.
    case unspecified

    public var blocksByDefault: Bool {
        switch self {
        case .free: return false
        case .busy, .tentative, .unavailable, .unspecified: return true
        }
    }
}
