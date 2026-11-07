import Foundation

/// What a held date is called, everywhere it is named: the settings screen,
/// the panel, the email and the MCP server.
///
/// Two vocabularies, options and pencils, because both are in use and a client
/// should read the words their photographer uses. The weaker hold is opt-in:
/// someone who keeps only one kind of hold never sees it, and their holds read
/// "optioned" or "pencilled" rather than "1st", which would invite a client to
/// ask for a 2nd.
///
/// In code and storage the tiers stay `firstOption` and `secondOption`. Only
/// the words change, so switching never touches a mapping.
public struct HoldWording: Equatable, Sendable {
    public enum Style: String, CaseIterable, Identifiable, Sendable {
        case options
        case pencils

        public var id: String { rawValue }

        /// The picker's label.
        public var title: String {
            switch self {
            case .options: return "Options"
            case .pencils: return "Pencils"
            }
        }
    }

    public var style: Style
    /// Whether the weaker hold is in use. Off means its tier isn't required
    /// and the stronger hold is named without a rank.
    public var usesWeaker: Bool

    public init(style: Style, usesWeaker: Bool) {
        self.style = style
        self.usesWeaker = usesWeaker
    }

    /// Both holds, in options. What the engine and its tests use unless told
    /// otherwise, and what the synthetic diary answers in.
    public static let standard = HoldWording(style: .options, usesWeaker: true)

    /// The weaker hold counts as in use while it has a calendar, whatever the
    /// stored flag says. Otherwise a calendar could be mapped to a tier that
    /// isn't required, and removing it would raise no warning.
    public static func resolve(style: Style, usesWeakerFlag: Bool?, mapping: TierMapping) -> HoldWording {
        HoldWording(style: style,
                    usesWeaker: usesWeakerFlag == true || !mapping[.secondOption].isEmpty)
    }

    /// Tiers that must have a calendar before anything is answered.
    public var requiredTiers: [CalendarTier] {
        CalendarTier.allCases.filter { $0 != .secondOption || usesWeaker }
    }

    // MARK: - Names

    public func tierName(_ tier: CalendarTier) -> String {
        switch (tier, style) {
        case (.confirmed, _):          return "Confirmed"
        case (.personal, _):           return "Personal"
        case (.firstOption, .options): return usesWeaker ? "1st option" : "Option"
        case (.firstOption, .pencils): return usesWeaker ? "Heavy pencil" : "Pencil"
        case (.secondOption, .options): return "2nd option"
        case (.secondOption, .pencils): return "Light pencil"
        }
    }

    /// The checkbox that turns the weaker hold on.
    public var weakerToggleTitle: String {
        switch style {
        case .options: return "Also use 2nd options"
        case .pencils: return "Also use light pencils"
        }
    }

    // MARK: - What a client reads

    public var strongerLabel: String {
        switch style {
        case .options: return usesWeaker ? "Unavailable (1st optioned)" : "Unavailable (optioned)"
        case .pencils: return usesWeaker ? "Unavailable (heavy pencil)" : "Unavailable (pencilled)"
        }
    }

    /// Not conditional on `usesWeaker`: a day only resolves to the weaker hold
    /// when its tier has a calendar, which turns it on.
    public var weakerLabel: String {
        switch style {
        case .options: return "Available (2nd optioned)"
        case .pencils: return "Available (light pencil)"
        }
    }

    /// The verb for a held day, as the MCP instructions use it.
    var heldWord: String {
        switch style {
        case .options: return "optioned"
        case .pencils: return "pencilled"
        }
    }

    // MARK: - The settings screen

    /// What each tier is for. These quote the exact label a client is sent,
    /// rather than describing it: "the client is told why" once read as though
    /// the job itself was disclosed. `CalendarTierExplanationTests` pins every
    /// quote against the label it claims, in every wording.
    public func explanation(_ tier: CalendarTier) -> String {
        switch tier {
        case .confirmed:
            return "Booked jobs. Shows to a client as \"Unavailable\"."
        case .firstOption:
            let what: String
            switch (style, usesWeaker) {
            case (.options, true):  what = "Held for a client, ahead of any 2nd option."
            case (.pencils, true):  what = "A firm hold for a client."
            case (_, false):        what = "Held for a client."
            }
            return "\(what) Shows to a client as \"\(strongerLabel)\"."
        case .secondOption:
            let what: String
            switch style {
            case .options: what = "A backup hold behind another client's."
            case .pencils: what = "A loose hold. Another client could still book it."
            }
            return "\(what) Shows to a client as \"\(weakerLabel)\"."
        case .personal:
            return "Your own diary. Only takes a day out if it spans days or fills most of one."
        }
    }
}

extension TierMapping {
    /// Required tiers with nothing mapped to them, so the UI can say which still
    /// needs a calendar rather than refusing to start.
    public func unmappedTiers(_ holds: HoldWording) -> [CalendarTier] {
        holds.requiredTiers.filter { self[$0].isEmpty }
    }
}

extension TierMappingStore {
    public static let holdStyleKey = "holdStyle"
    public static let usesWeakerHoldKey = "usesWeakerHold"

    public func loadHoldStyle() -> HoldWording.Style {
        defaults.string(forKey: Self.holdStyleKey).flatMap(HoldWording.Style.init(rawValue:)) ?? .options
    }

    public func saveHoldStyle(_ style: HoldWording.Style) {
        defaults.set(style.rawValue, forKey: Self.holdStyleKey)
    }

    /// Nil until it has been set, which reads as off.
    public func loadUsesWeakerHold() -> Bool? {
        defaults.object(forKey: Self.usesWeakerHoldKey) as? Bool
    }

    public func saveUsesWeakerHold(_ on: Bool) {
        defaults.set(on, forKey: Self.usesWeakerHoldKey)
    }

    /// Records the weaker hold as in use while it has a calendar, so removing
    /// that calendar leaves the tier required and flagged, not quietly gone.
    /// Covers a mapping made before the flag existed, too.
    public func recordWeakerInUse(_ mapping: TierMapping) {
        if !mapping[.secondOption].isEmpty, loadUsesWeakerHold() != true {
            saveUsesWeakerHold(true)
        }
    }

    /// The wording for this mapping, read fresh, so the panel and the server
    /// answer in whatever was set last.
    public func holdWording(for mapping: TierMapping) -> HoldWording {
        HoldWording.resolve(style: loadHoldStyle(), usesWeakerFlag: loadUsesWeakerHold(), mapping: mapping)
    }
}
