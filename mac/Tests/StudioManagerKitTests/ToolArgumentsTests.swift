import XCTest
@testable import StudioManagerKit

/// Decoded from real JSON, because how numbers and booleans bridge from
/// JSONSerialization is the whole point of these.
final class ToolArgumentsTests: XCTestCase {
    private let allowed: Set<String> = ["start", "days", "include_weekends"]

    private func args(_ json: String) throws -> ToolArguments {
        let raw = try JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])
        return try ToolArguments(raw, allowed: allowed)
    }

    private func assertRefused(_ expected: String, file: StaticString = #filePath, line: UInt = #line,
                               _ body: () throws -> Void) {
        XCTAssertThrowsError(try body(), file: file, line: line) {
            XCTAssertEqual($0 as? AvailabilityService.Failure, .badArgument(expected), file: file, line: line)
        }
    }

    func testCorrectTypesAreRead() throws {
        let a = try args(#"{"start":"2026-12-01","days":7,"include_weekends":true}"#)
        XCTAssertEqual(try a.string("start"), "2026-12-01")
        XCTAssertEqual(try a.int("days"), 7)
        XCTAssertEqual(try a.bool("include_weekends"), true)
    }

    func testMissingAndNullBothMeanLeftOut() throws {
        let a = try args(#"{"start":null}"#)
        XCTAssertNil(try a.string("start"))
        XCTAssertNil(try a.int("days"))
        XCTAssertNil(try a.bool("include_weekends"))
        XCTAssertNil(try ToolArguments(nil, allowed: allowed).string("start"))
        XCTAssertNil(try args("null").string("start"))
    }

    func testAWholeNumberWrittenWithADecimalPointIsFine() throws {
        // JSON doesn't distinguish these, and 14.0 is unambiguous.
        XCTAssertEqual(try args(#"{"days":14.0}"#).int("days"), 14)
    }

    func testAFractionalNumberIsRefused() throws {
        let a = try args(#"{"days":2.5}"#)
        assertRefused("'days' must be a whole number.") { _ = try a.int("days") }
    }

    func testANumericStartIsRefused() throws {
        let a = try args(#"{"start":20301231}"#)
        assertRefused("'start' must be a string.") { _ = try a.string("start") }
    }

    func testAStringForANumberIsRefused() throws {
        let a = try args(#"{"days":"7"}"#)
        assertRefused("'days' must be a whole number.") { _ = try a.int("days") }
    }

    func testABooleanIsNotANumber() throws {
        let a = try args(#"{"days":true}"#)
        assertRefused("'days' must be a whole number.") { _ = try a.int("days") }
    }

    func testANumberIsNotABoolean() throws {
        let a = try args(#"{"include_weekends":1}"#)
        assertRefused("'include_weekends' must be true or false.") { _ = try a.bool("include_weekends") }
    }

    func testAMisspeltArgumentIsRefused() {
        // Ignoring it would answer about today, with nothing to say it was ignored.
        assertRefused("Unknown argument 'strat'.") { _ = try args(#"{"strat":"2026-12-01"}"#) }
    }

    func testArgumentsThatAreNotAnObjectAreRefused() {
        assertRefused("Arguments must be an object.") { _ = try args(#"[1,2]"#) }
    }
}
