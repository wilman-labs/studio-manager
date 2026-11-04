import Foundation

/// An event's own Busy/Free setting, as EventKit reports it.
///
/// An event marked Free never decides a day's status, on any tier. Every other
/// state counts as a commitment.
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
