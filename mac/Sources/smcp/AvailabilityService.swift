import Foundation
import EventKit
import StudioManagerKit

/// Everything the server is allowed to know, and the only thing it can answer
/// with. Each method returns `PublicDay`, which cannot carry a job name or a
/// personal plan, so no handler has the opportunity to leak one.
struct AvailabilityService {

    enum Failure: Error, LocalizedError {
        case noCalendarAccess
        case notConfigured([CalendarTier])
        case mappingBroken([String])
        case badDate(String)

        /// Deliberately vague about calendar contents, specific about what to
        /// go and fix. These strings reach the caller.
        var errorDescription: String? {
            switch self {
            case .noCalendarAccess:
                return "Studio Manager has no calendar access on this Mac. Open the app and grant it, then retry."
            case .notConfigured(let tiers):
                return "Studio Manager isn't set up yet: no calendar for \(tiers.map(\.displayName).joined(separator: ", ")). Open the app and finish the mapping."
            case .mappingBroken(let names):
                return "A mapped calendar is missing (\(names.count) of them), so availability would be wrong. Open the app and re-map."
            case .badDate(let raw):
                return "Couldn't read '\(raw)' as a date. Use yyyy-MM-dd."
            }
        }
    }

    private let store = EKEventStore()
    private let calendar = Calendar.current

    func requestAccessIfNeeded() async {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            _ = try? await EventKitCalendarSource(store: store).requestAccess()
        }
    }

    /// Resolves the mapping and refuses rather than answering from a tier that
    /// has silently emptied. An empty tier looks exactly like a free day.
    private func resolved() throws -> ResolvedMapping {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw Failure.noCalendarAccess
        }
        let source = EventKitCalendarSource(store: store)
        let available = (try? source.calendars()) ?? []
        let mapping = TierMappingStore.shared.load()

        let (repaired, result) = mapping.resolve(against: available)
        if repaired != mapping { TierMappingStore.shared.save(repaired) }

        if !result.missing.isEmpty {
            throw Failure.mappingBroken(result.missing.map(\.title))
        }
        let unmapped = repaired.unmappedTiers
        if !unmapped.isEmpty { throw Failure.notConfigured(unmapped) }
        return result
    }

    /// A synthetic diary, used only when SMCP_FAKE_DIARY=1.
    ///
    /// Exists so the whole path (JSON-RPC in, PublicDay out) can be exercised
    /// without reading a real calendar. The titles are deliberately the sort
    /// of thing that must never escape, so a test can assert the wire output
    /// contains none of them. Announced loudly on stderr: an answer from this
    /// must never be mistaken for a real one.
    static let fakeDiaryTitles = ["Vogue editorial", "Burberry hold",
                                  "Tescos GSP", "Kitty & Ruth Wedding", "Deelys bday"]

    private var fakeDiary: [StudioEvent]? {
        guard ProcessInfo.processInfo.environment["SMCP_FAKE_DIARY"] == "1" else { return nil }

        let today = calendar.startOfDay(for: Date())
        func at(_ offset: Int, _ hour: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: offset, to: today)!
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
        }
        func allDay(_ offset: Int) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: today)!)
        }

        return [
            StudioEvent(title: "Vogue editorial", tier: .confirmed, start: at(0, 9), end: at(0, 18)),
            StudioEvent(title: "Burberry hold", tier: .firstOption, start: at(1, 9), end: at(1, 18)),
            StudioEvent(title: "Tescos GSP", tier: .secondOption, start: at(2, 9), end: at(2, 18)),
            StudioEvent(title: "Kitty & Ruth Wedding", tier: .personal, start: at(3, 7), end: at(4, 20)),
            StudioEvent(title: "Deelys bday", tier: .personal,
                        start: allDay(5), end: allDay(5), isAllDay: true),
        ]
    }

    func days(fromISO startISO: String?, days requested: Int, includeWeekends: Bool) throws -> [PublicDay] {
        let start: Date
        if let startISO {
            guard let parsed = PublicAvailability.date(fromISO: startISO, calendar: calendar) else {
                throw Failure.badDate(startISO)
            }
            // Never answer about the past: a stale "Available" reads as a
            // current one.
            start = max(parsed, calendar.startOfDay(for: Date()))
        } else {
            start = calendar.startOfDay(for: Date())
        }

        let span = min(max(requested, 1), PublicAvailability.maximumHorizonDays)
        let end = calendar.date(byAdding: .day, value: span - 1, to: start) ?? start

        var rules = AvailabilityRules.default
        rules.includeWeekends = includeWeekends

        let events: [StudioEvent]
        if let fakeDiary {
            events = fakeDiary
        } else {
            let source = EventKitEventSource(store: store, resolved: try resolved())
            // A day either side, so an event starting the evening before or
            // running past the end is still counted against the days returned.
            events = try source.events(
                from: calendar.date(byAdding: .day, value: -1, to: start) ?? start,
                to: calendar.date(byAdding: .day, value: 2, to: end) ?? end
            )
        }
        return AvailabilityEngine(rules: rules, calendar: calendar)
            .days(from: start, through: end, events: events)
            .map { $0.publicProjection(calendar: calendar) }
    }

    func freeDays(count: Int, fromISO startISO: String?, includeWeekends: Bool) throws -> [PublicDay] {
        let wanted = min(max(count, 1), 30)
        let all = try days(fromISO: startISO,
                           days: PublicAvailability.maximumHorizonDays,
                           includeWeekends: includeWeekends)
        return Array(all.filter(\.available).prefix(wanted))
    }
}
