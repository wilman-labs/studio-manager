import EventKit
import XCTest
import StudioManagerKit
@testable import StudioManagerUI

/// AppModel against fake calendars. Nothing here reads a real calendar or the
/// real mapping.
@MainActor
final class AppModelTests: XCTestCase {

    /// A calendar list that can change while the model is running.
    private final class ChangingCalendars: CalendarSource {
        var refs: [CalendarRef]
        var error: Error?
        init(_ refs: [CalendarRef]) { self.refs = refs }
        func calendars() throws -> [CalendarRef] {
            if let error { throw error }
            return refs
        }
    }

    private let bookings = CalendarRef(id: "c", title: "Bookings", sourceTitle: "iCloud", isSubscribed: true)
    private let first = CalendarRef(id: "1", title: "First", sourceTitle: "iCloud", isSubscribed: true)
    private let second = CalendarRef(id: "2", title: "Second", sourceTitle: "iCloud", isSubscribed: true)
    private let diary = CalendarRef(id: "p", title: "Diary", sourceTitle: "iCloud", isSubscribed: false)

    private var suiteName = ""

    override func setUp() async throws {
        suiteName = "test-\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    private func model(calendars: ChangingCalendars) throws -> AppModel {
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        var mapping = TierMapping()
        mapping.assign(bookings, to: .confirmed)
        mapping.assign(first, to: .firstOption)
        mapping.assign(second, to: .secondOption)
        mapping.assign(diary, to: .personal)
        store.save(mapping)
        return AppModel(store: EKEventStore(),
                        mappingStore: store,
                        calendarSource: calendars,
                        makeEventSource: { _ in FakeEventSource(events: []) },
                        access: .granted)
    }

    private var all: [CalendarRef] { [bookings, first, second, diary] }

    /// A clock that can be moved on, starting Wed 4 Nov 2026 at 10:00 local.
    private final class Clock {
        var date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: 10))!
        func advance(days: Int) { date = Calendar.current.date(byAdding: .day, value: days, to: date)! }
    }

    private func model(clock: Clock) throws -> AppModel {
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        var mapping = TierMapping()
        for (ref, tier) in [(bookings, CalendarTier.confirmed), (first, .firstOption),
                            (second, .secondOption), (diary, .personal)] {
            mapping.assign(ref, to: tier)
        }
        store.save(mapping)
        return AppModel(store: EKEventStore(), mappingStore: store,
                        calendarSource: ChangingCalendars(all),
                        makeEventSource: { _ in FakeEventSource(events: []) },
                        access: .granted, now: { clock.date })
    }

    private func firstDay(_ model: AppModel) -> Int? {
        model.days.first.map { Calendar.current.component(.day, from: $0.date) }
    }

    /// The change notification arrives on the main queue and then hops to the
    /// main actor, so give it a moment rather than assuming it has landed.
    private func waitUntil(_ condition: () -> Bool,
                           file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(condition(), "never happened", file: file, line: line)
    }

    // MARK: - A calendar disappearing while the app runs

    func testACalendarRemovedWhileRunningIsReportedWhenTheStoreChanges() async throws {
        let calendars = ChangingCalendars(all)
        let model = try model(calendars: calendars)
        model.refresh()
        XCTAssertEqual(model.problems?.missing.count, 0)

        calendars.refs = [bookings, first, second]
        NotificationCenter.default.post(name: .EKEventStoreChanged, object: model.store)

        try await waitUntil { model.problems?.missing.map(\.title) == ["Diary"] }
    }

    func testChangingTheRangeNoticesARemovedCalendarToo() throws {
        let calendars = ChangingCalendars(all)
        let model = try model(calendars: calendars)
        model.refresh()

        calendars.refs = [bookings, first, second]
        model.preset = .nextWeek

        XCTAssertEqual(model.problems?.missing.map(\.title), ["Diary"])
    }

    func testACalendarComingBackClearsTheProblem() throws {
        let calendars = ChangingCalendars([bookings, first, second])
        let model = try model(calendars: calendars)
        model.refresh()
        XCTAssertEqual(model.problems?.missing.count, 1)

        calendars.refs = all
        model.refresh()

        XCTAssertEqual(model.problems?.missing.count, 0)
    }

    func testANewCalendarBecomesOfferedWithoutARestart() throws {
        let calendars = ChangingCalendars(all)
        let model = try model(calendars: calendars)
        model.refresh()

        let added = CalendarRef(id: "n", title: "New", sourceTitle: "iCloud", isSubscribed: true)
        calendars.refs = all + [added]
        model.refresh()

        XCTAssertTrue(model.calendars.contains(added))
    }

    // MARK: - Left running overnight

    func testTheDayChangingMovesThePanelOn() async throws {
        let clock = Clock()
        let model = try model(clock: clock)
        model.refresh()
        XCTAssertEqual(firstDay(model), 4)

        clock.advance(days: 1)
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)

        try await waitUntil { self.firstDay(model) == 5 }
    }

    func testWakingFromSleepMovesThePanelOn() async throws {
        let clock = Clock()
        let model = try model(clock: clock)
        model.refresh()

        clock.advance(days: 1)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)

        try await waitUntil { self.firstDay(model) == 5 }
    }

    func testAStaleReadIsRefreshedAtTheMomentOfCopying() throws {
        // The last line of defence: no notification has fired, and this is the
        // text about to reach a client.
        let clock = Clock()
        let model = try model(clock: clock)
        model.refresh()

        clock.advance(days: 1)
        XCTAssertEqual(firstDay(model), 4, "nothing has told it yet")

        let client = try XCTUnwrap(model.freshClientList())
        XCTAssertTrue(client.contains("Thu 5 Nov"), client)
        XCTAssertFalse(client.contains("Wed 4 Nov"), client)
    }

    func testCopyingWithNotesIsRefreshedToo() throws {
        let clock = Clock()
        let model = try model(clock: clock)
        model.refresh()

        clock.advance(days: 1)
        let text = try XCTUnwrap(model.freshListWithNotes())
        XCTAssertFalse(text.contains("Wed 4 Nov"), text)
    }

    func testAReadFromTodayIsNotRepeated() throws {
        let clock = Clock()
        let calendars = ChangingCalendars(all)
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        let model = AppModel(store: EKEventStore(), mappingStore: store,
                             calendarSource: calendars,
                             makeEventSource: { _ in FakeEventSource(events: []) },
                             access: .granted, now: { clock.date })
        model.refresh()

        calendars.refs = []
        model.refreshIfStale()
        XCTAssertEqual(model.calendars.count, 4, "same day, so it should not have re-read")

        clock.advance(days: 1)
        model.refreshIfStale()
        XCTAssertEqual(model.calendars.count, 0, "a new day, so it should have")
    }

    func testTheFirstReadIsNeverSkipped() throws {
        let model = try model(clock: Clock())
        XCTAssertNil(model.lastRefreshedText)
        model.refreshIfStale()
        XCTAssertFalse(model.days.isEmpty)
    }

    func testTheUpdatedTimeSaysItsDateOnceItIsNotToday() throws {
        let clock = Clock()
        let model = try model(clock: clock)
        model.refresh()
        XCTAssertFalse(try XCTUnwrap(model.lastRefreshedText).contains("Nov"), "today needs no date")

        clock.advance(days: 1)
        XCTAssertTrue(try XCTUnwrap(model.lastRefreshedText).hasPrefix("Wed 4 Nov, "),
                      "a time alone would read as today")
    }

    // MARK: - The name the MCP server uses

    func testTheNameIsSavedForTheServer() throws {
        let model = try model(calendars: ChangingCalendars(all))
        model.ownerName = "Pat Example"
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        XCTAssertEqual(store.loadOwnerName(), "Pat Example")
    }

    func testTheNameIsLoadedAtLaunch() throws {
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        store.saveOwnerName("Pat Example")
        XCTAssertEqual(try model(calendars: ChangingCalendars(all)).ownerName, "Pat Example")
    }

    // MARK: - A tier with no calendar

    private func modelWithNothingMapped() throws -> AppModel {
        AppModel(store: EKEventStore(),
                 mappingStore: TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName))),
                 calendarSource: ChangingCalendars(all),
                 makeEventSource: { _ in FakeEventSource(events: []) },
                 access: .granted)
    }

    func testAnEmptyTierStillOpensOnTheMainPanel() throws {
        // Settings is only ever reached from there, which is what makes Back
        // the right word for its button.
        let model = try modelWithNothingMapped()
        model.refresh()
        XCTAssertFalse(model.showingSettings)
    }

    func testEmptyingATierInSettingsStaysInSettings() throws {
        let model = try model(calendars: ChangingCalendars(all))
        model.showingSettings = true
        model.unassign(identifier: diary.id)
        XCTAssertTrue(model.showingSettings)
    }

    func testAnEmptyTierShowsNoDaysAndCopiesNothing() throws {
        // These days would read as free with nothing behind them.
        let model = try model(calendars: ChangingCalendars(all))
        model.unassign(identifier: bookings.id)

        XCTAssertFalse(model.days.isEmpty, "the read still happened, so hiding is what's under test")
        XCTAssertTrue(model.daysToShow.isEmpty)
        XCTAssertFalse(model.canCopy)
        XCTAssertNil(model.clientListText)
        XCTAssertNil(model.listWithNotesText)
    }

    func testTheEmptyPanelNamesTheTiers() throws {
        let model = try model(calendars: ChangingCalendars(all))
        model.unassign(identifier: bookings.id)
        model.unassign(identifier: diary.id)

        XCTAssertTrue(model.emptyMessage.contains("Confirmed"))
        XCTAssertTrue(model.emptyMessage.contains("Personal"))
        XCTAssertFalse(model.emptyMessage.contains("1st option"))
    }

    func testDaysComeBackOnceEveryTierHasACalendar() throws {
        let model = try model(calendars: ChangingCalendars(all))
        model.unassign(identifier: diary.id)
        XCTAssertTrue(model.daysToShow.isEmpty)

        model.assign(diary, to: .personal)
        XCTAssertFalse(model.daysToShow.isEmpty)
        XCTAssertEqual(model.emptyMessage, "Nothing in this range.")
        XCTAssertTrue(model.canCopy)
    }

    // MARK: - Copying with part of the diary unreadable

    func testBothCopiesWorkWhenEverythingIsMapped() throws {
        let model = try model(calendars: ChangingCalendars(all))
        model.refresh()

        XCTAssertTrue(model.canCopy)
        XCTAssertNotNil(model.clientListText)
        XCTAssertNotNil(model.listWithNotesText)
    }

    func testNeitherCopyWorksWithAMappedCalendarMissing() throws {
        // Its days read as free, so this text could offer a client a booked day.
        let model = try model(calendars: ChangingCalendars([bookings, first, second]))
        model.refresh()

        XCTAssertFalse(model.days.isEmpty, "the panel still shows the days, under a warning")
        XCTAssertFalse(model.canCopy)
        XCTAssertNil(model.clientListText)
        XCTAssertNil(model.listWithNotesText)
        XCTAssertNil(model.freeDaysText)
    }

    func testCopyingComesBackWithTheCalendar() throws {
        let calendars = ChangingCalendars([bookings, first, second])
        let model = try model(calendars: calendars)
        model.refresh()
        XCTAssertNil(model.clientListText)

        calendars.refs = all
        model.refresh()

        XCTAssertNotNil(model.clientListText)
    }

    func testCopyingComesBackWhenTheMissingCalendarIsRemoved() throws {
        // The way out when a calendar has gone for good: replace it. Personal
        // stays mapped through a second calendar, so the tier isn't left empty.
        let family = CalendarRef(id: "f", title: "Family", sourceTitle: "iCloud", isSubscribed: false)
        let calendars = ChangingCalendars(all + [family])
        let model = try model(calendars: calendars)
        model.assign(family, to: .personal)

        calendars.refs = [bookings, first, second, family]
        model.refresh()
        XCTAssertNil(model.clientListText)

        model.unassign(identifier: diary.id)

        XCTAssertNotNil(model.clientListText)
    }

    func testAHealedCalendarDoesNotStopCopying() throws {
        // Same name, new identifier: the right calendar is still being read.
        let moved = CalendarRef(id: "p2", title: "Diary", sourceTitle: "iCloud", isSubscribed: false)
        let model = try model(calendars: ChangingCalendars([bookings, first, second, moved]))
        model.refresh()

        XCTAssertEqual(model.problems?.healed.count, 1)
        XCTAssertNotNil(model.clientListText)
    }

    func testARematchStaysVisibleAcrossRefreshesUntilConfirmed() throws {
        let moved = CalendarRef(id: "p2", title: "Diary", sourceTitle: "iCloud", isSubscribed: false)
        let model = try model(calendars: ChangingCalendars([bookings, first, second, moved]))
        model.refresh()
        model.refresh()
        XCTAssertEqual(model.problems?.healed.map(\.title), ["Diary"], "must not vanish on the next refresh")

        model.confirmRematched()

        XCTAssertEqual(model.problems?.healed.count, 0)
    }

    // MARK: - The calendar list being unreadable

    func testAnUnreadableCalendarListAnswersNothingRatherThanSomethingWrong() throws {
        let calendars = ChangingCalendars(all)
        let model = try model(calendars: calendars)
        model.refresh()
        XCTAssertFalse(model.days.isEmpty)

        calendars.error = CalendarAccessError.denied
        model.refresh()

        XCTAssertTrue(model.days.isEmpty, "no calendars must not read as a free diary")
        XCTAssertEqual(model.errorText, CalendarAccessError.denied.localizedDescription)
    }

    // MARK: - Hold wording

    private func model(mapping tiers: [(CalendarRef, CalendarTier)], events: [StudioEvent] = [],
                       configure: (TierMappingStore) -> Void = { _ in }) throws -> AppModel {
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        var mapping = TierMapping()
        for (ref, tier) in tiers { mapping.assign(ref, to: tier) }
        store.save(mapping)
        configure(store)
        let model = AppModel(store: EKEventStore(), mappingStore: store,
                             calendarSource: ChangingCalendars(all),
                             makeEventSource: { _ in FakeEventSource(events: events) },
                             access: .granted, now: { Clock().date })
        model.refresh()
        return model
    }

    private var withoutWeaker: [(CalendarRef, CalendarTier)] {
        [(bookings, .confirmed), (first, .firstOption), (diary, .personal)]
    }

    func testOneKindOfHoldIsACompleteSetup() throws {
        let model = try model(mapping: withoutWeaker)
        XCTAssertFalse(model.holds.usesWeaker, "off unless asked for")
        XCTAssertEqual(model.unmappedTiers, [])
        XCTAssertFalse(model.daysToShow.isEmpty)
        XCTAssertTrue(model.canCopy)
    }

    func testTickingTheWeakerHoldMakesItRequired() throws {
        let model = try model(mapping: withoutWeaker)
        model.setUsesWeaker(true)
        XCTAssertEqual(model.unmappedTiers, [.secondOption])
        XCTAssertFalse(model.canCopy)

        model.setUsesWeaker(false)
        XCTAssertEqual(model.unmappedTiers, [])
    }

    func testTheWeakerHoldCannotBeTurnedOffWhileItHasACalendar() throws {
        let model = try model(mapping: withoutWeaker + [(second, .secondOption)])
        model.setUsesWeaker(false)
        XCTAssertTrue(model.holds.usesWeaker)
        XCTAssertEqual(model.mapping[.secondOption].map(\.identifier), ["2"])

        // Nor may the refusal be only skin deep: had "off" been saved, removing
        // the calendar would now drop the tier without a warning.
        model.unassign(identifier: second.id)
        XCTAssertEqual(model.unmappedTiers, [.secondOption])
    }

    func testAnExistingWeakerCalendarStaysRequiredOnceRemoved() throws {
        // A mapping saved before the setting existed: a 2nd option calendar and
        // no flag. Removing that calendar must leave the tier flagged empty,
        // not switch 2nd options off without a word.
        let model = try model(mapping: withoutWeaker + [(second, .secondOption)]) {
            $0.saveUsesWeakerHold(false)
            UserDefaults(suiteName: self.suiteName)?.removeObject(forKey: TierMappingStore.usesWeakerHoldKey)
        }
        model.unassign(identifier: second.id)
        XCTAssertEqual(model.unmappedTiers, [.secondOption])
        XCTAssertFalse(model.canCopy)
    }

    func testPencilsReachThePanelAndTheCopy() throws {
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 9))!
        let held = StudioEvent(title: "Contoso hold", tier: .firstOption,
                               start: day, end: day.addingTimeInterval(9 * 3600))
        let model = try model(mapping: withoutWeaker, events: [held]) { $0.saveHoldStyle(.pencils) }
        XCTAssertEqual(model.holdStyle, .pencils)

        let row = try XCTUnwrap(model.daysToShow.first { $0.kind == .firstOption })
        XCTAssertEqual(row.shortLabel, "Unavailable (pencilled)")
        XCTAssertTrue(try XCTUnwrap(model.clientListText).contains("Unavailable (pencilled)"))

        model.holdStyle = .options
        XCTAssertTrue(try XCTUnwrap(model.clientListText).contains("Unavailable (optioned)"),
                      "switching re-reads, so the copy can't be in the old words")
    }

    // MARK: - Opening Calendar.app

    private final class RecordingOpener: CalendarOpening {
        var scripts: [String] = []
        var activated = 0
        var scriptsWork = true
        func run(appleScript: String) -> Bool { scripts.append(appleScript); return scriptsWork }
        func activateCalendar() { activated += 1 }
    }

    private func model(opener: RecordingOpener) throws -> AppModel {
        AppModel(store: EKEventStore(),
                 mappingStore: TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName))),
                 calendarSource: ChangingCalendars(all),
                 makeEventSource: { _ in FakeEventSource(events: []) },
                 access: .granted, opener: opener)
    }

    private let thursday = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 5))!
    private let friday = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 6))!

    func testClickingAnEventShowsItOnTheDayClicked() throws {
        let opener = RecordingOpener()
        let link = EventLink(externalIdentifier: "uid-1", calendarIdentifier: "cal-1")
        let twoDays = StudioEvent(title: "Contoso hold", tier: .firstOption, start: thursday,
                                  end: Calendar.current.date(byAdding: .day, value: 2, to: thursday)!, link: link)
        try model(opener: opener).open(twoDays, listedOn: friday)
        XCTAssertEqual(opener.scripts, [CalendarLinks.showEventScript(twoDays, on: friday, calendar: .current)])
        XCTAssertTrue(opener.scripts[0].contains("set day of d to 6"), "the row clicked, not the day the event starts")
    }

    func testAnEventWithNoLinkOpensTheDayItWasClickedOn() throws {
        let opener = RecordingOpener()
        let event = StudioEvent(title: "Trip", tier: .personal, start: thursday, end: friday)
        try model(opener: opener).open(event, listedOn: friday)
        XCTAssertEqual(opener.scripts, [CalendarLinks.showDayScript(friday, calendar: .current)])
    }

    func testARefusedScriptStillOpensCalendar() throws {
        for open in [{ (m: AppModel) in m.openDay(self.thursday) },
                     { (m: AppModel) in m.open(StudioEvent(title: "x", tier: .personal, start: self.thursday,
                                                            end: self.friday,
                                                            link: EventLink(externalIdentifier: "u", calendarIdentifier: "c")),
                                                listedOn: self.thursday) }] {
            let refused = RecordingOpener()
            refused.scriptsWork = false
            open(try model(opener: refused))
            XCTAssertEqual(refused.activated, 1, "permission refused must not mean nothing happens")

            let allowed = RecordingOpener()
            open(try model(opener: allowed))
            XCTAssertEqual(allowed.activated, 0)
        }
    }

    func testOnlyEventsCalendarCanShowAreLinks() {
        let oneOff = EventLink(externalIdentifier: "u1", calendarIdentifier: "c")
        let repeating = EventLink(externalIdentifier: "u2", calendarIdentifier: "c", isRepeating: true,
                                  seriesStart: Calendar.current.date(byAdding: .year, value: -2, to: thursday)!)
        let events = [("Shoot", oneOff), ("Weekly", repeating), ("Unlinked", nil)].map {
            StudioEvent(title: $0.0, tier: .personal, start: thursday, end: friday, link: $0.1)
        }
        let day = DayAvailability(date: thursday, kind: .available, events: events)
        let note = DayRow.linkedNote(for: day)
        XCTAssertEqual(String(note.characters), day.note, "linking doesn't change the words")
        let linked = note.runs.compactMap { run in run.link.map { _ in String(note[run.range].characters) } }
        XCTAssertEqual(linked, ["Personal: Shoot"])
    }

    func testANoteLinkFindsItsEvent() {
        let events = ["Fabrikam editorial", "Dentist"].map {
            StudioEvent(title: $0, tier: .personal, start: thursday, end: friday)
        }
        let day = DayAvailability(date: thursday, kind: .available, events: events)
        XCTAssertEqual(DayRow.event(for: URL(string: "studiomanager://event/1")!, in: day)?.title, "Dentist")
        XCTAssertNil(DayRow.event(for: URL(string: "studiomanager://event/2")!, in: day))
        XCTAssertNil(DayRow.event(for: URL(string: "https://event/1")!, in: day),
                     "a real link in a title isn't taken for one of ours")
    }

    // MARK: - The three copy buttons

    private final class Clipboard {
        var pasted: [String] = []
    }

    /// A model on the test clock with every working day from Wed 4 Nov booked
    /// except the ones listed, and a clipboard that records instead of
    /// touching the real one.
    private func copyModel(clock: Clock, clipboard: Clipboard, freeDays: Set<Int>) throws -> AppModel {
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        var mapping = TierMapping()
        for (ref, tier) in [(bookings, CalendarTier.confirmed), (first, .firstOption),
                            (second, .secondOption), (diary, .personal)] {
            mapping.assign(ref, to: tier)
        }
        store.save(mapping)
        let cal = Calendar.current
        let booked = (4...30).filter { !freeDays.contains($0) }.map { day in
            StudioEvent(title: "Fabrikam editorial", tier: .confirmed,
                        start: cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 9))!,
                        end: cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 18))!)
        }
        return AppModel(store: EKEventStore(), mappingStore: store,
                        calendarSource: ChangingCalendars(all),
                        makeEventSource: { _ in FakeEventSource(events: booked) },
                        access: .granted, now: { clock.date },
                        clipboard: { clipboard.pasted.append($0) })
    }

    func testFreeDaysCopiesOnlyTheFreeDaysAndSaysSo() throws {
        let clipboard = Clipboard()
        let model = try copyModel(clock: Clock(), clipboard: clipboard, freeDays: [5, 10])
        model.refresh()

        model.copyFreeDays()
        XCTAssertEqual(clipboard.pasted.count, 1)
        let text = try XCTUnwrap(clipboard.pasted.first)
        XCTAssertEqual(text.components(separatedBy: "\n").filter { !$0.isEmpty }.count, 2, text)
        XCTAssertTrue(text.contains("Thu 5 Nov"), text)
        XCTAssertTrue(text.contains("Tue 10 Nov"), text)
        XCTAssertFalse(text.contains("Unavailable"), text)
        XCTAssertFalse(text.contains("Fabrikam"), text)
        XCTAssertEqual(model.copyConfirmation, .init(text: "Copied: free days", copied: true))
    }

    func testEachButtonCopiesItsOwnTextAndNamesIt() throws {
        let clipboard = Clipboard()
        let model = try copyModel(clock: Clock(), clipboard: clipboard, freeDays: [5])
        model.refresh()

        model.copyClientList()
        XCTAssertEqual(clipboard.pasted.last, model.clientListText)
        XCTAssertEqual(model.copyConfirmation, .init(text: "Copied: all days", copied: true))

        model.copyWithNotes()
        XCTAssertEqual(clipboard.pasted.last, model.listWithNotesText)
        XCTAssertEqual(model.copyConfirmation, .init(text: "Copied: all days and notes", copied: true))

        model.copyFreeDays()
        XCTAssertEqual(clipboard.pasted.last, model.freeDaysText)
        XCTAssertEqual(clipboard.pasted.count, 3)
    }

    func testNoFreeDaysLeavesTheClipboardAloneAndSaysSo() throws {
        let clipboard = Clipboard()
        let model = try copyModel(clock: Clock(), clipboard: clipboard, freeDays: [])
        model.refresh()

        model.copyFreeDays()
        XCTAssertTrue(clipboard.pasted.isEmpty, "an empty copy would wipe what was there")
        XCTAssertEqual(model.copyConfirmation, .init(text: "No free days to copy", copied: false),
                       "nothing copied must not look like a success")
    }

    func testFreeDaysAreRefreshedAtTheMomentOfCopying() throws {
        let clock = Clock()
        let clipboard = Clipboard()
        let model = try copyModel(clock: clock, clipboard: clipboard, freeDays: [4, 5])
        model.refresh()

        clock.advance(days: 1)
        model.copyFreeDays()
        let text = try XCTUnwrap(clipboard.pasted.first)
        XCTAssertFalse(text.contains("Wed 4 Nov"), "yesterday went out: \(text)")
        XCTAssertTrue(text.contains("Thu 5 Nov"), text)
    }

    func testTheConfirmationGoesAway() async throws {
        let model = try copyModel(clock: Clock(), clipboard: Clipboard(), freeDays: [5])
        model.refresh()
        model.copyFreeDays()
        XCTAssertNotNil(model.copyConfirmation)
        for _ in 0..<40 where model.copyConfirmation != nil {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertNil(model.copyConfirmation)
    }

    // MARK: - Open at login

    /// Stands in for System Settings' Login Items.
    private final class FakeLoginItem: LoginItem {
        var status: LoginItemStatus = .off
        /// What registering leads to: on, or waiting for approval.
        var onRegister: LoginItemStatus = .on
        var failure: Error?
        var calls: [String] = []
        func register() throws {
            calls.append("register")
            if let failure { throw failure }
            status = onRegister
        }
        func unregister() throws {
            calls.append("unregister")
            if let failure { throw failure }
            status = .off
        }
        func openSettings() { calls.append("settings") }
    }

    private struct Refused: LocalizedError {
        var errorDescription: String? { "Operation not permitted" }
    }

    private func model(loginItem: FakeLoginItem) throws -> AppModel {
        AppModel(store: EKEventStore(),
                 mappingStore: TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName))),
                 calendarSource: ChangingCalendars(all),
                 makeEventSource: { _ in FakeEventSource(events: []) },
                 access: .granted,
                 loginItem: loginItem)
    }

    func testOpenAtLoginStartsAsTheSystemHasIt() throws {
        let item = FakeLoginItem()
        item.status = .on
        XCTAssertEqual(try model(loginItem: item).opensAtLogin, .on)
    }

    func testTurningItOnAndOffChangesLoginItems() throws {
        let item = FakeLoginItem()
        let model = try model(loginItem: item)

        model.setOpensAtLogin(true)
        XCTAssertEqual(item.calls, ["register"])
        XCTAssertEqual(model.opensAtLogin, .on)

        model.setOpensAtLogin(false)
        XCTAssertEqual(item.calls, ["register", "unregister"])
        XCTAssertEqual(model.opensAtLogin, .off)
    }

    func testAChangeMadeInSystemSettingsShowsWhenSettingsOpens() throws {
        let item = FakeLoginItem()
        let model = try model(loginItem: item)
        XCTAssertEqual(model.opensAtLogin, .off)

        item.status = .on
        model.showingSettings = true
        XCTAssertEqual(model.opensAtLogin, .on, "the system is the record, not a copy of it")
    }

    func testARefusalSaysSoAndShowsWhatIsActuallySet() throws {
        let item = FakeLoginItem()
        item.failure = Refused()
        let model = try model(loginItem: item)

        model.setOpensAtLogin(true)
        XCTAssertEqual(model.opensAtLogin, .off, "the box must not claim a change that didn't happen")
        XCTAssertEqual(model.loginItemError, "Couldn't change it: Operation not permitted")

        item.failure = nil
        model.setOpensAtLogin(true)
        XCTAssertNil(model.loginItemError, "cleared once a change works")
    }

    func testWaitingForApprovalIsReported() throws {
        let item = FakeLoginItem()
        item.onRegister = .needsApproval
        let model = try model(loginItem: item)

        model.setOpensAtLogin(true)
        XCTAssertEqual(model.opensAtLogin, .needsApproval)
        model.openLoginItemsSettings()
        XCTAssertEqual(item.calls.last, "settings")
    }

    // MARK: - Asking for calendar access

    private func model(answer: @escaping () async throws -> Bool, reopened: @escaping () -> Void) throws -> AppModel {
        let store = TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        var mapping = TierMapping()
        for (ref, tier) in [(bookings, CalendarTier.confirmed), (first, .firstOption),
                            (second, .secondOption), (diary, .personal)] {
            mapping.assign(ref, to: tier)
        }
        store.save(mapping)
        return AppModel(store: EKEventStore(), mappingStore: store,
                        calendarSource: ChangingCalendars(all),
                        makeEventSource: { _ in FakeEventSource(events: []) },
                        access: .notRequested,
                        loginItem: FakeLoginItem(),
                        askForAccess: answer,
                        reopenPanel: reopened)
    }

    func testGrantingAccessReopensThePanelOnTheDays() async throws {
        var reopened = 0
        let model = try model(answer: { true }, reopened: { reopened += 1 })

        await model.requestAccess()
        XCTAssertEqual(model.access, .granted)
        XCTAssertFalse(model.days.isEmpty, "the days are read before the panel reopens")
        XCTAssertEqual(reopened, 1, "the dialog closed the panel, so it must come back")
    }

    func testRefusingReopensItOnTheNoAccessScreen() async throws {
        var reopened = 0
        let model = try model(answer: { false }, reopened: { reopened += 1 })

        await model.requestAccess()
        XCTAssertEqual(model.access, .denied)
        XCTAssertEqual(reopened, 1)
    }

    func testAnErrorStillReopensIt() async throws {
        var reopened = 0
        let model = try model(answer: { throw Refused() }, reopened: { reopened += 1 })

        await model.requestAccess()
        XCTAssertEqual(model.access, .denied)
        XCTAssertEqual(reopened, 1)
    }
}
