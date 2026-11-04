import Foundation

/// A tool call's arguments, read strictly.
///
/// A wrong type or a misspelt name is refused rather than falling back to a
/// default. Falling back answers a different question from the one asked, and
/// the caller has no way to tell: a numeric `start` would get an answer about
/// today.
public struct ToolArguments {
    private let values: [String: Any]

    /// `raw` is the decoded JSON value. A JSON null counts as leaving the
    /// argument out.
    public init(_ raw: Any?, allowed: Set<String>) throws {
        guard let raw, !(raw is NSNull) else {
            values = [:]
            return
        }
        guard let dictionary = raw as? [String: Any] else {
            throw AvailabilityService.Failure.badArgument("Arguments must be an object.")
        }
        if let unknown = dictionary.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw AvailabilityService.Failure.badArgument("Unknown argument '\(unknown)'.")
        }
        values = dictionary.filter { !($0.value is NSNull) }
    }

    public func string(_ name: String) throws -> String? {
        guard let value = values[name] else { return nil }
        guard let string = value as? String else { throw wrongType(name, "a string") }
        return string
    }

    public func int(_ name: String) throws -> Int? {
        guard let value = values[name] else { return nil }
        // JSON booleans also decode to NSNumber, so `true` would otherwise read as 1.
        guard let number = value as? NSNumber, !Self.isBoolean(number), let int = number as? Int else {
            throw wrongType(name, "a whole number")
        }
        return int
    }

    public func bool(_ name: String) throws -> Bool? {
        guard let value = values[name] else { return nil }
        guard let number = value as? NSNumber, Self.isBoolean(number) else {
            throw wrongType(name, "true or false")
        }
        return number.boolValue
    }

    private func wrongType(_ name: String, _ expected: String) -> AvailabilityService.Failure {
        .badArgument("'\(name)' must be \(expected).")
    }

    private static func isBoolean(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }
}
