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

    /// Every wording a user can choose.
    private let wordings: [HoldWording] = HoldWording.Style.allCases.flatMap { style in
        [true, false].map { HoldWording(style: style, usesWeaker: $0) }
    }

    /// The label a client actually gets for a day carrying only this tier.
    private func clientLabel(for tier: CalendarTier, _ holds: HoldWording) -> String {
        let event = StudioEvent(title: "Something private", tier: tier,
                                start: d(2026, 11, 3, 9), end: d(2026, 11, 3, 18))
        return AvailabilityEngine(rules: .default, calendar: cal, holds: holds)
            .days(from: day, through: day, events: [event])[0].clientLabel
    }

    func testEachQuotedLabelMatchesWhatAClientIsSent() {
        for holds in wordings {
            for tier in holds.requiredTiers where tier != .personal {
                let label = clientLabel(for: tier, holds)
                XCTAssertTrue(holds.explanation(tier).contains("\"\(label)\""),
                              "\(holds.tierName(tier)) claims a label it doesn't produce. "
                              + "Says: \(holds.explanation(tier)). Actually sends: \(label)")
            }
        }
    }

    func testNoExplanationClaimsTheReasonIsDisclosed() {
        // The wording this replaced read as though the job was shared.
        for holds in wordings {
            for tier in CalendarTier.allCases {
                let text = holds.explanation(tier).lowercased()
                XCTAssertFalse(text.contains("told why"), text)
                XCTAssertFalse(text.contains("reason"), text)
            }
        }
    }

    /// The claim each one makes: a private title never reaches the client.
    func testThePrivateTitleNeverReachesTheClientLabel() {
        for holds in wordings {
            for tier in CalendarTier.allCases {
                XCTAssertFalse(clientLabel(for: tier, holds).contains("Something private"),
                               "\(holds.tierName(tier)) leaked the event title")
            }
        }
    }

    func testPersonalExplanationMatchesTheAllDayRule() {
        // It used to say "blocks the day if it's all-day", which stopped being
        // true when single-day all-day events became notes.
        let text = HoldWording.standard.explanation(.personal)
        XCTAssertFalse(text.lowercased().contains("all-day"),
                       "stale: a single all-day event no longer takes the day out")
        XCTAssertTrue(text.contains("spans days"))
    }

    func testTheWeakerHoldIsNeverCalledPencilled() {
        // It once was, and someone whose diary has only pencils would have put
        // them there, sending every held day out as available.
        for holds in wordings {
            XCTAssertFalse(holds.explanation(.secondOption).hasPrefix("Pencilled"),
                           holds.explanation(.secondOption))
            XCTAssertFalse(holds.weakerLabel.contains("pencilled"), holds.weakerLabel)
        }
    }
}
