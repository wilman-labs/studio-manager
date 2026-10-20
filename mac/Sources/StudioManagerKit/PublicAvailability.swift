import Foundation

/// The only shape of availability that leaves this machine.
///
/// Built from a `DayAvailability` by reading its client-safe label and nothing
/// else. It holds no reference to the events behind a day, so there is no
/// field through which a job name or a personal plan could leak. The
/// restriction is structural rather than a convention somebody has to
/// remember: to leak a title you would have to add a property here first.
public struct PublicDay: Codable, Equatable, Sendable {
    /// ISO 8601, yyyy-MM-dd.
    public let date: String
    /// Full weekday name, worked out here so a caller never derives its own
    /// and gets it wrong. That bug is the reason this project exists.
    public let weekday: String
    /// The same wording a client would be sent by email.
    public let status: String
    /// Coarse answer, for a caller that only wants yes or no.
    public let available: Bool

    public init(date: String, weekday: String, status: String, available: Bool) {
        self.date = date
        self.weekday = weekday
        self.status = status
        self.available = available
    }
}

public enum PublicAvailability {
    static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE"
        return f
    }()

    /// Parse an ISO yyyy-MM-dd day. Returns nil rather than guessing, so a
    /// malformed request is refused instead of silently answering about the
    /// wrong date.
    public static func date(fromISO string: String, calendar: Calendar = .current) -> Date? {
        isoFormatter.calendar = calendar
        isoFormatter.timeZone = calendar.timeZone
        return isoFormatter.date(from: string).map { calendar.startOfDay(for: $0) }
    }

    public static func iso(_ date: Date, calendar: Calendar = .current) -> String {
        isoFormatter.calendar = calendar
        isoFormatter.timeZone = calendar.timeZone
        return isoFormatter.string(from: date)
    }

    /// Hard ceiling on how far ahead anything can be asked. An agent can
    /// enumerate a window cheaply in a way a person emailing can't.
    public static let maximumHorizonDays = 90
}

extension DayAvailability {
    /// Reduce to the publishable projection. Reads `clientLabel` and the
    /// coarse available flag; everything else about the day stays here.
    public func publicProjection(calendar: Calendar = .current) -> PublicDay {
        let iso = PublicAvailability.isoFormatter
        let weekday = PublicAvailability.weekdayFormatter
        iso.calendar = calendar
        iso.timeZone = calendar.timeZone
        weekday.calendar = calendar
        weekday.timeZone = calendar.timeZone

        return PublicDay(
            date: iso.string(from: date),
            weekday: weekday.string(from: date),
            status: clientLabel,
            available: kind.isAvailable
        )
    }
}
