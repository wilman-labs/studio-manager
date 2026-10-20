import Foundation

struct JSONRPCError: Error {
    let code: Int
    let message: String
}

enum JSONRPC {
    /// Writes one message to stdout, newline delimited.
    ///
    /// stdout is the protocol channel and nothing else may go there: a stray
    /// print would be parsed as a message and break the session. Diagnostics
    /// go to stderr via `log`.
    static func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message, options: [.sortedKeys]),
              var line = String(data: data, encoding: .utf8)
        else { return }
        line.append("\n")
        FileHandle.standardOutput.write(Data(line.utf8))
    }

    static func log(_ text: String) {
        FileHandle.standardError.write(Data("[smcp] \(text)\n".utf8))
    }

    static func reply(id: Any, result: [String: Any]) {
        send(["jsonrpc": "2.0", "id": id, "result": result])
    }

    static func reply(id: Any, error: JSONRPCError) {
        send(["jsonrpc": "2.0", "id": id,
              "error": ["code": error.code, "message": error.message]])
    }
}
