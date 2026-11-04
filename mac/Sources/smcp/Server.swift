import Foundation
import StudioManagerKit

/// Minimal MCP server over stdio.
///
/// Read-only by design. Tools are named so that a future write tool
/// (`hold_day`) sits beside these rather than replacing one, and so a client
/// can tell at a glance which calls change something: nothing here does.
struct Server {
    static let protocolVersion = "2025-06-18"
    static let name = "studio-manager"
    static let version = AppVersion.current

    private let service: AvailabilityService
    /// Runs before any tool call. Asks for calendar access on a real run; does
    /// nothing against the synthetic diary, which reads no calendar.
    private let prepare: () async -> Void

    init(service: AvailabilityService, prepare: @escaping () async -> Void) {
        self.service = service
        self.prepare = prepare
    }

    // MARK: - Tool catalogue

    var tools: [[String: Any]] {
        [
            [
                "name": "get_availability",
                "description": """
                    Which days David Wilman is free to shoot, over a date range. \
                    Returns one entry per working day with its weekday and status. \
                    Statuses are: Available; Available (2nd optioned), meaning \
                    bookable but another client has pencilled it; Unavailable; and \
                    Unavailable (1st optioned), meaning held for another client. \
                    Never returns what is in the diary, only whether a day is free.
                    """,
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "start": [
                            "type": "string",
                            "description": "First day, yyyy-MM-dd. Defaults to today. Earlier dates are clamped to today. A date more than \(PublicAvailability.maximumHorizonDays) days ahead is refused.",
                        ],
                        "days": [
                            "type": "integer",
                            "description": "How many days to cover from the start, 1 to \(PublicAvailability.maximumHorizonDays). Defaults to 14. The answer stops \(PublicAvailability.maximumHorizonDays) days from today, so it can be shorter than asked.",
                            "minimum": 1,
                            "maximum": PublicAvailability.maximumHorizonDays,
                        ],
                        "include_weekends": [
                            "type": "boolean",
                            "description": "Include Saturday and Sunday. Defaults to false: the working week is Monday to Friday.",
                        ],
                    ],
                    "additionalProperties": false,
                ],
            ],
            [
                "name": "find_free_days",
                "description": """
                    The next few days David Wilman could take a booking, soonest \
                    first. Use this for "when is the next free day?" rather than \
                    fetching a range and filtering it. Includes days marked \
                    2nd optioned, which are still bookable.
                    """,
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "count": [
                            "type": "integer",
                            "description": "How many free days to return, 1 to \(AvailabilityService.maximumFreeDays). Defaults to 5.",
                            "minimum": 1,
                            "maximum": AvailabilityService.maximumFreeDays,
                        ],
                        "start": [
                            "type": "string",
                            "description": "Look from this day onward, yyyy-MM-dd. Defaults to today. A date more than \(PublicAvailability.maximumHorizonDays) days ahead is refused.",
                        ],
                        "include_weekends": [
                            "type": "boolean",
                            "description": "Include Saturday and Sunday. Defaults to false.",
                        ],
                    ],
                    "additionalProperties": false,
                ],
            ],
        ]
    }

    // MARK: - Dispatch

    func handle(method: String, params: [String: Any]) async -> Result<[String: Any], JSONRPCError> {
        switch method {
        case "initialize":
            return .success([
                "protocolVersion": Self.protocolVersion,
                "capabilities": ["tools": [:] as [String: Any]],
                "serverInfo": ["name": Self.name, "version": Self.version],
                "instructions": """
                    Reports David Wilman's studio availability. It can say whether a \
                    day is free and whether it is optioned, and nothing else: event \
                    names, clients and personal commitments are not available \
                    through this server and asking for them will not produce them. \
                    Dates and weekdays are computed here, so use the weekday given \
                    with each date rather than working it out.
                    """,
            ])

        case "ping":
            return .success([:])

        case let m where m.hasPrefix("notifications/"):
            // Notifications carry no id and take no reply. Accepted rather
            // than rejected so a routine one doesn't read as a failure in
            // the log.
            return .success([:])

        case "tools/list":
            return .success(["tools": tools])

        case "tools/call":
            let name = params["name"] as? String ?? ""
            return await call(name, params["arguments"])

        default:
            return .failure(JSONRPCError(code: -32601, message: "Unknown method '\(method)'"))
        }
    }

    private func call(_ name: String, _ rawArguments: Any?) async -> Result<[String: Any], JSONRPCError> {
        do {
            let days: [PublicDay]
            switch name {
            case "get_availability":
                let args = try ToolArguments(rawArguments, allowed: ["start", "days", "include_weekends"])
                let start = try args.string("start")
                let requested = try args.int("days") ?? 14
                let weekends = try args.bool("include_weekends") ?? false
                await prepare()
                days = try service.days(fromISO: start, days: requested, includeWeekends: weekends)
            case "find_free_days":
                let args = try ToolArguments(rawArguments, allowed: ["count", "start", "include_weekends"])
                let count = try args.int("count") ?? 5
                let start = try args.string("start")
                let weekends = try args.bool("include_weekends") ?? false
                await prepare()
                days = try service.freeDays(count: count, fromISO: start, includeWeekends: weekends)
            default:
                return .failure(JSONRPCError(code: -32602, message: "Unknown tool '\(name)'"))
            }
            return .success(Self.toolResult(days))
        } catch {
            // A tool-level failure, not a protocol one, so the model can read
            // it and tell the user what to do.
            return .success([
                "isError": true,
                "content": [["type": "text", "text": error.localizedDescription]],
            ])
        }
    }

    /// Both a readable rendering and the structured rows, so a model can quote
    /// it directly or work with the fields.
    static func toolResult(_ days: [PublicDay]) -> [String: Any] {
        let text: String
        if days.isEmpty {
            text = "No working days in that range."
        } else {
            text = days.map { "\($0.date) (\($0.weekday)): \($0.status)" }
                .joined(separator: "\n")
        }
        let rows = days.map {
            ["date": $0.date, "weekday": $0.weekday,
             "status": $0.status, "available": $0.available] as [String: Any]
        }
        return [
            "content": [["type": "text", "text": text]],
            "structuredContent": ["days": rows],
        ]
    }
}
