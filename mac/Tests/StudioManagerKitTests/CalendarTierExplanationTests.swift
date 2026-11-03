import XCTest
@testable import StudioManagerKit

/// The mapping screen quotes the exact label a client is sent. These pin each
/// quote against the label it claims, so changing one and not the other is a
/// failing test rather than a settings screen that lies about what leaves.
final class CalendarTierExplanationTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    /// Tuesday 3 November 2026.
    private var day: Date { d(2026, 11, 3) }

    /// The label a client actually gets for a day carrying only this tier.
    private func clientLabel(for tier: CalendarTier) -> String {
        let event = StudioEvent(title: "Something private", tier: tier,
                                start: d(2026, 11, 3, 9), end: d(2026, 11, 3, 18))
        return AvailabilityEngine(rules: .default, calendar: cal)
            .days(from: day, through: day, events: [event])[0].clientLabel
    }

    func testEachQuotedLabelMatchesWhatAClientIsSent() {
        for tier in [CalendarTier.confirmed, .firstOption, .secondOption] {
            let label = clientLabel(for: tier)
            XCTAssertTrue(tier.explanation.contains("\"\(label)\""),
                          "\(tier.displayName) claims a label it doesn't produce. "
                          + "Says: \(tier.explanation). Actually sends: \(label)")
        }
    }

    func testNoExplanationClaimsTheReasonIsDisclosed() {
        // The wording this replaced read as though the job was shared.
        for tier in CalendarTier.allCases {
            let text = tier.explanation.lowercased()
            XCTAssertFalse(text.contains("told why"), "\(tier.displayName): \(tier.explanation)")
            XCTAssertFalse(text.contains("reason"), "\(tier.displayName): \(tier.explanation)")
        }
    }

    func testEveryTierSaysNamesAreNotShared() {
        for tier in CalendarTier.allCases {
            let text = tier.explanation.lowercased()
            XCTAssertTrue(text.contains("name") || text.contains("no sign it's a booking"),
                          "\(tier.displayName) doesn't say what is withheld: \(tier.explanation)")
        }
    }

    /// The claim each one makes: a private title never reaches the client.
    func testThePrivateTitleNeverReachesTheClientLabel() {
        for tier in CalendarTier.allCases {
            XCTAssertFalse(clientLabel(for: tier).contains("Something private"),
                           "\(tier.displayName) leaked the event title")
        }
    }

    func testPersonalExplanationMatchesTheAllDayRule() {
        // It used to say "blocks the day if it's all-day", which stopped being
        // true when single-day all-day events became notes.
        XCTAssertFalse(CalendarTier.personal.explanation.lowercased().contains("all-day"),
                       "stale: a single all-day event no longer takes the day out")
        XCTAssertTrue(CalendarTier.personal.explanation.contains("spans days"))
    }
}
