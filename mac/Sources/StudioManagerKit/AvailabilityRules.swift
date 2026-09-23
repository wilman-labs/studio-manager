import Foundation

/// The tunables. Values match the Python constants so the two agree.
public struct AvailabilityRules: Equatable, Sendable {
    public var workStartHour: Int
    public var workEndHour: Int
    /// Hours of the working day a personal event must take up before it blocks
    /// rather than just leaving a note.
    public var personalBlockHours: Double
    public var lookaheadDays: Int
    /// Saturday and Sunday are dropped unless the caller asks for them.
    public var includeWeekends: Bool

    public init(workStartHour: Int = 9,
                workEndHour: Int = 18,
                personalBlockHours: Double = 4,
                lookaheadDays: Int = 90,
                includeWeekends: Bool = false) {
        self.workStartHour = workStartHour
        self.workEndHour = workEndHour
        self.personalBlockHours = personalBlockHours
        self.lookaheadDays = lookaheadDays
        self.includeWeekends = includeWeekends
    }

    public static let `default` = AvailabilityRules()
}
