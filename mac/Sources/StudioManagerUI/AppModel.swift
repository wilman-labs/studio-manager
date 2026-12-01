import Foundation
import SwiftUI
import EventKit
import StudioManagerKit

@MainActor
public final class AppModel: ObservableObject {

    public enum Access: Equatable, Sendable {
        case unknown
        case notRequested
        case granted
        case denied
        case restricted
    }

    @Published private(set) var access: Access
    @Published private(set) var calendars: [CalendarRef] = []
    @Published private(set) var mapping = TierMapping()
    @Published private(set) var days: [DayAvailability] = []
    @Published private(set) var problems: ResolvedMapping?
    @Published private(set) var lastRefreshed: Date?
    @Published private(set) var errorText: String?
    @Published var showingSettings = false {
        // Login Items can be changed in System Settings while the app runs.
        didSet { if showingSettings { reloadLoginItem() } }
    }
    /// Whether the app opens at login, as the system has it.
    @Published private(set) var opensAtLogin: LoginItemStatus = .off
    /// Why the last change to it didn't take, until the next one.
    @Published private(set) var loginItemError: String?
    /// The name the MCP server gives assistants. Saved as typed.
    @Published var ownerName = "" {
        didSet { if oldValue != ownerName { mappingStore.saveOwnerName(ownerName) } }
    }

    /// Options or pencils. Changes only words, so nothing is re-mapped.
    @Published var holdStyle: HoldWording.Style = .options {
        didSet {
            if oldValue != holdStyle {
                mappingStore.saveHoldStyle(holdStyle)
                refresh()
            }
        }
    }
    /// As stored. Read through `holds`, which also counts a mapped calendar.
    @Published private(set) var usesWeakerFlag: Bool?

    @Published var preset: DateRangePreset = .nextTwoWeeks {
        didSet { if oldValue != preset { refresh() } }
    }
    @Published var includeWeekends = false {
        didSet { if oldValue != includeWeekends { refresh() } }
    }

    let store: EKEventStore
    private let calendarSource: any CalendarSource
    private let makeEventSource: (ResolvedMapping) -> any EventSource
    private let mappingStore: TierMappingStore
    private let now: () -> Date
    private let opener: CalendarOpening
    private let clipboard: (String) -> Void
    private let loginItem: LoginItem
    private let askForAccess: () async throws -> Bool
    private let reopenPanel: @MainActor () -> Void

    /// What the last copy did, shown in the footer for a moment so a click
    /// visibly did something. `nil` the rest of the time.
    @Published private(set) var copyConfirmation: CopyNotice?

    struct CopyNotice: Equatable {
        let text: String
        /// False when there was nothing to copy, so it isn't shown as a success.
        let copied: Bool
    }
    private var confirmationID = 0
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    public convenience init() {
        let store = EKEventStore()
        self.init(store: store,
                  mappingStore: .shared,
                  calendarSource: EventKitCalendarSource(store: store),
                  makeEventSource: { EventKitEventSource(store: store, resolved: $0) })
    }

    init(store: EKEventStore,
         mappingStore: TierMappingStore,
         calendarSource: any CalendarSource,
         makeEventSource: @escaping (ResolvedMapping) -> any EventSource,
         access: Access = .unknown,
         now: @escaping () -> Date = { Date() },
         opener: CalendarOpening = SystemCalendarOpener(),
         clipboard: @escaping (String) -> Void = AppModel.systemClipboard,
         loginItem: LoginItem = SystemLoginItem(),
         askForAccess: (() async throws -> Bool)? = nil,
         reopenPanel: @escaping @MainActor () -> Void = { MenuBarPanel.reopen() }) {
        self.store = store
        self.mappingStore = mappingStore
        self.calendarSource = calendarSource
        self.makeEventSource = makeEventSource
        self.access = access
        self.now = now
        self.opener = opener
        self.clipboard = clipboard
        self.loginItem = loginItem
        self.askForAccess = askForAccess ?? { try await EventKitCalendarSource(store: store).requestAccess() }
        self.reopenPanel = reopenPanel
        opensAtLogin = loginItem.status
        mapping = mappingStore.load()
        ownerName = mappingStore.loadOwnerName()
        holdStyle = mappingStore.loadHoldStyle()
        // A 2nd option calendar mapped before the flag existed means it's in
        // use, so record that now rather than when the calendar is removed.
        mappingStore.recordWeakerInUse(mapping)
        usesWeakerFlag = mappingStore.loadUsesWeakerHold()

        // Calendar.app syncing a subscription fires this, so the panel keeps
        // up without the user thinking about refreshing.
        observe(.EKEventStoreChanged, on: .default, object: store)
        // The range starts today, so a panel left running overnight would
        // otherwise still be answering from yesterday. The app stays up for
        // days at a time, and the Mac may have slept through midnight.
        observe(.NSCalendarDayChanged, on: .default)
        observe(NSWorkspace.didWakeNotification, on: NSWorkspace.shared.notificationCenter)
    }

    private func observe(_ name: Notification.Name, on center: NotificationCenter, object: Any? = nil) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        observers.append((center, token))
    }

    deinit {
        for observer in observers { observer.center.removeObserver(observer.token) }
    }

    /// A model with fixed contents, for the offscreen layout check. Builds no
    /// EventKit query, reads no calendar and never touches the real mapping.
    public static func preview(days: [DayAvailability] = [],
                               calendars: [CalendarRef] = [],
                               mapping: TierMapping = TierMapping(),
                               problems: ResolvedMapping? = nil,
                               access: Access = .granted,
                               showingSettings: Bool = false,
                               holdStyle: HoldWording.Style = .options,
                               usesWeaker: Bool = true,
                               copyConfirmation: String? = nil,
                               copied: Bool = true) -> AppModel {
        let throwaway = UserDefaults(suiteName: "io.w-labs.studio-manager.preview") ?? .standard
        let model = AppModel(store: EKEventStore(),
                             mappingStore: TierMappingStore(defaults: throwaway),
                             calendarSource: FakeCalendarSource(refs: calendars),
                             makeEventSource: { _ in FakeEventSource(events: []) },
                             access: access,
                             loginItem: FixedLoginItem())
        model.calendars = calendars
        model.mapping = mapping
        model.showingSettings = showingSettings
        model.holdStyle = holdStyle
        model.usesWeakerFlag = usesWeaker
        // Last: changing the hold style refreshes, which reads the empty fake
        // source. The throwaway suite remembers the style between runs, so
        // setting days any earlier had every render showing an empty diary.
        model.problems = problems
        model.days = days
        model.lastRefreshed = Date()
        model.copyConfirmation = copyConfirmation.map { CopyNotice(text: $0, copied: copied) }
        return model
    }

    /// Tiers with no calendar behind them. An empty tier looks exactly like a
    /// free day, so this is surfaced rather than left to be discovered.
    var unmappedTiers: [CalendarTier] { mapping.unmappedTiers(holds) }

    /// What holds are called, and whether the weaker one is in use.
    var holds: HoldWording {
        HoldWording.resolve(style: holdStyle, usesWeakerFlag: usesWeakerFlag, mapping: mapping)
    }

    /// Turning the weaker hold off is refused while it has a calendar, so a
    /// calendar in use is never dropped without being seen. The checkbox is
    /// disabled then too; this is the backstop.
    func setUsesWeaker(_ on: Bool) {
        guard on || mapping[.secondOption].isEmpty else { return }
        mappingStore.saveUsesWeakerHold(on)
        usesWeakerFlag = on
        refresh()
    }

    /// Nothing with a tier empty. Those days would read as free with nothing
    /// behind them, and with every tier empty the whole list would be green.
    /// Stricter than a missing calendar, which keeps its days under a warning.
    var daysToShow: [DayAvailability] {
        unmappedTiers.isEmpty ? days : []
    }

    /// What the panel says when `daysToShow` is empty.
    var emptyMessage: String {
        if unmappedTiers.isEmpty { return "Nothing in this range." }
        let names = unmappedTiers.map(holds.tierName).joined(separator: ", ")
        return "No calendar chosen for: \(names). Availability can't be worked out until there is one."
    }

    public func start() async {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            access = .granted
            refresh()
        case .denied, .writeOnly:
            access = .denied
        case .restricted:
            access = .restricted
        case .notDetermined:
            access = .notRequested
        @unknown default:
            access = .notRequested
        }
    }

    /// The system's dialog closes the panel, so it's reopened on whatever was
    /// answered: the days, or the screen saying access was refused.
    func requestAccess() async {
        do {
            let granted = try await askForAccess()
            access = granted ? .granted : .denied
            if granted { refresh() }
        } catch {
            access = .denied
            errorText = error.localizedDescription
        }
        // A moment for the dialog to finish closing before the click.
        try? await Task.sleep(for: .milliseconds(250))
        reopenPanel()
    }

    func assign(_ ref: CalendarRef, to tier: CalendarTier) {
        var m = mapping
        m.assign(ref, to: tier)
        persist(m)
    }

    /// By identifier, so a mapped calendar that no longer exists can be removed.
    func unassign(identifier: String) {
        var m = mapping
        m.unassign(identifier: identifier)
        persist(m)
    }

    /// David has checked that a calendar re-matched by name is the right one.
    func confirmRematched() {
        var m = mapping
        m.confirmRematched()
        persist(m)
    }

    private func persist(_ m: TierMapping) {
        mapping = m
        mappingStore.save(m)
        usesWeakerFlag = mappingStore.loadUsesWeakerHold()
        refresh()
    }

    /// Re-reads the calendar list as well as the events, every time. Resolving
    /// the mapping against a remembered list would miss a calendar removed
    /// since, and its days would read as free with no warning. If the list
    /// can't be read at all, this answers nothing rather than something wrong.
    func refresh() {
        guard access == .granted else { return }
        errorText = nil

        do {
            calendars = try calendarSource.calendars()

            let (repaired, resolved) = mappingStore.reconcile(mapping, against: calendars)
            if repaired != mapping { mapping = repaired }
            problems = resolved

            let calendar = Calendar.current
            let range = preset.range(from: now(), calendar: calendar)
            days = try AvailabilityReader(source: makeEventSource(resolved), calendar: calendar,
                                          holds: holds)
                .days(from: range.start, through: range.end, includeWeekends: includeWeekends)
            lastRefreshed = now()
        } catch {
            errorText = error.localizedDescription
            days = []
        }
    }

    /// Re-reads if the last read was on an earlier day. The notifications above
    /// should catch this first; this is for when the panel opens, and for the
    /// moment of copying, when a stale answer would actually reach a client.
    func refreshIfStale() {
        guard let lastRefreshed else {
            refresh()
            return
        }
        if !Calendar.current.isDate(lastRefreshed, inSameDayAs: now()) { refresh() }
    }

    /// The time alone reads as today, so an earlier read has to say its date.
    var lastRefreshedText: String? {
        guard let lastRefreshed else { return nil }
        let time = lastRefreshed.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDate(lastRefreshed, inSameDayAs: now()) { return time }
        return "\(DayAvailability.dayFormatter().string(from: lastRefreshed)), \(time)"
    }

    /// Copying is what sends an answer to a client, so it is off whenever part
    /// of the diary can't be read. A missing calendar's days read as free, and
    /// pasting that could offer a booked day. Same stance as the MCP server,
    /// which refuses in this state. The panel still shows the days, under a
    /// warning, since that view is only for David.
    var canCopy: Bool {
        unmappedTiers.isEmpty && problems?.missing.isEmpty != false
    }

    /// The client-safe list. The notes stay out of it on purpose: this is the
    /// text that gets pasted straight into a reply.
    var clientListText: String? {
        canCopy ? EmailBlock.clientOnly(days: days, calendar: .current) : nil
    }

    /// The list plus the reference notes.
    var listWithNotesText: String? {
        canCopy ? EmailBlock.build(days: days, calendar: .current) : nil
    }

    /// Only the days a client could book, 2nd options included.
    var freeDaysText: String? {
        canCopy ? EmailBlock.freeOnly(days: days, calendar: .current) : nil
    }

    func freshFreeDays() -> String? {
        refreshIfStale()
        return freeDaysText
    }

    func freshClientList() -> String? {
        refreshIfStale()
        return clientListText
    }

    func freshListWithNotes() -> String? {
        refreshIfStale()
        return listWithNotesText
    }

    func copyFreeDays() {
        copy(freshFreeDays(), done: "Copied: free days", empty: "No free days to copy")
    }

    func copyClientList() {
        copy(freshClientList(), done: "Copied: all days", empty: "Nothing to copy")
    }

    func copyWithNotes() {
        copy(freshListWithNotes(), done: "Copied: all days and notes", empty: "Nothing to copy")
    }

    /// Opens an event in Calendar.app on the day it's listed under: the row
    /// clicked, not the event's start, so an event spanning several days opens
    /// on the one asked about.
    func open(_ event: StudioEvent, listedOn day: Date) {
        run(CalendarLinks.showEventScript(event, on: day, calendar: .current))
    }

    /// Calendar.app's day view on `day`.
    func openDay(_ day: Date) {
        run(CalendarLinks.showDayScript(day, calendar: .current))
    }

    /// If the script is refused, Calendar.app opens as it was left rather than
    /// nothing happening.
    private func run(_ script: String) {
        if !opener.run(appleScript: script) { opener.activateCalendar() }
    }

    /// Adds or removes the app from Login Items, then reads back what the
    /// system actually did rather than assuming it worked.
    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try loginItem.register() } else { try loginItem.unregister() }
            loginItemError = nil
        } catch {
            loginItemError = "Couldn't change it: \(error.localizedDescription)"
        }
        reloadLoginItem()
    }

    func reloadLoginItem() {
        opensAtLogin = loginItem.status
    }

    func openLoginItemsSettings() {
        loginItem.openSettings()
    }

    /// With nothing to copy the clipboard is left alone, so whatever was on
    /// it isn't lost to an empty paste.
    private func copy(_ text: String?, done: String, empty: String) {
        if let text { clipboard(text) }
        confirm(text == nil ? CopyNotice(text: empty, copied: false) : CopyNotice(text: done, copied: true))
    }

    private func confirm(_ notice: CopyNotice) {
        confirmationID += 1
        let id = confirmationID
        copyConfirmation = notice
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            if self?.confirmationID == id { self?.copyConfirmation = nil }
        }
    }

    nonisolated public static func systemClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
