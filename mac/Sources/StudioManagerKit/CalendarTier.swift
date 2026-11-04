import Foundation

/// The four buckets a calendar can feed. Priority between them is settled in
/// `AvailabilityEngine`.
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
    ///
    /// These quote the exact label a client is sent, rather than describing
    /// it. "The client is told why" read as though the job itself was
    /// disclosed; showing the literal string leaves no room to wonder.
    /// `CalendarTierExplanationTests` pins each quote against the label it
    /// claims, so the two can't drift apart.
    public var explanation: String {
        switch self {
        case .confirmed:
            return "Booked jobs. Shows to a client as \"Unavailable\"."
        case .firstOption:
            return "Held for a client. Shows to a client as \"Unavailable (1st optioned)\"."
        case .secondOption:
            return "Pencilled. Shows to a client as \"Available (2nd optioned)\"."
        case .personal:
            return "Your own diary. Only takes a day out if it spans days or fills most of one."
        }
    }
}
