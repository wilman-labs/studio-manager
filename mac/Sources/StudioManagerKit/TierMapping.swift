import Foundation

/// One calendar assigned to a tier.
///
/// The title and account are stored alongside the identifier on purpose. A
/// subscribed calendar that gets removed and re-added in Calendar.app can come
/// back with a new `calendarIdentifier`, which would silently orphan the mapping
/// and make the app report a booked day as free. Keeping them lets `resolve`
/// recognise it and heal the binding.
public struct CalendarBinding: Codable, Hashable, Sendable {
    public var identifier: String
    public var title: String
    /// The account it lives under. Nil on a binding saved before this was
    /// recorded; it is filled in the next time the calendar is found.
    public var source: String?
    /// Set when this was re-matched by name, until David confirms it's the
    /// right calendar. Stored, so the notice survives a restart and still shows
    /// when the MCP server was the one that made the match.
    public var needsConfirmation: Bool?

    public init(identifier: String, title: String) {
        self.identifier = identifier
        self.title = title
    }

    public init(_ ref: CalendarRef) {
        self.identifier = ref.id
        self.title = ref.title
        self.source = ref.sourceTitle
    }
}

/// Which calendars feed which tier. Several calendars can feed one tier.
public struct TierMapping: Codable, Equatable, Sendable {
    /// Keyed by `CalendarTier.rawValue`. JSONEncoder only writes a dictionary
    /// as an object when the key is String or Int, so an enum-keyed dictionary
    /// would silently serialise as a flat array. Keying by raw value keeps the
    /// stored JSON readable and stable.
    private var bindings: [String: [CalendarBinding]]

    public init() {
        self.bindings = [:]
    }

    public subscript(tier: CalendarTier) -> [CalendarBinding] {
        get { bindings[tier.rawValue] ?? [] }
        set { bindings[tier.rawValue] = newValue.isEmpty ? nil : newValue }
    }

    public mutating func assign(_ ref: CalendarRef, to tier: CalendarTier) {
        // A calendar feeding two tiers would make its events count twice under
        // conflicting priorities, so assigning moves it rather than copies it.
        for t in CalendarTier.allCases {
            self[t] = self[t].filter { $0.identifier != ref.id }
        }
        self[tier] = self[tier] + [CalendarBinding(ref)]
    }

    public mutating func unassign(_ ref: CalendarRef) {
        unassign(identifier: ref.id)
    }

    /// By identifier, so a binding whose calendar no longer exists on this Mac
    /// can still be removed.
    public mutating func unassign(identifier: String) {
        for t in CalendarTier.allCases {
            self[t] = self[t].filter { $0.identifier != identifier }
        }
    }

    /// Accepts every re-match made so far, which clears the notice.
    public mutating func confirmRematched() {
        for t in CalendarTier.allCases {
            self[t] = self[t].map { var binding = $0; binding.needsConfirmation = nil; return binding }
        }
    }

    public func tier(for ref: CalendarRef) -> CalendarTier? {
        CalendarTier.allCases.first { self[$0].contains { $0.identifier == ref.id } }
    }

    /// Tiers with nothing mapped to them, so the UI can say which still needs a
    /// calendar rather than refusing to start.
    public var unmappedTiers: [CalendarTier] {
        CalendarTier.allCases.filter { self[$0].isEmpty }
    }
}

// MARK: - Resolving against what's actually on the machine

public struct ResolvedMapping: Equatable, Sendable {
    /// Calendar identifiers to read, per tier, all confirmed to exist.
    public var identifiers: [CalendarTier: [String]]
    /// Bindings re-matched by name and not yet confirmed.
    public var healed: [CalendarBinding]
    /// Bindings that no longer match any calendar on this Mac.
    public var missing: [CalendarBinding]

    public var hasProblems: Bool { !healed.isEmpty || !missing.isEmpty }
}

extension TierMapping {
    /// Matches stored bindings against the calendars currently available.
    ///
    /// Identifier first, then name as a fallback. A name match rewrites the
    /// stored identifier so the repair is permanent, and stays reported until
    /// it is confirmed, because it can't prove it's the same calendar.
    ///
    /// A name match has to be the only calendar with that name, in the same
    /// account, and not already mapped. Anything looser could quietly start
    /// reading a different calendar, so it is reported as missing instead.
    public func resolve(against available: [CalendarRef]) -> (mapping: TierMapping, result: ResolvedMapping) {
        let byIdentifier = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Ambiguous titles are dropped rather than guessed at: picking the
        // wrong "Personal" is exactly the failure that hides a booking.
        var titleCounts: [String: Int] = [:]
        for ref in available { titleCounts[ref.title, default: 0] += 1 }
        let byUniqueTitle = Dictionary(
            available.filter { titleCounts[$0.title] == 1 }.map { ($0.title, $0) },
            uniquingKeysWith: { a, _ in a }
        )

        var claimed = Set(CalendarTier.allCases.flatMap { self[$0].map(\.identifier) })

        var repaired = self
        var identifiers: [CalendarTier: [String]] = [:]
        var healed: [CalendarBinding] = []
        var missing: [CalendarBinding] = []

        for tier in CalendarTier.allCases {
            var live: [String] = []
            var rebuilt: [CalendarBinding] = []

            for binding in self[tier] {
                if let ref = byIdentifier[binding.identifier] {
                    live.append(ref.id)
                    // Keep the stored title and account current.
                    var current = CalendarBinding(ref)
                    current.needsConfirmation = binding.needsConfirmation
                    rebuilt.append(current)
                    if current.needsConfirmation == true { healed.append(current) }
                } else if let ref = byUniqueTitle[binding.title],
                          binding.source == ref.sourceTitle,
                          !claimed.contains(ref.id) {
                    claimed.insert(ref.id)
                    live.append(ref.id)
                    var matched = CalendarBinding(ref)
                    matched.needsConfirmation = true
                    rebuilt.append(matched)
                    healed.append(matched)
                } else {
                    missing.append(binding)
                    rebuilt.append(binding)  // keep it, so it can come back
                }
            }

            repaired[tier] = rebuilt
            if !live.isEmpty { identifiers[tier] = live }
        }

        return (repaired, ResolvedMapping(identifiers: identifiers, healed: healed, missing: missing))
    }
}

// MARK: - Persistence

/// Stored in UserDefaults. These are calendar identifiers and names, not
/// credentials, so there's nothing here that needs the Keychain. That is the
/// whole point of moving to EventKit: the webcal URLs, which *are* bearer
/// credentials, stay in Calendar.app and never reach this app.
public struct TierMappingStore {
    public static let defaultsKey = "tierMapping"

    /// An explicit suite so the app and the MCP server read the same mapping.
    /// Without it each binary gets its own domain, and the mapping set up in
    /// the app would be invisible to the server.
    ///
    /// Deliberately not the app's own bundle identifier, which Apple documents
    /// as invalid for a suite name. The two binaries have to agree on purpose,
    /// not by accident.
    public static let suiteName = "io.w-labs.studio-manager.shared"

    /// Where the mapping lived before the identifiers moved to the W-Labs
    /// domain. Read once, on a first load that finds nothing, so an existing
    /// mapping survives the rename instead of four calendars needing mapping
    /// again. An empty tier reads exactly like a free day, so losing one
    /// quietly would be worse than it sounds.
    public static let legacySuiteName = "com.davidwilman.studio-manager.shared"

    public static var shared: TierMappingStore {
        TierMappingStore(defaults: UserDefaults(suiteName: suiteName) ?? .standard,
                         legacy: UserDefaults(suiteName: legacySuiteName))
    }

    private let defaults: UserDefaults
    private let legacy: UserDefaults?

    /// `legacy` is nil unless asked for, so tests and any other caller never
    /// reach into the real previous suite.
    public init(defaults: UserDefaults = .standard, legacy: UserDefaults? = nil) {
        self.defaults = defaults
        self.legacy = legacy
    }

    public func load() -> TierMapping {
        if let data = defaults.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode(TierMapping.self, from: data) {
            return decoded
        }
        // Nothing stored yet. Adopt the pre-rename mapping if there is one,
        // and write it through so this only happens once.
        if let legacy,
           let data = legacy.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode(TierMapping.self, from: data) {
            save(decoded)
            return decoded
        }
        return TierMapping()
    }

    public func save(_ mapping: TierMapping) {
        guard let data = try? JSONEncoder().encode(mapping) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    /// Resolves a mapping against the calendars on this Mac and saves any
    /// repair, so a healed identifier only has to be healed once.
    public func reconcile(_ mapping: TierMapping,
                          against available: [CalendarRef]) -> (mapping: TierMapping, result: ResolvedMapping) {
        let (repaired, result) = mapping.resolve(against: available)
        if repaired != mapping { save(repaired) }
        return (repaired, result)
    }
}
