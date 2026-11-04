import Foundation
import StudioManagerKit

/// A synthetic diary, used only when SMCP_FAKE_DIARY=1.
///
/// Exists so the whole path (JSON-RPC in, PublicDay out) can be exercised
/// without reading a real calendar. The titles are deliberately the sort of
/// thing that must never escape, so a test can assert the wire output contains
/// none of them. Announced on stderr: an answer from this must never be
/// mistaken for a real one.
enum SyntheticDiary {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["SMCP_FAKE_DIARY"] == "1"
    }

    static func source(calendar: Calendar = .current) -> FakeEventSource {
        let today = calendar.startOfDay(for: Date())
        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: today) ?? today
        }
        func at(_ offset: Int, _ hour: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day(offset)) ?? day(offset)
        }

        return FakeEventSource(events: [
            StudioEvent(title: "Fabrikam editorial", tier: .confirmed, start: at(0, 9), end: at(0, 18)),
            StudioEvent(title: "Contoso hold", tier: .firstOption, start: at(1, 9), end: at(1, 18)),
            StudioEvent(title: "Northwind catalogue", tier: .secondOption, start: at(2, 9), end: at(2, 18)),
            StudioEvent(title: "Alex & Jude Reunion", tier: .personal, start: at(3, 7), end: at(4, 20)),
            StudioEvent(title: "Robins bday", tier: .personal, start: day(5), end: day(5), isAllDay: true),
        ])
    }
}
