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
    /// How many days ahead anything can be asked about, counting today. An
    /// agent can enumerate a window cheaply in a way a person emailing can't.
    public static let maximumHorizonDays = 90

    /// Parse an ISO yyyy-MM-dd day. Returns nil for anything that isn't exactly
    /// one, so a malformed request is refused. DateFormatter on its own rolls an
    /// impossible date forward, reading 2027-02-31 as 3 March, so the result has
    /// to format back to what was asked for.
    public static func date(fromISO string: String, calendar: Calendar = .current) -> Date? {
        let formatter = formatter("yyyy-MM-dd", calendar: calendar)
        guard let date = formatter.date(from: string),
              formatter.string(from: date) == string
        else { return nil }
        return calendar.startOfDay(for: date)
    }

    static func formatter(_ format: String, calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}

extension DayAvailability {
    /// Reduce to the publishable projection. Reads `clientLabel` and the
    /// coarse available flag; everything else about the day stays here.
    public func publicProjection(calendar: Calendar = .current) -> PublicDay {
        PublicDay(
            date: PublicAvailability.formatter("yyyy-MM-dd", calendar: calendar).string(from: date),
            weekday: PublicAvailability.formatter("EEEE", calendar: calendar).string(from: date),
            status: clientLabel,
            available: kind.isAvailable
        )
    }
}
