import Foundation

/// The name the MCP server uses for whoever's availability it reports.
///
/// The server tells an assistant whose diary it is answering from, so a copy
/// given to someone else must not name the original owner. Left blank, it says
/// "the user", which fits whatever the work is. Set in the app's settings and stored beside the mapping
/// in the shared suite, so the server reads what the app wrote.
public enum OwnerName {
    public static let fallback = "the user"
    public static let maximumLength = 60

    /// One line, trimmed and capped, or nil if nothing is left. It goes into
    /// text an assistant reads as instructions, so a pasted paragraph or a
    /// stray newline is flattened rather than passed through.
    public static func clean(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let words = raw.components(separatedBy: .whitespacesAndNewlines)
            .map { String($0.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }) }
            .filter { !$0.isEmpty }
        let line = words.joined(separator: " ")
        guard !line.isEmpty else { return nil }
        return String(line.prefix(maximumLength)).trimmingCharacters(in: .whitespaces)
    }

    /// The wording the server hands an assistant. Kept here, beside the name,
    /// so the substitution can be tested without the server binary.
    public struct Wording: Equatable {
        public let instructions: String
        public let getAvailability: String
        public let findFreeDays: String

        /// `holds` sets the status words the descriptions list, so an
        /// assistant is told the same words the answers will use.
        public init(name raw: String?, holds: HoldWording = .standard) {
            let who = OwnerName.clean(raw) ?? OwnerName.fallback
            instructions = """
                Reports availability for \(who). It can say whether a \
                day is free and whether it is \(holds.heldWord), and nothing else: event \
                names, clients and personal commitments are not available \
                through this server and asking for them will not produce them. \
                Dates and weekdays are computed here, so use the weekday given \
                with each date rather than working it out.
                """
            let statuses = holds.usesWeaker
                ? "Statuses are: Available; \(holds.weakerLabel), meaning bookable but "
                    + "another client has a looser hold on it; Unavailable; and "
                    + "\(holds.strongerLabel), meaning held for another client."
                : "Statuses are: Available; Unavailable; and \(holds.strongerLabel), "
                    + "meaning held for another client."
            getAvailability = """
                Which days \(who) is free to take on work, over a date range. \
                Returns one entry per working day with its weekday and status. \
                \(statuses) \
                Never returns what is in the diary, only whether a day is free.
                """
            let includes = holds.usesWeaker
                ? " Includes days marked \(holds.weakerLabel), which are still bookable."
                : ""
            findFreeDays = """
                The next few days \(who) could take a booking, soonest \
                first. Use this for "when is the next free day?" rather than \
                fetching a range and filtering it.\(includes)
                """
        }
    }
}

extension TierMappingStore {
    public static let ownerNameKey = "ownerName"

    /// As typed, so the settings field keeps a trailing space while someone is
    /// still typing. Read through `OwnerName.clean` before use.
    public func loadOwnerName() -> String {
        defaults.string(forKey: Self.ownerNameKey) ?? ""
    }

    public func saveOwnerName(_ raw: String) {
        if raw.isEmpty {
            defaults.removeObject(forKey: Self.ownerNameKey)
        } else {
            defaults.set(String(raw.prefix(OwnerName.maximumLength * 2)), forKey: Self.ownerNameKey)
        }
    }
}
