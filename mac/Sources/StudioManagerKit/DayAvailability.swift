import Foundation

/// What one day resolved to. `kind` is the structured answer the UI colours
/// by; the label strings exist so the wording stays identical to the Python
/// version that has been in use.
public struct DayAvailability: Equatable, Sendable {
    /// How a day resolved, highest priority first in `Kind.allCases` order.
    public enum Kind: Equatable, Sendable {
        case confirmed
        case firstOption
        /// Personal event big enough to take the day out, with its name(s).
        case personalBlock([String])
        case secondOption
        /// Free, but something small is on, with its name(s).
        case availableWithNote([String])
        case available

        public var isAvailable: Bool {
            switch self {
            case .confirmed, .firstOption, .personalBlock: return false
            case .secondOption, .availableWithNote, .available: return true
            }
        }
    }

    public let date: Date
    public let kind: Kind
    /// All events on the day, for the reference-only notes section.
    public let events: [StudioEvent]

    public init(date: Date, kind: Kind, events: [StudioEvent]) {
        self.date = date
        self.kind = kind
        self.events = events
    }

    /// The full label, matching the Python grid exactly.
    public var gridLabel: String {
        switch kind {
        case .confirmed:               return "Unavailable (Confirmed)"
        case .firstOption:             return "Unavailable (1st optioned)"
        case .personalBlock(let names): return "Unavailable (Personal: \(names.joined(separator: "; ")))"
        case .secondOption:            return "Available (2nd optioned)"
        case .availableWithNote(let names): return "Available (Note: \(names.joined(separator: "; ")))"
        case .available:               return "Available"
        }
    }

    /// Safe to send a client. Options are disclosed on purpose, since that's
    /// information a client is entitled to act on. Job names and personal
    /// plans never are: a confirmed job reads as a plain "Unavailable".
    public var clientLabel: String {
        switch kind {
        case .firstOption:  return "Unavailable (1st optioned)"
        case .secondOption: return "Available (2nd optioned)"
        case .confirmed, .personalBlock: return "Unavailable"
        case .available, .availableWithNote: return "Available"
        }
    }

    /// Traffic light for the client-facing list, pairing with `clientLabel`.
    ///
    /// A confirmed job and a personal block share red deliberately: both read
    /// "Unavailable", and the colour must not hint which it was. Anything a
    /// client could still book is green or yellow.
    public var clientMarker: String {
        switch kind {
        case .available, .availableWithNote: return "\u{1F7E2}"  // green
        case .secondOption:                  return "\u{1F7E1}"  // yellow
        case .firstOption:                   return "\u{1F7E0}"  // orange
        case .confirmed, .personalBlock:     return "\u{1F534}"  // red
        }
    }

    /// What's actually on, for your eyes only.
    public var note: String {
        events.map { "\(Self.kindWord($0.tier)): \($0.title)" }.joined(separator: "; ")
    }

    private static func kindWord(_ tier: CalendarTier) -> String {
        switch tier {
        case .confirmed:    return "Confirmed"
        case .firstOption:  return "1st option"
        case .secondOption: return "2nd option"
        case .personal:     return "Personal"
        }
    }
}
