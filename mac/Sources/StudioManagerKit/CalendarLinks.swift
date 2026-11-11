import Foundation

/// How the panel opens Calendar.app at an event or a day. Built here as plain
/// AppleScript text, so it can be tested without opening anything.
///
/// AppleScript rather than a link: the undocumented `ical://ekevent/` link
/// opened Calendar.app on an unrelated date and showed nothing. Calendar's
/// scripting dictionary documents `view calendar at` and `show`.
public enum CalendarLinks {

    /// Shows Calendar.app's day view on `date`.
    public static func showDayScript(_ date: Date, calendar: Calendar) -> String {
        script(day: date, calendar: calendar, then: ["view calendar at d"])
    }

    /// Shows `event` on `day`, the row clicked rather than the day it starts:
    /// the day, then `show`, which selects it. If it can't be found the day is
    /// still showing, so a miss leaves you in the right place rather than
    /// nowhere. A repeating event is shown at its series' first occurrence,
    /// which is all `show` can reach. An event that can't be shown gets the
    /// day alone.
    public static func showEventScript(_ event: StudioEvent, on day: Date, calendar: Calendar) -> String {
        guard event.opensInCalendar(calendar: calendar), let link = event.link else { return showDayScript(day, calendar: calendar) }
        return script(day: day, calendar: calendar, then: [
            "view calendar at d",
            "try",
            "    show event id \(quoted(link.externalIdentifier)) of calendar id \(quoted(link.calendarIdentifier))",
            "end try",
        ])
    }

    /// The date is built from numbers, not parsed from text, which AppleScript
    /// would read in the Mac's region format. The day goes to 1 first: in
    /// AppleScript, 31 Oct with its month set to November lands in December.
    /// Noon keeps clear of a clock change. Calendar.app ignores the time when
    /// placing the day view, so it can't be used to scroll to an event.
    private static func script(day date: Date, calendar: Calendar, then steps: [String]) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let body = steps.map { "    " + $0 }.joined(separator: "\n")
        return """
        set d to current date
        set day of d to 1
        set year of d to \(c.year!)
        set month of d to \(c.month!)
        set day of d to \(c.day!)
        set time of d to 12 * hours
        tell application "Calendar"
            activate
            switch view to day view
        \(body)
        end tell
        """
    }

    /// An AppleScript string literal. The IDs come from calendar feeds, which
    /// anyone can publish, so a quote in one must not end the string and run
    /// the rest as script.
    static func quoted(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
