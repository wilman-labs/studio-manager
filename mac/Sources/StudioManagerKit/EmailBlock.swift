import Foundation

/// The paste-into-an-email text.
///
/// Built from the calendar data directly, exactly as the Python version was.
/// It was never the language model's job, which is why it kept working on the
/// days the model didn't.
public enum EmailBlock {
    public static let notesHeading = "Notes (your reference only):"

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

        let lines = days.map { "\(formatter.string(from: $0.date)): \($0.clientLabel)" }
        let notes = days.filter { !$0.note.isEmpty }
            .map { "\(formatter.string(from: $0.date)): \($0.note)" }

        var block = lines.joined(separator: "\n")
        if !notes.isEmpty {
            block += "\n\n\(notesHeading)\n" + notes.joined(separator: "\n")
        }
        return block
    }

    /// Just the part that goes to the client, with the notes left off.
    public static func clientOnly(days: [DayAvailability], calendar: Calendar = .current) -> String? {
        guard let full = build(days: days, calendar: calendar) else { return nil }
        return full.components(separatedBy: "\n\n\(notesHeading)").first
    }
}
