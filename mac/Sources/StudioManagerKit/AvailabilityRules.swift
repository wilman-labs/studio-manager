import Foundation

/// The tunables. Values match the Python constants so the two agree.
public struct AvailabilityRules: Equatable, Sendable {
    public var workStartHour: Int
    public var workEndHour: Int
    /// Hours of the working day a personal event must take up before it blocks
    /// rather than just leaving a note.
    public var personalBlockHours: Double
    /// How many days an all-day personal event must span before it blocks.
    ///
    /// An all-day entry means something pertains to that day, not that it
    /// consumes it, so a single-day one is nearly always a marker: bin day, a
    /// birthday, a deadline. A multi-day one is a trip or a holiday and
    /// genuinely takes the days out. Set to 1 to make every all-day event
    /// block, which is what this did before.
    public var allDayBlockMinimumDays: Int
    public var lookaheadDays: Int
    /// Saturday and Sunday are dropped unless the caller asks for them.
    public var includeWeekends: Bool

    public init(workStartHour: Int = 9,
                workEndHour: Int = 18,
                personalBlockHours: Double = 4,
                allDayBlockMinimumDays: Int = 2,
                lookaheadDays: Int = 90,
                includeWeekends: Bool = false) {
        self.workStartHour = workStartHour
        self.workEndHour = workEndHour
        self.personalBlockHours = personalBlockHours
        self.allDayBlockMinimumDays = allDayBlockMinimumDays
        self.lookaheadDays = lookaheadDays
        self.includeWeekends = includeWeekends
    }

    public static let `default` = AvailabilityRules()
}
