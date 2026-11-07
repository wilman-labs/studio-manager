import EventKit
import Foundation
import StudioManagerKit

// MCP server for Studio Manager, speaking JSON-RPC over stdio.
//
// Launched by an MCP client such as Claude Desktop; not run by hand. It
// answers only whether a day is free. See PublicDay for why the diary itself
// has no route out.

if CommandLine.arguments.contains("--version") {
    print(AppVersion.current)
    exit(0)
}

let store = EKEventStore()
let server: Server
if SyntheticDiary.isEnabled {
    // No name either: the synthetic run reads nothing of the real setup.
    server = Server(service: AvailabilityService(holds: { .standard },
                                                 makeSource: { SyntheticDiary.source() }),
                    ownerName: nil,
                    holds: .standard,
                    prepare: {})
} else {
    server = Server(
        service: AvailabilityService(
            holds: { TierMappingStore.shared.holdWording(for: TierMappingStore.shared.load()) },
            makeSource: { try EventKitEventSource.forAnswering(store: store, mappingStore: .shared) }
        ),
        ownerName: TierMappingStore.shared.loadOwnerName(),
        // The tool descriptions are fixed at launch, like the name. The
        // statuses themselves are worded fresh with every answer.
        holds: TierMappingStore.shared.holdWording(for: TierMappingStore.shared.load()),
        prepare: {
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                _ = try? await EventKitCalendarSource(store: store).requestAccess()
            }
        }
    )
}

JSONRPC.log("started, \(Server.protocolVersion)")
if SyntheticDiary.isEnabled {
    JSONRPC.log("*** SMCP_FAKE_DIARY=1: answers are synthetic, not from any real calendar ***")
}

while let line = readLine(strippingNewline: true) {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { continue }

    guard let data = trimmed.data(using: .utf8),
          let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let method = message["method"] as? String
    else {
        JSONRPC.log("ignored a line that wasn't a JSON-RPC request")
        continue
    }

    let params = message["params"] as? [String: Any] ?? [:]
    let result = await server.handle(method: method, params: params)

    // No id means a notification, which takes no reply at all. Sending one
    // is a protocol error.
    guard let id = message["id"] else {
        if case .failure(let error) = result {
            JSONRPC.log("notification '\(method)' failed: \(error.message)")
        }
        continue
    }

    switch result {
    case .success(let payload): JSONRPC.reply(id: id, result: payload)
    case .failure(let error):   JSONRPC.reply(id: id, error: error)
    }
}

JSONRPC.log("stdin closed, exiting")
