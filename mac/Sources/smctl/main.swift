import Foundation
import StudioManagerKit

// Phase 1 harness. Proves the EventKit path and drives the tier mapping from
// the terminal, before any of it is wired to a UI.

let store = TierMappingStore.shared

func usage() -> Never {
    print("""
    smctl - Studio Manager calendar setup

      smctl demo         Show the mapping flow against fake calendars.
                         Touches no real calendar and needs no permission.
      smctl calendars    List the calendars on this Mac. Prompts for access
                         the first time.
      smctl map <tier> <name-or-id>    Assign a calendar to a tier.
      smctl unmap <name-or-id>         Remove a calendar from its tier.
      smctl show         Show the current mapping and flag any problems.
      smctl availability [days]   Work out availability from your calendars.
                         Defaults to 14 days.
      smctl audit [days] [--redact]
                         Report what Busy/Free setting EventKit gives each
                         event, to see whether it can tell a real commitment
                         from a reminder. --redact hides event titles so the
                         output is safe to share.
      smctl reset        Clear the mapping.

    Tiers: confirmed, first, second, personal
    """)
    exit(1)
}

func tier(named raw: String) -> CalendarTier {
    switch raw.lowercased() {
    case "confirmed": return .confirmed
    case "first", "1st", "firstoption": return .firstOption
    case "second", "2nd", "secondoption": return .secondOption
    case "personal": return .personal
    default:
        print("Unknown tier '\(raw)'. Use: confirmed, first, second, personal")
        exit(1)
    }
}

func describe(_ mapping: TierMapping, available: [CalendarRef]) {
    let (repaired, result) = mapping.resolve(against: available)
    if repaired != mapping { store.save(repaired) }

    for t in CalendarTier.allCases {
        let bound = repaired[t]
        let names = bound.isEmpty ? "(nothing mapped)" : bound.map(\.title).joined(separator: ", ")
        print(String(format: "  %-12s %@", (t.displayName as NSString).utf8String!, names))
    }

    if !result.healed.isEmpty {
        print("\n  Note: re-matched by name after the identifier changed:")
        for b in result.healed { print("    - \(b.title)") }
    }
    if !result.missing.isEmpty {
        print("\n  WARNING: mapped but not found on this Mac:")
        for b in result.missing { print("    - \(b.title)") }
        print("  Those tiers will read as empty, which would show a booked day as free.")
    }
    let unmapped = repaired.unmappedTiers
    if !unmapped.isEmpty {
        print("\n  Still to map: \(unmapped.map(\.displayName).joined(separator: ", "))")
    }
}

/// Resolves a user-typed calendar name or identifier to exactly one calendar.
func findCalendar(_ needle: String, in available: [CalendarRef]) -> CalendarRef {
    if let exact = available.first(where: { $0.id == needle }) { return exact }
    let matches = available.filter { $0.title.lowercased() == needle.lowercased() }
    if matches.count == 1 { return matches[0] }
    if matches.isEmpty {
        print("No calendar called '\(needle)'. Run 'smctl calendars' to see the list.")
    } else {
        print("'\(needle)' matches \(matches.count) calendars. Use the identifier instead:")
        for m in matches { print("  \(m.id)  (\(m.sourceTitle))") }
    }
    exit(1)
}

func liveCalendars() async -> [CalendarRef] {
    let source = EventKitCalendarSource()
    do {
        guard try await source.requestAccess() else {
            print("Calendar access was not granted.")
            exit(1)
        }
        return try source.calendars()
    } catch {
        print("\(error.localizedDescription)")
        exit(1)
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { usage() }

switch command {
case "demo":
    let available = try! FakeCalendarSource.sample.calendars()
    print("Fake calendars (no real calendar touched):\n")
    for c in available {
        print("  \(c.title)  [\(c.sourceTitle)]\(c.isSubscribed ? "  subscribed" : "")")
    }
    var m = TierMapping()
    print("\nBefore mapping:")
    describe(m, available: available)

    // Looked up by title rather than position so the demo can't drift out of
    // step with the order the sample happens to be declared in.
    func pick(_ title: String) -> CalendarRef { findCalendar(title, in: available) }
    m.assign(pick("Confirmed Bookings"), to: .confirmed)
    m.assign(pick("1st Options"), to: .firstOption)
    m.assign(pick("2nd Options"), to: .secondOption)
    m.assign(pick("Personal"), to: .personal)
    m.assign(pick("Family"), to: .personal)   // two calendars feeding one tier
    print("\nAfter mapping:")
    describe(m, available: available)

    // Rules run against synthetic events, so this needs no calendar at all.
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    let daysToMonday = (9 - cal.component(.weekday, from: today)) % 7
    let monday = cal.date(byAdding: .day, value: daysToMonday == 0 ? 7 : daysToMonday, to: today)!
    let events = sampleEvents(calendar: cal, from: monday)
    let engine = AvailabilityEngine(rules: .default, calendar: cal)
    let days = engine.days(from: monday,
                           through: cal.date(byAdding: .day, value: 13, to: monday)!,
                           events: events)

    print("\nAvailability from synthetic events (a fortnight from \(gridFormatter.string(from: monday))):\n")
    renderGrid(days)
    renderEmail(days, calendar: cal)

case "calendars":
    let available = await liveCalendars()
    print("Calendars on this Mac:\n")
    for c in available {
        let tag = store.load().tier(for: c).map { " -> \($0.displayName)" } ?? ""
        print("  \(c.title)  [\(c.sourceTitle)]\(c.isSubscribed ? "  subscribed" : "")\(tag)")
        print("    id: \(c.id)")
    }

case "map":
    guard args.count == 3 else { usage() }
    let t = tier(named: args[1])
    let available = await liveCalendars()
    let cal = findCalendar(args[2], in: available)
    var m = store.load()
    m.assign(cal, to: t)
    store.save(m)
    print("Mapped '\(cal.title)' to \(t.displayName).\n")
    describe(m, available: available)

case "unmap":
    guard args.count == 2 else { usage() }
    let available = await liveCalendars()
    let cal = findCalendar(args[1], in: available)
    var m = store.load()
    m.unassign(cal)
    store.save(m)
    print("Unmapped '\(cal.title)'.\n")
    describe(m, available: available)

case "show":
    let available = await liveCalendars()
    print("Current mapping:\n")
    describe(store.load(), available: available)

case "availability":
    let horizon = args.count > 1 ? Int(args[1]) ?? 14 : 14
    let available = await liveCalendars()
    let (repaired, resolved) = store.load().resolve(against: available)
    store.save(repaired)

    if resolved.hasProblems || !repaired.unmappedTiers.isEmpty {
        print("Mapping problems, so this answer could hide a booking:\n")
        describe(repaired, available: available)
        print("\nFix those first with 'smctl map', then try again.")
        exit(1)
    }

    let cal = Calendar.current
    let start = cal.startOfDay(for: Date())
    let end = cal.date(byAdding: .day, value: horizon, to: start)!
    let source = EventKitEventSource(resolved: resolved)
    let events = try source.events(from: start, to: end)
    let engine = AvailabilityEngine(rules: .default, calendar: cal)
    let days = engine.days(from: start, through: end, events: events)

    print("Availability, next \(horizon) days:\n")
    renderGrid(days)
    renderEmail(days, calendar: cal)

case "audit":
    let redact = args.contains("--redact")
    let horizonArg = args.dropFirst().first(where: { !$0.hasPrefix("--") })
    let window = horizonArg.flatMap(Int.init) ?? 30

    let available = await liveCalendars()
    let (repaired, resolved) = store.load().resolve(against: available)
    store.save(repaired)

    let cal = Calendar.current
    let start = cal.startOfDay(for: Date())
    let end = cal.date(byAdding: .day, value: window, to: start)!
    let events = try EventKitEventSource(resolved: resolved).events(from: start, to: end)

    func shown(_ title: String) -> String {
        guard redact else { return title }
        // Enough to tell rows apart, not enough to read.
        let head = title.prefix(2)
        return "\(head)\u{2026} (\(title.count) chars)"
    }

    let stamp = DateFormatter()
    stamp.locale = Locale(identifier: "en_US_POSIX")
    stamp.dateFormat = "EEE d MMM"

    print("Events over the next \(window) days, as EventKit reports them:\n")
    print("  \("DATE".padded(to: 12))\("TIER".padded(to: 13))\("ALL-DAY".padded(to: 9))\("SHOW AS".padded(to: 10))\("CALENDAR".padded(to: 22))TITLE")
    for e in events.sorted(by: { ($0.start, $0.title) < ($1.start, $1.title) }) {
        print("  \(stamp.string(from: e.start).padded(to: 12))"
            + "\(e.tier.displayName.padded(to: 13))"
            + "\((e.isAllDay ? "yes" : "no").padded(to: 9))"
            + "\(e.busyState.rawValue.padded(to: 10))"
            + "\(e.calendarTitle.padded(to: 22))"
            + shown(e.title))
    }

    // The question this command exists to answer: among the personal all-day
    // events, does Busy/Free actually vary? If every one reports the same
    // thing, it can't separate a wedding from a bin-day reminder.
    let personalAllDay = events.filter { $0.tier == .personal && $0.isAllDay }
    print("\nPersonal all-day events: \(personalAllDay.count)")
    var counts: [EventBusyState: Int] = [:]
    for e in personalAllDay { counts[e.busyState, default: 0] += 1 }
    for state in EventBusyState.allCases where counts[state] != nil {
        print("  \(state.rawValue.padded(to: 14))\(counts[state]!)")
    }

    // The decision turns on these, so show every signal for each one.
    if !personalAllDay.isEmpty {
        print("\n\nPersonal all-day events in detail. These are the ones that")
        print("block today purely for being all-day:\n")
        print("  \("DATE".padded(to: 12))\("DAYS".padded(to: 6))\("REPEATS".padded(to: 9))\("CALENDAR".padded(to: 22))TITLE")
        for e in personalAllDay.sorted(by: { $0.start < $1.start }) {
            let span = e.daySpan(in: cal)
            let dayCount = (cal.dateComponents([.day], from: span.first, to: span.last).day ?? 0) + 1
            print("  \(stamp.string(from: e.start).padded(to: 12))"
                + "\("\(dayCount)".padded(to: 6))"
                + "\((e.isRecurring ? "yes" : "no").padded(to: 9))"
                + "\(e.calendarTitle.padded(to: 22))"
                + shown(e.title))
        }
        let recurring = personalAllDay.filter(\.isRecurring).count
        let multiDay = personalAllDay.filter {
            let s = $0.daySpan(in: cal)
            return s.last > s.first
        }.count
        print("\n  repeating: \(recurring) of \(personalAllDay.count)")
        print("  spanning more than one day: \(multiDay) of \(personalAllDay.count)")
    }

    var byCalendar: [String: Int] = [:]
    for e in personalAllDay { byCalendar[e.calendarTitle, default: 0] += 1 }
    if !byCalendar.isEmpty {
        print("\n  by calendar:")
        for (name, n) in byCalendar.sorted(by: { $0.key < $1.key }) {
            print("    \(name.padded(to: 24))\(n)")
        }
    }

    // Personal events that block through the 4-hour overlap rule rather than
    // by being all-day. These carry on blocking whatever happens to all-day.
    let timedBlockers = events.filter { e in
        e.tier == .personal && !e.isAllDay
            && e.blocksWorkingDay(cal.startOfDay(for: e.start), rules: .default, calendar: cal)
    }
    print("\nPersonal timed events long enough to block on their own: \(timedBlockers.count)")

    print("")
    if personalAllDay.isEmpty {
        print("Nothing to judge. Try a longer window.")
    } else if counts.count > 1 {
        print("Show As varies, so it can separate them on its own.")
    } else if byCalendar.count > 1 {
        print("Show As can't separate them, but the all-day events are spread")
        print("across \(byCalendar.count) calendars, so a per-calendar note-only")
        print("setting would work.")
    } else {
        print("Show As can't separate them and they're all on one calendar,")
        print("so neither signal helps. Making all-day personal events notes")
        print("rather than blocks is the remaining option.")
    }

case "reset":
    store.save(TierMapping())
    print("Mapping cleared.")

default:
    usage()
}
