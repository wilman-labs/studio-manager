import Foundation

/// The four buckets a calendar can feed. Priority between them is settled in
/// `AvailabilityEngine`.
public enum CalendarTier: String, CaseIterable, Codable, Sendable {
    case confirmed
    case firstOption
    case secondOption
    case personal

    // Names and explanations depend on the wording chosen in settings, so
    // they live on `HoldWording`.
}
