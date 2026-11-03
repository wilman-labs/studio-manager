import Foundation

/// The paste-into-an-email text.
///
/// Built from the calendar data directly, exactly as the Python version was.
/// It was never the language model's job, which is why it kept working on the
/// days the model didn't.
public enum EmailBlock {
    public static let notesHeading = "Notes (your reference only):"

    /// Every marker the client list can carry, for stripping in tests.
    public static let markers = ["\u{1F7E2}", "\u{1F7E1}", "\u{1F7E0}", "\u{1F534}"]

    /// `nil` when there are no days, so callers don't paste an empty block.
    public static func build(days: [DayAvailability], calendar: Calendar = .current) -> String? {
        guard !days.isEmpty else { return nil }

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        // Fixed locale: this is a format, not something to localise. It also
        // keeps the output identical whatever the Mac's region is set to.
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE d MMM"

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

    /// Just the part that goes to the client, with the notes left off.
    public static func clientOnly(days: [DayAvailability], calendar: Calendar = .current) -> String? {
        guard let full = build(days: days, calendar: calendar) else { return nil }
        return full.components(separatedBy: "\n\n\(notesHeading)").first
    }
}
