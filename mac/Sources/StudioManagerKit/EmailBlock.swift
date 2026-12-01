import Foundation

/// The paste-into-an-email text.
///
/// Built from the calendar data directly, never by a language model.
public enum EmailBlock {
    public static let notesHeading = "Notes (your reference only):"

    /// `nil` when there are no days, so callers don't paste an empty block.
    public static func build(days: [DayAvailability], calendar: Calendar = .current) -> String? {
        guard !days.isEmpty else { return nil }

        let formatter = DayAvailability.dayFormatter(calendar: calendar)

        // A blank line between weeks. A month of dates in one unbroken run is
        // hard to read in an email, and the breaks line up with how a client
        // thinks about dates anyway.
        func render(_ group: [DayAvailability], _ line: (DayAvailability) -> String) -> String {
            byWeek(group, calendar: calendar)
                .map { week in week.map(line).joined(separator: "\n") }
                .joined(separator: "\n\n")
        }

        var block = render(days) {
            "\($0.clientMarker) \(formatter.string(from: $0.date)): \($0.clientLabel)"
        }

        let withNotes = days.filter { !$0.note.isEmpty }
        if !withNotes.isEmpty {
            block += "\n\n\(notesHeading)\n"
                + render(withNotes) { "\(formatter.string(from: $0.date)): \($0.note)" }
        }
        return block
    }

    /// Groups consecutive days into Monday-start weeks.
    ///
    /// Monday comes from `DateRangePreset.startOfWeek`, which works it out
    /// from the weekday number rather than `Calendar.firstWeekday`. Using the
    /// locale's idea of a week start would put a Sunday at the top of its own
    /// group under some region settings.
    static func byWeek(_ days: [DayAvailability], calendar: Calendar) -> [[DayAvailability]] {
        var weeks: [[DayAvailability]] = []
        var currentMonday: Date?

        for day in days {
            let monday = DateRangePreset.startOfWeek(day.date, calendar: calendar)
            if monday == currentMonday, !weeks.isEmpty {
                weeks[weeks.count - 1].append(day)
            } else {
                weeks.append([day])
                currentMonday = monday
            }
        }
        return weeks
    }

    /// The free days alone, for a reply offering any of them. A 2nd-optioned
    /// day is included: the client already reads it as available, and its
    /// label says it's optioned. `nil` when no day is free.
    public static func freeOnly(days: [DayAvailability], calendar: Calendar = .current) -> String? {
        clientOnly(days: days.filter { $0.kind.isAvailable }, calendar: calendar)
    }

    /// Just the part that goes to the client, with the notes left off.
    public static func clientOnly(days: [DayAvailability], calendar: Calendar = .current) -> String? {
        guard let full = build(days: days, calendar: calendar) else { return nil }
        return full.components(separatedBy: "\n\n\(notesHeading)").first
    }
}
