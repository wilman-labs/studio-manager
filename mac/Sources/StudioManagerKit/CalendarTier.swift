import Foundation

/// The four buckets a calendar can feed. Ported from the Python
/// `CALENDARS` / `PRIORITY_ORDER` tables so the rules stay identical.
public enum CalendarTier: String, CaseIterable, Codable, Sendable {
    case confirmed
    case firstOption
    case secondOption
    case personal

    /// Shown in the settings UI.
    public var displayName: String {
        switch self {
        case .confirmed:    return "Confirmed"
        case .firstOption:  return "1st option"
        case .secondOption: return "2nd option"
        case .personal:     return "Personal"
        }
    }

    /// What this tier is for, so the mapping screen explains itself.
    public var explanation: String {
        switch self {
        case .confirmed:    return "Booked jobs. Always unavailable."
        case .firstOption:  return "Held for a client. Unavailable, and the client is told why."
        case .secondOption: return "Pencilled. Still available, and the client is told why."
        case .personal:     return "Your own diary. Blocks the day only if it's all-day or takes up most of it."
        }
    }

    /// Highest priority first. Plain `.personal` is absent on purpose: it only
    /// adds a note unless it qualifies as a block, which is decided per day
    /// rather than per tier. Matches Python's PRIORITY_ORDER.
    public static let priorityOrder: [CalendarTier] = [.confirmed, .firstOption, .secondOption]
}
