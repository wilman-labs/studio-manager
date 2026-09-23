import Foundation
import StudioManagerKit

let gridFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "EEE d MMM"
    return f
}()

func renderGrid(_ days: [DayAvailability]) {
    for day in days {
        let stamp = gridFormatter.string(from: day.date)
        print("  \(stamp.padded(to: 12))\(day.gridLabel)")
    }
}

func renderEmail(_ days: [DayAvailability], calendar: Calendar = .current) {
    guard let block = EmailBlock.build(days: days, calendar: calendar) else { return }
    print("\n---------- Copy for email ----------\n")
    print(block)
    print("\n------------------------------------")
}

extension String {
    func padded(to width: Int) -> String {
        count >= width ? self + " " : self + String(repeating: " ", count: width - count)
    }
}

/// A plausible fortnight, built in code. Exercises every rule: a confirmed
/// job, a 1st option, a 2nd option, a short personal event that only leaves a
/// note, a multi-day shoot, and the wedding that starts on a Friday evening.
func sampleEvents(calendar: Calendar, from monday: Date) -> [StudioEvent] {
    func at(_ dayOffset: Int, _ hour: Int) -> Date {
        let day = calendar.date(byAdding: .day, value: dayOffset, to: monday)!
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
    }
    func allDay(_ dayOffset: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: dayOffset, to: monday)!)
    }

    return [
        StudioEvent(title: "Vogue editorial", tier: .confirmed, start: at(0, 9), end: at(0, 18)),
        StudioEvent(title: "Agency hold", tier: .firstOption, start: at(1, 9), end: at(1, 18)),
        StudioEvent(title: "Dentist", tier: .personal, start: at(2, 10), end: at(2, 11)),
        StudioEvent(title: "Catalogue pencil", tier: .secondOption, start: at(3, 9), end: at(3, 18)),
        // Three-day shoot: has to occupy all three days, not just the first.
        StudioEvent(title: "Campaign shoot", tier: .confirmed, start: at(7, 9), end: at(9, 18)),
        // Starts Friday evening, so Friday stays free.
        StudioEvent(title: "Wedding", tier: .personal, start: at(4, 17), end: at(11, 18)),
    ]
}
