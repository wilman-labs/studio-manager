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

    @Published private(set) var access: Access = .unknown
    @Published private(set) var calendars: [CalendarRef] = []
    @Published private(set) var mapping = TierMapping()
    @Published private(set) var days: [DayAvailability] = []
    @Published private(set) var problems: ResolvedMapping?
    @Published private(set) var lastRefreshed: Date?
    @Published private(set) var errorText: String?
    @Published var showingSettings = false

    @Published var preset: DateRangePreset = .nextTwoWeeks {
        didSet { if oldValue != preset { refresh() } }
    }
    @Published var includeWeekends = false {
        didSet { if oldValue != includeWeekends { refresh() } }
    }

    private let store = EKEventStore()
    private lazy var calendarSource = EventKitCalendarSource(store: store)
    private let mappingStore: TierMappingStore
    private var observer: NSObjectProtocol?

    public init(mappingStore: TierMappingStore = .shared) {
        self.mappingStore = mappingStore
        mapping = mappingStore.load()
        // Calendar.app syncing a subscription fires this, so the panel keeps
        // up without the user thinking about refreshing.
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// A model with fixed contents, for the offscreen layout check. Builds no
    /// EventKit query, reads no calendar and never touches the real mapping.
    public static func preview(days: [DayAvailability] = [],
                               calendars: [CalendarRef] = [],
                               mapping: TierMapping = TierMapping(),
                               access: Access = .granted) -> AppModel {
        let throwaway = UserDefaults(suiteName: "io.w-labs.studio-manager.preview") ?? .standard
        let model = AppModel(mappingStore: TierMappingStore(defaults: throwaway))
        model.access = access
        model.calendars = calendars
        model.mapping = mapping
        model.days = days
        model.lastRefreshed = Date()
        return model
    }

    /// Tiers with no calendar behind them. An empty tier looks exactly like a
    /// free day, so this is surfaced rather than left to be discovered.
    var unmappedTiers: [CalendarTier] { mapping.unmappedTiers }

    public func start() async {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            access = .granted
            loadCalendars()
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

    func requestAccess() async {
        do {
            let granted = try await calendarSource.requestAccess()
            access = granted ? .granted : .denied
            if granted {
                loadCalendars()
                refresh()
            }
        } catch {
            access = .denied
            errorText = error.localizedDescription
        }
    }

    func loadCalendars() {
        do {
            calendars = try calendarSource.calendars()
        } catch {
            errorText = error.localizedDescription
        }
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

    private func persist(_ m: TierMapping) {
        mapping = m
        mappingStore.save(m)
        refresh()
    }

    func refresh() {
        guard access == .granted else { return }
        errorText = nil

        let (repaired, resolved) = mappingStore.reconcile(mapping, against: calendars)
        if repaired != mapping { mapping = repaired }
        problems = resolved

        let calendar = Calendar.current
        let range = preset.range(from: Date(), calendar: calendar)

        do {
            let source = EventKitEventSource(store: store, resolved: resolved)
            days = try AvailabilityReader(source: source, calendar: calendar)
                .days(from: range.start, through: range.end, includeWeekends: includeWeekends)
            lastRefreshed = Date()
        } catch {
            errorText = error.localizedDescription
            days = []
        }
    }

    /// Copies the client-safe list. The notes stay out of it on purpose: this
    /// is the text that gets pasted straight into a reply.
    func copyClientList() {
        copy(EmailBlock.clientOnly(days: days, calendar: .current))
    }

    /// Copies the list plus the reference notes.
    func copyWithNotes() {
        copy(EmailBlock.build(days: days, calendar: .current))
    }

    private func copy(_ text: String?) {
        guard let text else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
