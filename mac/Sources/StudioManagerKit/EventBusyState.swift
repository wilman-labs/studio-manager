import Foundation

/// An event's own Busy/Free setting, as EventKit reports it.
///
/// Carried on `StudioEvent` but not yet consulted by the rules. Whether it can
/// separate a real commitment from a bin-day reminder depends on what the
/// calendars actually report, which `smctl audit` exists to find out.
public enum EventBusyState: String, Sendable, CaseIterable {
    case busy
    case free
    case tentative
    case unavailable
    /// EventKit's `.notSupported`, which is also what a new event starts as.
    /// Treated as busy wherever it matters: over-blocking is the safer error,
    /// since the alternative is telling a client you're free when you aren't.
    case unspecified

    public var blocksByDefault: Bool {
        switch self {
        case .free: return false
        case .busy, .tentative, .unavailable, .unspecified: return true
        }
    }
}
