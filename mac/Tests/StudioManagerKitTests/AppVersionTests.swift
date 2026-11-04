import XCTest
@testable import StudioManagerKit

final class AppVersionTests: XCTestCase {
    func testTheVersionIsThreeNumbers() {
        // CFBundleShortVersionString has to be this shape, and make_app.sh
        // stamps it straight from here.
        let parts = AppVersion.current.split(separator: ".", omittingEmptySubsequences: false)
        XCTAssertEqual(parts.count, 3, AppVersion.current)
        XCTAssertTrue(parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }, AppVersion.current)
    }

    func testTheDisplayedVersionNamesTheVersion() {
        XCTAssertTrue(AppVersion.display.hasPrefix("Version \(AppVersion.current)"), AppVersion.display)
    }
}
