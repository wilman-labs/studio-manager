import SwiftUI
import AppKit
import StudioManagerKit
import StudioManagerUI

// Renders each panel offscreen and checks it has real width and height.
//
// KNOWN LIMIT, read before trusting this: it does NOT reproduce the
// MenuBarExtra collapse that shipped in the first version of the mapping
// screen, where a ScrollView in a window that sizes to fit its content
// rendered its four tier sections at zero height. Both ImageRenderer and
// NSHostingView.fittingSize were tried against that exact broken code and
// both reported a healthy 405pt. Whatever MenuBarExtra proposes to its
// content is not reproducible from here.
//
// So this catches a panel that fails to render, crashes in `body`, or collapses
// under a normal hosting view. It cannot clear a layout for the menu bar. Only
// opening the app does that. `--png <dir>` renders the panels to images, which
// is the way to see crowding, clipping or an overlap.
//
// Nor can it check the panel is one fixed size. That was tried: RootView pins
// width and height, so the outer frame clamps whatever fittingSize reports and
// the assertion came back 340x480 even with a child demanding 900. A check
// that passes on broken input is worse than none, so it was removed. The
// numbers below measure the inner screens, without that frame, so they do
// move when content changes.

@MainActor
func check<V: View>(_ name: String, _ view: V, minHeight: CGFloat) -> Bool {
    // fittingSize rather than ImageRenderer only because it is the closer of
    // the two to a real panel. Neither reproduces MenuBarExtra's own sizing;
    // see the note at the top of this file.
    let host = NSHostingView(rootView: AnyView(view.frame(width: RootView.panelWidth)))
    host.layoutSubtreeIfNeeded()
    let size = host.fittingSize
    let ok = size.height >= minHeight
    print(String(format: "%@  %-26@ %4d x %4d   (needs height >= %d)",
                 ok ? "ok  " : "FAIL", name as NSString,
                 Int(size.width), Int(size.height), Int(minHeight)))
    return ok
}

/// Writes a panel to a PNG so it can be looked at. The size checks below
/// cannot see crowding, clipping or an overlap, and this project has shipped
/// all three.
@MainActor
func writePNG<V: View>(_ view: V, to url: URL, height: CGFloat = RootView.panelHeight) {
    let host = NSHostingView(rootView: AnyView(view))
    host.frame = CGRect(x: 0, y: 0, width: RootView.panelWidth, height: height)
    host.layoutSubtreeIfNeeded()
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
    host.cacheDisplay(in: host.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else { return }
    try? data.write(to: url)
    print("      wrote \(url.lastPathComponent)")
}

@MainActor
func run() -> Int32 {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())

    let calendars = try! FakeCalendarSource.sample.calendars()
    var mapped = TierMapping()
    for (tier, title) in [(CalendarTier.confirmed, "Confirmed Bookings"),
                          (.firstOption, "1st Options"),
                          (.secondOption, "2nd Options"),
                          (.personal, "Personal")] {
        if let ref = calendars.first(where: { $0.title == title }) {
            mapped.assign(ref, to: tier)
        }
    }

    let events = [
        // A link, then a repeating event, which shows as plain text.
        StudioEvent(title: "Fabrikam editorial", tier: .confirmed,
                    start: cal.date(bySettingHour: 9, minute: 0, second: 0, of: today)!,
                    end: cal.date(bySettingHour: 18, minute: 0, second: 0, of: today)!,
                    link: EventLink(externalIdentifier: "fabrikam", calendarIdentifier: "bookings")),
        StudioEvent(title: "Weekly call", tier: .personal,
                    start: cal.date(bySettingHour: 8, minute: 0, second: 0, of: today)!,
                    end: cal.date(bySettingHour: 8, minute: 30, second: 0, of: today)!,
                    link: EventLink(externalIdentifier: "weekly", calendarIdentifier: "diary", isRepeating: true)),
        StudioEvent(title: "Dentist", tier: .personal,
                    start: cal.date(byAdding: .day, value: 1, to: cal.date(bySettingHour: 10, minute: 0, second: 0, of: today)!)!,
                    end: cal.date(byAdding: .day, value: 1, to: cal.date(bySettingHour: 11, minute: 0, second: 0, of: today)!)!),
    ]
    let days = AvailabilityEngine(rules: .default, calendar: cal)
        .days(from: today, through: cal.date(byAdding: .day, value: 13, to: today)!, events: events)

    // --readme <dir> draws the README's pictures from an invented fortnight.
    if let i = CommandLine.arguments.firstIndex(of: "--readme"),
       i + 1 < CommandLine.arguments.count {
        renderReadme(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
        return 0
    }

    // --png <dir> renders the panels instead of measuring them.
    if let i = CommandLine.arguments.firstIndex(of: "--png"),
       i + 1 < CommandLine.arguments.count {
        let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        print("rendering panels:")
        writePNG(RootView().environmentObject(
            AppModel.preview(days: days, calendars: calendars, mapping: mapped)),
                 to: dir.appendingPathComponent("availability.png"))
        writePNG(RootView().environmentObject(
            AppModel.preview(days: days, calendars: calendars, mapping: mapped,
                             copyConfirmation: "Copied: free days")),
                 to: dir.appendingPathComponent("availability-copied.png"))
        writePNG(RootView().environmentObject(
            AppModel.preview(days: days, calendars: calendars, mapping: mapped,
                             copyConfirmation: "No free days to copy", copied: false)),
                 to: dir.appendingPathComponent("availability-nothing-free.png"))
        writePNG(RootView().environmentObject(AppModel.preview(calendars: calendars, showingSettings: true)),
                 to: dir.appendingPathComponent("mapping.png"))
        writePNG(RootView().environmentObject(AppModel.preview(access: .notRequested)),
                 to: dir.appendingPathComponent("permission.png"))
        // A mapped calendar that no longer exists on this Mac.
        writePNG(MappingView()
            .frame(width: RootView.panelWidth, height: RootView.panelHeight)
            .environmentObject(AppModel.preview(
                calendars: calendars.filter { $0.title != "Personal" }, mapping: mapped)),
                 to: dir.appendingPathComponent("mapping-missing.png"))
        // A calendar that came back with a new identifier, matched by name.
        let moved = calendars.map {
            $0.title == "Personal"
                ? CalendarRef(id: "cal-personal-new", title: $0.title, sourceTitle: $0.sourceTitle,
                              isSubscribed: $0.isSubscribed)
                : $0
        }
        writePNG(RootView().environmentObject(
            AppModel.preview(days: days, calendars: moved, mapping: mapped,
                             problems: mapped.resolve(against: moved).result)),
                 to: dir.appendingPathComponent("availability-rematched.png"))
        // The same state from the main panel: warning up, copying off.
        let withoutDiary = calendars.filter { $0.title != "Personal" }
        writePNG(RootView().environmentObject(
            AppModel.preview(days: days, calendars: withoutDiary, mapping: mapped,
                             problems: mapped.resolve(against: withoutDiary).result)),
                 to: dir.appendingPathComponent("availability-missing.png"))
        // A tier empty, which is how a first run opens: no days, copying off.
        var partial = mapped
        partial.unassign(identifier: calendars.first { $0.title == "Personal" }!.id)
        writePNG(RootView().environmentObject(
            AppModel.preview(days: days, calendars: calendars, mapping: partial)),
                 to: dir.appendingPathComponent("availability-unmapped.png"))
        writePNG(RootView().environmentObject(
            AppModel.preview(calendars: calendars, mapping: partial, showingSettings: true)),
                 to: dir.appendingPathComponent("mapping-unmapped.png"))
        // The name field sits below the tiers, out of sight in the panel.
        writePNG(AssistantNameSection().padding(12)
            .frame(width: RootView.panelWidth, height: RootView.panelHeight, alignment: .top)
            .background(Color(nsColor: .windowBackgroundColor))
            .environmentObject(AppModel.preview(calendars: calendars, mapping: mapped)),
                 to: dir.appendingPathComponent("assistant-name.png"))

        // Holds. Settings drawn taller than the panel so the whole scroll
        // content is in one picture; the panel itself scrolls.
        var oneHold = mapped
        oneHold.unassign(identifier: calendars.first { $0.title == "2nd Options" }!.id)
        let tall = { (model: AppModel, name: String) in
            writePNG(MappingView()
                .frame(width: RootView.panelWidth, height: 900)
                .background(Color(nsColor: .windowBackgroundColor))
                .environmentObject(model),
                     to: dir.appendingPathComponent(name), height: 900)
        }
        tall(AppModel.preview(calendars: calendars, mapping: mapped, showingSettings: true),
             "holds-options-both.png")
        tall(AppModel.preview(calendars: calendars, mapping: oneHold, showingSettings: true,
                              holdStyle: .pencils, usesWeaker: false),
             "holds-pencils-one.png")
        tall(AppModel.preview(calendars: calendars, mapping: oneHold, showingSettings: true,
                              holdStyle: .pencils, usesWeaker: true),
             "holds-pencils-weaker-empty.png")
        let pencilled = StudioEvent(
            title: "Contoso hold", tier: .firstOption,
            start: cal.date(byAdding: .day, value: 3, to: cal.date(bySettingHour: 9, minute: 0, second: 0, of: today)!)!,
            end: cal.date(byAdding: .day, value: 3, to: cal.date(bySettingHour: 18, minute: 0, second: 0, of: today)!)!)
        let pencilDays = AvailabilityEngine(rules: .default, calendar: cal,
                                            holds: HoldWording(style: .pencils, usesWeaker: false))
            .days(from: today, through: cal.date(byAdding: .day, value: 13, to: today)!,
                  events: events + [pencilled])
        writePNG(RootView().environmentObject(
            AppModel.preview(days: pencilDays, calendars: calendars, mapping: oneHold,
                             holdStyle: .pencils, usesWeaker: false)),
                 to: dir.appendingPathComponent("availability-pencils.png"))
        return 0
    }

    var ok = true
    // An empty mapping is the state a new user lands in: four tier sections,
    // each with its explanation and a chooser.
    ok = check("MappingView empty",
               MappingView().environmentObject(AppModel.preview(calendars: calendars)),
               minHeight: 260) && ok
    ok = check("MappingView filled",
               MappingView().environmentObject(AppModel.preview(calendars: calendars, mapping: mapped)),
               minHeight: 300) && ok
    ok = check("AvailabilityView",
               AvailabilityView().environmentObject(
                    AppModel.preview(days: days, calendars: calendars, mapping: mapped)),
               minHeight: 260) && ok
    ok = check("AvailabilityView empty",
               AvailabilityView().environmentObject(AppModel.preview(calendars: calendars, mapping: mapped)),
               minHeight: 180) && ok
    // The inner screens, not RootView, whose fixed frame would report 480
    // whatever was inside it.
    ok = check("PermissionView",
               PermissionView().environmentObject(AppModel.preview(access: .notRequested)),
               minHeight: 100) && ok
    ok = check("AccessProblemView",
               AccessProblemView().environmentObject(AppModel.preview(access: .denied)),
               minHeight: 100) && ok
    return ok ? 0 : 1
}

let status = MainActor.assumeIsolated { run() }
exit(status)
