import XCTest
@testable import StudioManagerKit

final class TierMappingTests: XCTestCase {

    private func ref(_ id: String, _ title: String, source: String = "iCloud") -> CalendarRef {
        CalendarRef(id: id, title: title, sourceTitle: source, isSubscribed: true)
    }

    // MARK: - Assignment

    func testAssignMovesRatherThanCopies() {
        // A calendar feeding two tiers would have its events counted twice
        // under conflicting priorities.
        let c = ref("a", "Confirmed")
        var m = TierMapping()
        m.assign(c, to: .confirmed)
        m.assign(c, to: .personal)

        XCTAssertTrue(m[.confirmed].isEmpty)
        XCTAssertEqual(m[.personal].map(\.identifier), ["a"])
        XCTAssertEqual(m.tier(for: c), .personal)
    }

    func testSeveralCalendarsCanFeedOneTier() {
        // Two personal calendars both feeding Personal, for example.
        var m = TierMapping()
        m.assign(ref("p1", "Personal"), to: .personal)
        m.assign(ref("p2", "Family"), to: .personal)
        XCTAssertEqual(m[.personal].map(\.identifier), ["p1", "p2"])
    }

    func testUnmappedTiersReported() {
        var m = TierMapping()
        XCTAssertEqual(m.unmappedTiers.count, 4)
        m.assign(ref("a", "Confirmed"), to: .confirmed)
        XCTAssertEqual(m.unmappedTiers, [.firstOption, .secondOption, .personal])
    }

    func testUnassign() {
        let c = ref("a", "Confirmed")
        var m = TierMapping()
        m.assign(c, to: .confirmed)
        m.unassign(c)
        XCTAssertNil(m.tier(for: c))
    }

    // MARK: - Resolution

    func testResolveByIdentifier() {
        let c = ref("a", "Confirmed Bookings")
        var m = TierMapping()
        m.assign(c, to: .confirmed)

        let (_, result) = m.resolve(against: [c])
        XCTAssertEqual(result.identifiers[.confirmed], ["a"])
        XCTAssertFalse(result.hasProblems)
    }

    func testResubscribedCalendarIsHealedByTitle() {
        // Removing and re-adding a subscription in Calendar.app gives it a new
        // identifier. Without the title fallback the tier silently empties and
        // a booked day reads as free.
        var m = TierMapping()
        m.assign(ref("old-id", "Confirmed Bookings"), to: .confirmed)

        let live = ref("new-id", "Confirmed Bookings")
        let (repaired, result) = m.resolve(against: [live])

        XCTAssertEqual(result.identifiers[.confirmed], ["new-id"])
        XCTAssertEqual(result.healed.map(\.title), ["Confirmed Bookings"])
        XCTAssertTrue(result.missing.isEmpty)
        // The repair is written back, so it only happens once.
        XCTAssertEqual(repaired[.confirmed].map(\.identifier), ["new-id"])
    }

    func testRenamedCalendarKeepsWorkingAndUpdatesStoredTitle() {
        var m = TierMapping()
        m.assign(ref("a", "Old Name"), to: .confirmed)

        let (repaired, result) = m.resolve(against: [ref("a", "New Name")])
        XCTAssertEqual(result.identifiers[.confirmed], ["a"])
        XCTAssertEqual(repaired[.confirmed].map(\.title), ["New Name"])
        XCTAssertFalse(result.hasProblems)
    }

    func testAmbiguousTitleIsNotGuessed() {
        // Two calendars called "Personal" on different accounts. Picking the
        // wrong one is exactly the failure that hides a booking, so a missing
        // identifier with a duplicated title is reported, not resolved.
        var m = TierMapping()
        m.assign(ref("gone", "Personal"), to: .personal)

        let live = [ref("x", "Personal", source: "iCloud"),
                    ref("y", "Personal", source: "Google")]
        let (_, result) = m.resolve(against: live)

        XCTAssertNil(result.identifiers[.personal])
        XCTAssertEqual(result.missing.map(\.identifier), ["gone"])
        XCTAssertTrue(result.healed.isEmpty)
    }

    func testMissingCalendarIsReportedAndRetained() {
        var m = TierMapping()
        m.assign(ref("gone", "Deleted Calendar"), to: .confirmed)

        let (repaired, result) = m.resolve(against: [ref("other", "Something Else")])
        XCTAssertNil(result.identifiers[.confirmed])
        XCTAssertEqual(result.missing.map(\.title), ["Deleted Calendar"])
        // Retained so re-adding the calendar restores the mapping.
        XCTAssertEqual(repaired[.confirmed].map(\.identifier), ["gone"])
    }

    func testPartialTierSurvivesOneMissingCalendar() {
        var m = TierMapping()
        m.assign(ref("p1", "Personal"), to: .personal)
        m.assign(ref("p2", "Family"), to: .personal)

        let (_, result) = m.resolve(against: [ref("p1", "Personal")])
        XCTAssertEqual(result.identifiers[.personal], ["p1"])
        XCTAssertEqual(result.missing.map(\.title), ["Family"])
    }

    // MARK: - Persistence

    func testPersistenceRoundTrip() throws {
        let suite = "test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var m = TierMapping()
        m.assign(ref("a", "Confirmed Bookings"), to: .confirmed)
        m.assign(ref("p1", "Personal"), to: .personal)
        m.assign(ref("p2", "Family"), to: .personal)

        let store = TierMappingStore(defaults: defaults)
        store.save(m)
        XCTAssertEqual(store.load(), m)
    }

    func testEmptyStoreLoadsEmptyMapping() throws {
        let suite = "test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(TierMappingStore(defaults: defaults).load().unmappedTiers.count, 4)
    }

    func testStoredJSONIsKeyedByTierName() throws {
        // Guards the reason bindings are keyed by rawValue: JSONEncoder only
        // writes a dictionary as an object for String/Int keys, so an
        // enum-keyed dictionary would serialise as a flat array instead.
        var m = TierMapping()
        m.assign(ref("a", "Confirmed Bookings"), to: .confirmed)
        let json = try XCTUnwrap(String(data: try JSONEncoder().encode(m), encoding: .utf8))
        XCTAssertTrue(json.contains("confirmed"), "expected tier name as a key, got: \(json)")
    }

    // MARK: - Source protocol

    func testFakeSourcePropagatesError() {
        let source = FakeCalendarSource(refs: [], error: CalendarAccessError.denied)
        XCTAssertThrowsError(try source.calendars())
    }
}

extension TierMappingTests {
    func testSharedSuiteIsNotTheAppBundleIdentifier() {
        // UserDefaults(suiteName:) rejects a suite named after the app's own
        // bundle identifier, which would silently drop the app back to
        // .standard while the MCP server kept writing to the real suite.
        XCTAssertNotEqual(TierMappingStore.suiteName, "io.w-labs.studio-manager")
        XCTAssertNotNil(UserDefaults(suiteName: TierMappingStore.suiteName))
    }

    // MARK: - Matching by name only when it's safe

    func testASameNamedCalendarInAnotherAccountIsNotAdopted() {
        // The failure this guards: a calendar goes, a different one shares its
        // name, and the app quietly starts reading the wrong diary.
        var m = TierMapping()
        m.assign(ref("gone", "Personal", source: "iCloud"), to: .personal)

        let (repaired, result) = m.resolve(against: [ref("other", "Personal", source: "Google")])

        XCTAssertNil(result.identifiers[.personal])
        XCTAssertEqual(result.missing.map(\.title), ["Personal"])
        XCTAssertEqual(repaired[.personal].map(\.identifier), ["gone"])
    }

    func testACalendarAlreadyMappedElsewhereIsNotAdopted() {
        // Its events would count under two tiers at once.
        let shared = ref("shared", "Shoots")
        var m = TierMapping()
        m.assign(ref("gone", "Shoots"), to: .firstOption)
        m.assign(shared, to: .confirmed)

        let (_, result) = m.resolve(against: [shared])

        XCTAssertEqual(result.identifiers[.confirmed], ["shared"])
        XCTAssertNil(result.identifiers[.firstOption])
        XCTAssertEqual(result.missing.map(\.identifier), ["gone"])
    }

    func testTwoBindingsCannotBothAdoptTheSameCalendar() {
        var m = TierMapping()
        m.assign(ref("gone1", "Shoots"), to: .confirmed)
        m.assign(ref("gone2", "Shoots"), to: .firstOption)

        let (_, result) = m.resolve(against: [ref("new", "Shoots")])

        XCTAssertEqual(result.healed.count, 1)
        XCTAssertEqual(result.missing.count, 1)
    }

    // MARK: - A re-match staying visible until confirmed

    func testARematchKeepsBeingReportedUntilConfirmed() {
        var m = TierMapping()
        m.assign(ref("old", "Diary"), to: .personal)
        let live = ref("new", "Diary")

        let (first, firstResult) = m.resolve(against: [live])
        XCTAssertEqual(firstResult.healed.map(\.title), ["Diary"])

        // Found by identifier now, and still not confirmed.
        let (second, secondResult) = first.resolve(against: [live])
        XCTAssertEqual(secondResult.healed.map(\.title), ["Diary"])
        XCTAssertTrue(secondResult.hasProblems)

        var confirmed = second
        confirmed.confirmRematched()
        let (_, thirdResult) = confirmed.resolve(against: [live])
        XCTAssertTrue(thirdResult.healed.isEmpty)
        XCTAssertFalse(thirdResult.hasProblems)
    }

    func testAnOrdinaryMappingIsNeverAskedToBeConfirmed() {
        var m = TierMapping()
        let live = ref("a", "Diary")
        m.assign(live, to: .personal)
        XCTAssertFalse(m.resolve(against: [live]).result.hasProblems)
    }

    func testARematchIsStillReadAndDoesNotCountAsMissing() {
        var m = TierMapping()
        m.assign(ref("old", "Diary"), to: .personal)
        let (_, result) = m.resolve(against: [ref("new", "Diary")])
        XCTAssertEqual(result.identifiers[.personal], ["new"])
        XCTAssertTrue(result.missing.isEmpty)
    }

    // MARK: - Mappings saved by earlier versions

    private func legacyMapping() throws -> TierMapping {
        // Exactly what an earlier version wrote: no account, no flag.
        let json = #"{"bindings":{"personal":[{"identifier":"p","title":"Diary"}]}}"#
        return try JSONDecoder().decode(TierMapping.self, from: Data(json.utf8))
    }

    func testAnEarlierMappingStillLoadsAndPicksUpItsAccount() throws {
        let (repaired, result) = try legacyMapping().resolve(against: [ref("p", "Diary", source: "iCloud")])
        XCTAssertEqual(result.identifiers[.personal], ["p"])
        XCTAssertFalse(result.hasProblems, "nothing to report on a normal upgrade")
        XCTAssertEqual(repaired[.personal].first?.source, "iCloud")
    }

    func testAnEarlierMappingWithItsCalendarGoneIsNotGuessedAt() throws {
        // With no account on record there's nothing to confirm a name match against.
        let (_, result) = try legacyMapping().resolve(against: [ref("new", "Diary", source: "iCloud")])
        XCTAssertEqual(result.missing.map(\.title), ["Diary"])
        XCTAssertTrue(result.healed.isEmpty)
    }

    // MARK: - Removing a calendar that has gone

    func testABindingForACalendarThatNoLongerExistsCanBeRemoved() {
        // There is no CalendarRef to pass for a deleted calendar. Without
        // removal by identifier it stays mapped for good, and the MCP server
        // refuses to answer until it goes.
        var m = TierMapping()
        m.assign(ref("gone", "Deleted Calendar"), to: .personal)
        m.assign(ref("kept", "Family"), to: .personal)

        m.unassign(identifier: "gone")

        XCTAssertEqual(m[.personal].map(\.identifier), ["kept"])
        let (_, result) = m.resolve(against: [ref("kept", "Family")])
        XCTAssertTrue(result.missing.isEmpty)
    }

    // MARK: - Reconciling

    func testReconcileSavesARepairSoItOnlyHappensOnce() throws {
        let (defaults, name) = try temporarySuite()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = TierMappingStore(defaults: defaults)

        var mapping = TierMapping()
        mapping.assign(ref("old-id", "Confirmed Bookings"), to: .confirmed)
        store.save(mapping)

        let live = ref("new-id", "Confirmed Bookings")
        let (repaired, result) = store.reconcile(mapping, against: [live])
        XCTAssertEqual(result.healed.map(\.title), ["Confirmed Bookings"])
        XCTAssertEqual(store.load(), repaired, "the repair should be on disk")

        let (again, second) = store.reconcile(store.load(), against: [live])
        XCTAssertEqual(again[.confirmed].map(\.identifier), ["new-id"], "not healed a second time")
        XCTAssertEqual(second.healed.map(\.title), ["Confirmed Bookings"],
                       "still reported, until it is confirmed")
    }

    func testReconcileWritesNothingWhenNothingChanged() throws {
        let (defaults, name) = try temporarySuite()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = TierMappingStore(defaults: defaults)

        var mapping = TierMapping()
        let live = ref("a", "Confirmed Bookings")
        mapping.assign(live, to: .confirmed)

        _ = store.reconcile(mapping, against: [live])
        XCTAssertNil(defaults.data(forKey: TierMappingStore.defaultsKey),
                     "an unchanged mapping has no reason to be saved")
    }

    // MARK: - Surviving the rename to the W-Labs identifiers

    private func temporarySuite() throws -> (UserDefaults, String) {
        let name = "test-\(UUID().uuidString)"
        return (try XCTUnwrap(UserDefaults(suiteName: name)), name)
    }

    func testAMappingFromTheOldSuiteIsAdopted() throws {
        let (old, oldName) = try temporarySuite()
        let (new, newName) = try temporarySuite()
        defer {
            old.removePersistentDomain(forName: oldName)
            new.removePersistentDomain(forName: newName)
        }

        var mapping = TierMapping()
        mapping.assign(ref("a", "Confirmed Bookings"), to: .confirmed)
        mapping.assign(ref("p1", "Personal"), to: .personal)
        TierMappingStore(defaults: old).save(mapping)

        let store = TierMappingStore(defaults: new, legacy: old)
        XCTAssertEqual(store.load(), mapping, "the old mapping should carry over")

        // Written through, so it survives the old suite going away.
        XCTAssertEqual(TierMappingStore(defaults: new).load(), mapping)
    }

    func testAnExistingMappingIsNotOverwrittenByTheOldOne() throws {
        let (old, oldName) = try temporarySuite()
        let (new, newName) = try temporarySuite()
        defer {
            old.removePersistentDomain(forName: oldName)
            new.removePersistentDomain(forName: newName)
        }

        var stale = TierMapping()
        stale.assign(ref("old", "Stale Calendar"), to: .confirmed)
        TierMappingStore(defaults: old).save(stale)

        var current = TierMapping()
        current.assign(ref("new", "Current Calendar"), to: .confirmed)
        TierMappingStore(defaults: new).save(current)

        let store = TierMappingStore(defaults: new, legacy: old)
        XCTAssertEqual(store.load(), current, "the migration must not clobber newer state")
    }

    func testNoLegacySuiteIsRequired() throws {
        let (new, newName) = try temporarySuite()
        defer { new.removePersistentDomain(forName: newName) }
        XCTAssertEqual(TierMappingStore(defaults: new, legacy: nil).load().unmappedTiers.count, 4)
    }

    /// Only `shared` reaches for the previous suite. A plain init must not,
    /// or every test would be reading whatever is really on this machine.
    func testAPlainStoreNeverTouchesTheRealLegacySuite() throws {
        let (new, newName) = try temporarySuite()
        defer { new.removePersistentDomain(forName: newName) }
        XCTAssertTrue(TierMappingStore(defaults: new).load().unmappedTiers.count == 4)
    }
}
