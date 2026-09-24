import Foundation

/// The ranges the menu bar offers. In the CLI this job was done by parsing
/// "w/c 8th sep" out of a typed question; picking from a list makes that whole
/// layer unnecessary, and it can't misread the question.
public enum DateRangePreset: String, CaseIterable, Identifiable, Sendable {
    case thisWeek
    case nextWeek
    case nextTwoWeeks
    case nextFourWeeks
    case thisMonth
    case nextMonth

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .thisWeek:      return "This week"
        case .nextWeek:      return "Next week"
        case .nextTwoWeeks:  return "Next 2 weeks"
        case .nextFourWeeks: return "Next 4 weeks"
        case .thisMonth:     return "This month"
        case .nextMonth:     return "Next month"
        }
    }

    /// Start and end day, inclusive. The start never runs earlier than today:
    /// availability for a day that's already gone isn't useful, and showing it
    /// invites reading a past "Available" as a future one.
    public func range(from today: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let today = calendar.startOfDay(for: today)

        switch self {
        case .thisWeek:
            let monday = Self.startOfWeek(today, calendar: calendar)
            return (max(today, monday), Self.addDays(6, to: monday, calendar: calendar))

        case .nextWeek:
            let monday = Self.addDays(7, to: Self.startOfWeek(today, calendar: calendar), calendar: calendar)
            return (monday, Self.addDays(6, to: monday, calendar: calendar))

        case .nextTwoWeeks:
            return Self.rollingWeeks(2, from: today, calendar: calendar)

        case .nextFourWeeks:
            return Self.rollingWeeks(4, from: today, calendar: calendar)

        case .thisMonth:
            let first = Self.startOfMonth(today, calendar: calendar)
            return (max(today, first), Self.endOfMonth(first, calendar: calendar))

        case .nextMonth:
            let first = calendar.date(byAdding: .month, value: 1,
                                      to: Self.startOfMonth(today, calendar: calendar)) ?? today
            return (first, Self.endOfMonth(first, calendar: calendar))
        }
    }

    /// `count` whole weeks from today, always ending on a Sunday.
    ///
    /// This week counts as one of them only on a Monday or Tuesday, when
    /// enough working days are still left in it. From Wednesday on there
    /// aren't, so the weeks are added on top of whatever remains of this one.
    /// Shared by the two-week and four-week ranges so they can't drift apart.
    static func rollingWeeks(_ count: Int, from today: Date,
                             calendar: Calendar) -> (start: Date, end: Date) {
        let today = calendar.startOfDay(for: today)
        let monday = startOfWeek(today, calendar: calendar)
        let weekday = calendar.component(.weekday, from: today)  // Sun = 1
        let thisWeekCounts = (weekday == 2 || weekday == 3)      // Mon or Tue
        let weeksAfterThisOne = thisWeekCounts ? count - 1 : count
        return (today, addDays(7 * weeksAfterThisOne + 6, to: monday, calendar: calendar))
    }

    /// Monday of the week containing `day`.
    ///
    /// Computed from the weekday number rather than via `firstWeekday`, which
    /// follows the Mac's region and would silently start the week on Sunday
    /// for some. The working week here is always Monday to Friday.
    static func startOfWeek(_ day: Date, calendar: Calendar) -> Date {
        let weekday = calendar.component(.weekday, from: day)  // Sun = 1
        let daysFromMonday = (weekday + 5) % 7
        return addDays(-daysFromMonday, to: calendar.startOfDay(for: day), calendar: calendar)
    }

    static func addDays(_ n: Int, to day: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: n, to: day) ?? day
    }

    static func startOfMonth(_ day: Date, calendar: Calendar) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: day)) ?? day
    }

    static func endOfMonth(_ firstOfMonth: Date, calendar: Calendar) -> Date {
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: firstOfMonth) ?? firstOfMonth
        return addDays(-1, to: nextMonth, calendar: calendar)
    }
}
