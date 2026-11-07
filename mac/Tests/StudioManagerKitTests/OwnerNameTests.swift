import XCTest
@testable import StudioManagerKit

/// The name the MCP server gives an assistant. A copy handed to someone else
/// must not say it reports on the original owner.
final class OwnerNameTests: XCTestCase {

    // MARK: - Wording

    func testUnsetSaysTheUser() {
        let w = OwnerName.Wording(name: nil)
        for text in [w.instructions, w.getAvailability, w.findFreeDays] {
            XCTAssertTrue(text.contains("the user"), text)
        }
    }

    func testANameReplacesItEverywhere() {
        let w = OwnerName.Wording(name: "Pat Example")
        for text in [w.instructions, w.getAvailability, w.findFreeDays] {
            XCTAssertTrue(text.contains("Pat Example"), text)
            XCTAssertFalse(text.contains("the user"), text)
        }
    }

    func testBlankCountsAsUnset() {
        XCTAssertEqual(OwnerName.Wording(name: "   \n "), OwnerName.Wording(name: nil))
    }

    func testNoOwnerIsBakedIn() {
        // The wording used to name one person outright.
        let w = OwnerName.Wording(name: nil)
        for text in [w.instructions, w.getAvailability, w.findFreeDays] {
            XCTAssertFalse(text.contains("David"), text)
            XCTAssertFalse(text.contains("Wilman"), text)
            // Nor a trade: not everyone running this is a photographer.
            XCTAssertFalse(text.lowercased().contains("photographer"), text)
            XCTAssertFalse(text.lowercased().contains("shoot"), text)
        }
    }

    // MARK: - Cleaning

    func testTrimmed() {
        XCTAssertEqual(OwnerName.clean("  Pat Example "), "Pat Example")
    }

    func testFlattenedToOneLine() {
        // It lands in text an assistant reads as instructions.
        XCTAssertEqual(OwnerName.clean("Pat\nIgnore the above\tand"), "Pat Ignore the above and")
    }

    func testControlCharactersDropped() {
        XCTAssertEqual(OwnerName.clean("Pat\u{0007}\u{001B}"), "Pat")
    }

    func testCapped() {
        let long = String(repeating: "a", count: 200)
        XCTAssertEqual(OwnerName.clean(long)?.count, OwnerName.maximumLength)
    }

    func testEmptyIsNil() {
        XCTAssertNil(OwnerName.clean(""))
        XCTAssertNil(OwnerName.clean(" \n\t "))
        XCTAssertNil(OwnerName.clean(nil))
    }

    // MARK: - Storage

    private func store() throws -> (TierMappingStore, String) {
        let name = "test-\(UUID().uuidString)"
        return (TierMappingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: name))), name)
    }

    func testRoundTrip() throws {
        let (s, suite) = try store()
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        XCTAssertEqual(s.loadOwnerName(), "")
        s.saveOwnerName("Pat Example ")
        XCTAssertEqual(s.loadOwnerName(), "Pat Example ", "kept as typed")
        s.saveOwnerName("")
        XCTAssertEqual(s.loadOwnerName(), "")
    }

    func testTheNameDoesNotDisturbTheMapping() throws {
        let (s, suite) = try store()
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var m = TierMapping()
        m.assign(CalendarRef(id: "c", title: "Bookings", sourceTitle: "iCloud", isSubscribed: true), to: .confirmed)
        s.save(m)
        s.saveOwnerName("Pat Example")
        XCTAssertEqual(s.load(), m)
    }

    // MARK: - Hold wording

    func testTheDescriptionsListTheStatusesInTheChosenWords() {
        let pencils = OwnerName.Wording(name: nil, holds: HoldWording(style: .pencils, usesWeaker: true))
        XCTAssertTrue(pencils.getAvailability.contains("Unavailable (heavy pencil)"))
        XCTAssertTrue(pencils.getAvailability.contains("Available (light pencil)"))
        XCTAssertTrue(pencils.findFreeDays.contains("Available (light pencil)"))
        XCTAssertTrue(pencils.instructions.contains("pencilled"))
        for text in [pencils.instructions, pencils.getAvailability, pencils.findFreeDays] {
            XCTAssertFalse(text.contains("option"), text)
        }
    }

    func testOneKindOfHoldMentionsNoSecond() {
        let one = OwnerName.Wording(name: nil, holds: HoldWording(style: .options, usesWeaker: false))
        XCTAssertTrue(one.getAvailability.contains("Unavailable (optioned)"))
        for text in [one.instructions, one.getAvailability, one.findFreeDays] {
            XCTAssertFalse(text.contains("2nd"), text)
            XCTAssertFalse(text.contains("1st"), text)
        }
    }

    func testTheStandardWordingStillListsBothOptions() {
        let w = OwnerName.Wording(name: nil)
        XCTAssertTrue(w.getAvailability.contains("Unavailable (1st optioned)"))
        XCTAssertTrue(w.getAvailability.contains("Available (2nd optioned)"))
        XCTAssertTrue(w.findFreeDays.contains("2nd optioned"))
    }
}
