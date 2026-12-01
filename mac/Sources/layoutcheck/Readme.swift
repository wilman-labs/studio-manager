import AppKit
import SwiftUI
import StudioManagerKit
import StudioManagerUI

// `--readme <dir>` draws the pictures in the README from an invented
// fortnight, so they show every status and nothing from a real diary. The
// dates are fixed, so running it again gives the same pictures.

@MainActor
func renderReadme(to dir: URL) {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .current
    cal.locale = Locale(identifier: "en_GB")
    let monday = cal.date(from: DateComponents(year: 2027, month: 3, day: 8))!
    precondition(cal.component(.weekday, from: monday) == 2, "the fortnight must start on a Monday")

    // Working day n of the fortnight, at a given hour.
    func at(_ n: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let weekdayOffset = n + (n / 5) * 2
        let day = cal.date(byAdding: .day, value: weekdayOffset, to: monday)!
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }
    func allDay(_ n: Int, days: Int) -> (Date, Date) {
        let start = cal.startOfDay(for: at(n, 12))
        return (start, cal.date(byAdding: .day, value: days, to: start)!)
    }
    let link = { (id: String) in EventLink(externalIdentifier: id, calendarIdentifier: "readme") }
    let trip = allDay(6, days: 2)

    let events = [
        StudioEvent(title: "Fabrikam editorial", tier: .confirmed, start: at(0, 8), end: at(0, 18), link: link("a")),
        StudioEvent(title: "Contoso lookbook", tier: .firstOption, start: at(1, 9), end: at(1, 17), link: link("b")),
        StudioEvent(title: "Northwind campaign", tier: .secondOption, start: at(2, 9), end: at(2, 18), link: link("c")),
        StudioEvent(title: "Dentist", tier: .personal, start: at(3, 10), end: at(3, 11), link: link("d")),
        StudioEvent(title: "Weekly call", tier: .personal, start: at(5, 8, 30), end: at(5, 9),
                    link: EventLink(externalIdentifier: "e", calendarIdentifier: "readme", isRepeating: true)),
        StudioEvent(title: "Lisbon trip", tier: .personal, start: trip.0, end: trip.1, isAllDay: true, link: link("f")),
        StudioEvent(title: "Tailwind product shoot", tier: .confirmed, start: at(8, 9), end: at(8, 17), link: link("g")),
        StudioEvent(title: "Northwind campaign", tier: .secondOption, start: at(8, 9), end: at(8, 17), link: link("h")),
        StudioEvent(title: "Adventure Works hold", tier: .firstOption, start: at(9, 9), end: at(9, 18), link: link("i")),
    ]
    let days = AvailabilityEngine(rules: .default, calendar: cal)
        .days(from: monday, through: cal.date(byAdding: .day, value: 11, to: monday)!, events: events)

    let calendars = try! FakeCalendarSource.sample.calendars()
    var mapping = TierMapping()
    for (tier, title) in [(CalendarTier.confirmed, "Confirmed Bookings"),
                          (.firstOption, "1st Options"),
                          (.secondOption, "2nd Options"),
                          (.personal, "Personal")] {
        if let ref = calendars.first(where: { $0.title == title }) { mapping.assign(ref, to: tier) }
    }
    let model = { (settings: Bool) in
        AppModel.preview(days: days, calendars: calendars, mapping: mapping, showingSettings: settings)
    }

    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    print("rendering README pictures:")
    writeReadmePNG(MappingView()
                    .frame(width: RootView.panelWidth, height: 640, alignment: .top)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environmentObject(model(true)),
                   size: CGSize(width: RootView.panelWidth, height: 640),
                   to: dir.appendingPathComponent("settings.png"))
    writeReadmePNG(MenuBarMockup(model: model(false)),
                   size: MenuBarMockup.size,
                   to: dir.appendingPathComponent("menubar.png"))

    if let email = EmailBlock.build(days: days, calendar: cal) {
        try? email.write(to: dir.appendingPathComponent("email.txt"), atomically: true, encoding: .utf8)
        print("      wrote email.txt")
    }
}

/// Always light, so the README doesn't depend on the Mac that drew it.
@MainActor
private func writeReadmePNG<V: View>(_ view: V, size: CGSize, to url: URL) {
    let host = NSHostingView(rootView: AnyView(view))
    host.appearance = NSAppearance(named: .aqua)
    host.frame = CGRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
    host.cacheDisplay(in: host.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else { return }
    try? data.write(to: url)
    print("      wrote \(url.lastPathComponent)")
}

/// The panel hanging from a menu bar on a plain desktop. Drawn, not
/// captured, so no real desktop or menu bar item ends up in the picture.
private struct MenuBarMockup: View {
    static let size = CGSize(width: 760, height: 580)
    static let iconX: CGFloat = 520
    let model: AppModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.29, green: 0.36, blue: 0.55),
                                    Color(red: 0.80, green: 0.56, blue: 0.52)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            menuBar

            RootView()
                .environmentObject(model)
                .frame(width: RootView.panelWidth, height: RootView.panelHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                .offset(x: Self.iconX - RootView.panelWidth / 2, y: 24 + 6)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var menuBar: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white.opacity(0.55)).frame(height: 24)
            HStack(spacing: 18) {
                Image(systemName: "apple.logo")
                Text("Finder").fontWeight(.semibold)
                Text("File")
                Text("Edit")
                Text("View")
            }
            .font(.system(size: 13))
            .frame(height: 24)
            .padding(.leading, 18)

            Image(systemName: "camera.aperture")
                .font(.system(size: 14))
                .frame(width: 30, height: 20)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.12)))
                .position(x: Self.iconX, y: 12)

            HStack(spacing: 16) {
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text("Mon 8 Mar  09:41")
            }
            .font(.system(size: 13))
            .frame(height: 24)
            .position(x: Self.iconX + 140, y: 12)
        }
        .foregroundStyle(.black.opacity(0.85))
        .frame(width: Self.size.width, height: 24, alignment: .topLeading)
    }
}
