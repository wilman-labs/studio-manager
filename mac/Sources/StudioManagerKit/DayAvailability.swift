import Foundation

/// What one day resolved to. `kind` is the structured answer the UI colours
/// by. The label strings hold the wording.
public struct DayAvailability: Equatable, Sendable {
    /// How a day resolved, listed highest priority first.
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
    /// What holds are called. Carried with the day so every label, wherever it
    /// is read, uses the same words.
    public let holds: HoldWording

    public init(date: Date, kind: Kind, events: [StudioEvent], holds: HoldWording = .standard) {
        self.date = date
        self.kind = kind
        self.events = events
        self.holds = holds
    }

    /// The full label, private detail included. Nothing ships this today; it
    /// is the grid a language model would be handed if a question box returns.
    public var gridLabel: String {
        switch kind {
        case .confirmed:               return "Unavailable (Confirmed)"
        case .firstOption:             return holds.strongerLabel
        case .personalBlock(let names): return "Unavailable (Personal: \(names.joined(separator: "; ")))"
        case .secondOption:            return holds.weakerLabel
        case .availableWithNote(let names): return "Available (Note: \(names.joined(separator: "; ")))"
        case .available:               return "Available"
        }
    }

    /// Safe to send a client. Options are disclosed on purpose, since that's
    /// information a client is entitled to act on. Job names and personal
    /// plans never are: a confirmed job reads as a plain "Unavailable".
    public var clientLabel: String {
        switch kind {
        case .firstOption:  return holds.strongerLabel
        case .secondOption: return holds.weakerLabel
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
        noteParts.joined(separator: "; ")
    }

    /// `note` one event at a time, in `events` order, so the panel can make
    /// each one a link without wording it differently.
    public var noteParts: [String] {
        events.map { "\(holds.tierName($0.tier)): \($0.title)" }
    }

    /// The date format shared by the panel and the copied text, for example
    /// "Mon 2 Nov". Fixed locale: this is a format, not something to localise,
    /// and it keeps the output identical whatever the Mac's region is set to.
    public static func dayFormatter(calendar: Calendar = .current) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE d MMM"
        return formatter
    }
}
