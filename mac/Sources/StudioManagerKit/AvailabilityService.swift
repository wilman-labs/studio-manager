import Foundation

/// What the MCP server can answer. Every method returns `PublicDay`, which
/// cannot carry a job name or a personal plan, so no caller has the opportunity
/// to leak one.
public struct AvailabilityService {
    public enum Failure: Error, LocalizedError, Equatable {
        case noCalendarAccess
        case notConfigured([CalendarTier])
        case mappingBroken(missing: Int)
        case badDate(String)

        /// Vague about calendar contents, specific about what to go and fix.
        /// These strings reach the caller.
        public var errorDescription: String? {
            switch self {
            case .noCalendarAccess:
                return "Studio Manager has no calendar access on this Mac. Open the app and grant it, then retry."
            case .notConfigured(let tiers):
                return "Studio Manager isn't set up yet: no calendar for \(tiers.map(\.displayName).joined(separator: ", ")). Open the app and finish the mapping."
            case .mappingBroken(let missing):
                return "A mapped calendar is missing (\(missing) of them), so availability would be wrong. Open the app and re-map."
            case .badDate(let raw):
                return "Couldn't read '\(raw)' as a date. Use yyyy-MM-dd."
            }
        }
    }

    /// Most free days `freeDays` will return.
    public static let maximumFreeDays = 30

    private let calendar: Calendar
    private let now: () -> Date
    private let makeSource: () throws -> any EventSource

    /// `makeSource` runs only once a request has been validated, so a malformed
    /// date is refused without touching the calendars.
    public init(calendar: Calendar = .current,
                now: @escaping () -> Date = { Date() },
                makeSource: @escaping () throws -> any EventSource) {
        self.calendar = calendar
        self.now = now
        self.makeSource = makeSource
    }

    public func days(fromISO startISO: String?, days requested: Int,
                     includeWeekends: Bool) throws -> [PublicDay] {
        let today = calendar.startOfDay(for: now())
        let start: Date
        if let startISO {
            guard let parsed = PublicAvailability.date(fromISO: startISO, calendar: calendar) else {
                throw Failure.badDate(startISO)
            }
            // Never answer about the past: a stale "Available" reads as a
            // current one.
            start = max(parsed, today)
        } else {
            start = today
        }

        let span = min(max(requested, 1), PublicAvailability.maximumHorizonDays)
        let end = calendar.date(byAdding: .day, value: span - 1, to: start) ?? start

        return try AvailabilityReader(source: makeSource(), calendar: calendar)
            .days(from: start, through: end, includeWeekends: includeWeekends)
            .map { $0.publicProjection(calendar: calendar) }
    }

    public func freeDays(count: Int, fromISO startISO: String?,
                         includeWeekends: Bool) throws -> [PublicDay] {
        let wanted = min(max(count, 1), Self.maximumFreeDays)
        let all = try days(fromISO: startISO,
                           days: PublicAvailability.maximumHorizonDays,
                           includeWeekends: includeWeekends)
        return Array(all.filter(\.available).prefix(wanted))
    }

    /// Refuses rather than answering from a tier that has silently emptied. An
    /// empty tier looks exactly like a free day.
    public static func requireComplete(_ mapping: TierMapping,
                                       _ resolved: ResolvedMapping) throws {
        if !resolved.missing.isEmpty {
            throw Failure.mappingBroken(missing: resolved.missing.count)
        }
        let unmapped = mapping.unmappedTiers
        if !unmapped.isEmpty { throw Failure.notConfigured(unmapped) }
    }
}
