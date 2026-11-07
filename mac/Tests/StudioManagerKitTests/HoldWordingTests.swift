import XCTest
@testable import StudioManagerKit

/// Options or pencils, and whether the weaker hold is in use. Only words
/// change: which tier wins a day is `AvailabilityEngine`'s, and is untouched.
final class HoldWordingTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    private let optionsBoth = HoldWording(style: .options, usesWeaker: true)
    private let optionsOne = HoldWording(style: .options, usesWeaker: false)
    private let pencilsBoth = HoldWording(style: .pencils, usesWeaker: true)
    private let pencilsOne = HoldWording(style: .pencils, usesWeaker: false)

    /// Thu 5 Nov held strongly, Fri 6 Nov weakly.
    private var diary: [StudioEvent] {
        [
            StudioEvent(title: "Contoso hold", tier: .firstOption,
                        start: d(2026, 11, 5, 9), end: d(2026, 11, 5, 18)),
            StudioEvent(title: "Northwind catalogue", tier: .secondOption,
                        start: d(2026, 11, 6, 9), end: d(2026, 11, 6, 18)),
        ]
    }

    private func days(_ holds: HoldWording) throws -> [DayAvailability] {
        try AvailabilityReader(source: FakeEventSource(events: diary), calendar: cal, holds: holds)
            .days(from: d(2026, 11, 5), through: d(2026, 11, 6), includeWeekends: false)
    }

    // MARK: - The words

    func testWhatAClientReads() {
        XCTAssertEqual(optionsBoth.strongerLabel, "Unavailable (1st optioned)")
        XCTAssertEqual(optionsBoth.weakerLabel, "Available (2nd optioned)")
        XCTAssertEqual(optionsOne.strongerLabel, "Unavailable (optioned)")
        XCTAssertEqual(pencilsBoth.strongerLabel, "Unavailable (heavy pencil)")
        XCTAssertEqual(pencilsBoth.weakerLabel, "Available (light pencil)")
        XCTAssertEqual(pencilsOne.strongerLabel, "Unavailable (pencilled)")
    }

    func testOneKindOfHoldIsNotRanked() {
        // "1st" invites a client to ask for a 2nd that isn't offered.
        for holds in [optionsOne, pencilsOne] {
            XCTAssertFalse(holds.strongerLabel.contains("1st"), holds.strongerLabel)
            XCTAssertFalse(holds.strongerLabel.contains("heavy"), holds.strongerLabel)
            XCTAssertFalse(holds.tierName(.firstOption).contains("1st"))
            XCTAssertFalse(holds.tierName(.firstOption).contains("Heavy"))
        }
    }

    func testTheStandardIsWhatShippedBefore() {
        // Anyone who never opens the new setting sees no change.
        XCTAssertEqual(HoldWording.standard, optionsBoth)
        XCTAssertEqual(optionsBoth.tierName(.firstOption), "1st option")
        XCTAssertEqual(optionsBoth.tierName(.secondOption), "2nd option")
    }

    func testPencilsNameTheTiers() {
        XCTAssertEqual(pencilsBoth.tierName(.firstOption), "Heavy pencil")
        XCTAssertEqual(pencilsBoth.tierName(.secondOption), "Light pencil")
        XCTAssertEqual(pencilsOne.tierName(.firstOption), "Pencil")
        XCTAssertEqual(pencilsBoth.weakerToggleTitle, "Also use light pencils")
        XCTAssertEqual(optionsBoth.weakerToggleTitle, "Also use 2nd options")
    }

    // MARK: - Through the read pipeline

    func testTheReaderWordsDaysAsAsked() throws {
        let pencils = try days(pencilsBoth)
        XCTAssertEqual(pencils.map(\.clientLabel), ["Unavailable (heavy pencil)", "Available (light pencil)"])
        let options = try days(optionsBoth)
        XCTAssertEqual(options.map(\.clientLabel), ["Unavailable (1st optioned)", "Available (2nd optioned)"])
    }

    func testTheWordingNeverChangesWhichDaysAreFree() throws {
        let reference = try days(.standard).map(\.kind)
        for holds in [optionsOne, pencilsBoth, pencilsOne] {
            XCTAssertEqual(try days(holds).map(\.kind), reference)
        }
    }

    func testTheProjectionAndEmailCarryTheWording() throws {
        let days = try days(pencilsOne)
        XCTAssertEqual(days[0].publicProjection(calendar: cal).status, "Unavailable (pencilled)")
        let email = try XCTUnwrap(EmailBlock.build(days: days, calendar: cal))
        XCTAssertTrue(email.contains("Unavailable (pencilled)"), email)
        XCTAssertTrue(email.contains("Pencil: Contoso hold"), "the notes name the tier in the same words")
        XCTAssertFalse(email.contains("option"), email)
    }

    func testTheServiceReadsTheWordingWithEveryAnswer() throws {
        var current = optionsBoth
        let service = AvailabilityService(calendar: cal, now: { [d] in d(2026, 11, 5, 10) },
                                          holds: { current },
                                          makeSource: { [diary] in FakeEventSource(events: diary) })
        XCTAssertEqual(try service.days(fromISO: nil, days: 1, includeWeekends: false)[0].status,
                       "Unavailable (1st optioned)")
        current = pencilsBoth
        XCTAssertEqual(try service.days(fromISO: nil, days: 1, includeWeekends: false)[0].status,
                       "Unavailable (heavy pencil)",
                       "a server left running must not answer in the old words")
    }

    // MARK: - Whether the weaker hold is in use

    func testTheWeakerTierIsRequiredOnlyWhenInUse() {
        XCTAssertEqual(optionsBoth.requiredTiers, [.confirmed, .firstOption, .secondOption, .personal])
        XCTAssertEqual(optionsOne.requiredTiers, [.confirmed, .firstOption, .personal])
    }

    func testAMappedWeakerCalendarTurnsItOn() {
        var mapping = TierMapping()
        XCTAssertFalse(HoldWording.resolve(style: .options, usesWeakerFlag: nil, mapping: mapping).usesWeaker,
                       "off until asked for")
        XCTAssertTrue(HoldWording.resolve(style: .options, usesWeakerFlag: true, mapping: mapping).usesWeaker)

        mapping.assign(CalendarRef(id: "2", title: "Second", sourceTitle: "iCloud", isSubscribed: true),
                       to: .secondOption)
        XCTAssertTrue(HoldWording.resolve(style: .options, usesWeakerFlag: false, mapping: mapping).usesWeaker,
                      "a calendar in a tier that isn't required could vanish without a warning")
    }

    func testAnUnusedWeakerTierDoesNotBlockTheServer() throws {
        let refs = [("c", "Bookings"), ("1", "First"), ("p", "Diary")].map {
            CalendarRef(id: $0.0, title: $0.1, sourceTitle: "iCloud", isSubscribed: true)
        }
        var mapping = TierMapping()
        mapping.assign(refs[0], to: .confirmed)
        mapping.assign(refs[1], to: .firstOption)
        mapping.assign(refs[2], to: .personal)
        let (m, resolved) = mapping.resolve(against: refs)

        XCTAssertNoThrow(try AvailabilityService.requireComplete(m, resolved, holds: pencilsOne))
        XCTAssertThrowsError(try AvailabilityService.requireComplete(m, resolved, holds: pencilsBoth)) {
            XCTAssertEqual($0 as? AvailabilityService.Failure, .notConfigured(["Light pencil"]),
                           "named in the user's own words")
        }
    }

    // MARK: - Storage

    private func temporaryStore() throws -> (TierMappingStore, () -> Void) {
        let name = "test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        return (TierMappingStore(defaults: defaults), { defaults.removePersistentDomain(forName: name) })
    }

    func testStyleDefaultsToOptionsAndPersists() throws {
        let (store, cleanUp) = try temporaryStore()
        defer { cleanUp() }
        XCTAssertEqual(store.loadHoldStyle(), .options)
        store.saveHoldStyle(.pencils)
        XCTAssertEqual(store.loadHoldStyle(), .pencils)
    }

    func testSavingAWeakerCalendarRecordsItAsInUse() throws {
        let (store, cleanUp) = try temporaryStore()
        defer { cleanUp() }
        XCTAssertNil(store.loadUsesWeakerHold())

        var mapping = TierMapping()
        let second = CalendarRef(id: "2", title: "Second", sourceTitle: "iCloud", isSubscribed: true)
        mapping.assign(second, to: .secondOption)
        store.save(mapping)
        XCTAssertEqual(store.loadUsesWeakerHold(), true)

        // Removing the calendar leaves the tier required, so it shows as empty
        // rather than quietly dropping out.
        mapping.unassign(second)
        store.save(mapping)
        XCTAssertTrue(store.holdWording(for: mapping).usesWeaker)
        XCTAssertTrue(mapping.unmappedTiers(store.holdWording(for: mapping)).contains(.secondOption))
    }
}
