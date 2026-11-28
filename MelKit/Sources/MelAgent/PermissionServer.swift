import Foundation
import Network
import Synchronization
import MelSpec

/// Mel's side of `--permission-prompt-tool` (OQ #40): an MCP server over Streamable HTTP on 127.0.0.1 with one
/// tool, `approve`. Claude Code calls it for anything its allow rules don't cover and waits for the reply, kept
/// alive by a progress note every 30 s (real run 2026-11-28: 7 minutes; fixture `permission-mcp`). Each
/// response closes its connection. The URL has a random path, so only the run it was given to can ask.
final class PermissionServer: Sendable {
    static let tool = "mcp__mel__approve"

    private let listener: NWListener
    private let path = "/" + UUID().uuidString
    private let ask: @Sendable (PermissionAsk) async -> Bool
    private let keepAlive: Duration
    private let asks = Mutex(0)
    private let port = Mutex<UInt16>(0)

    var url: URL { URL(string: "http://127.0.0.1:\(port.withLock { $0 })\(path)")! }

    /// True while an ask waits for the user: the runner's no-output watchdog holds off.
    var isWaiting: Bool { asks.withLock { $0 > 0 } }

    init(keepAlive: Duration = .seconds(30), ask: @escaping @Sendable (PermissionAsk) async -> Bool) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
        self.keepAlive = keepAlive
        self.ask = ask
    }

    /// Listens; returns once the port is known.
    func start() async throws {
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let once = Mutex(Optional(continuation))
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready: once.withLock { $0.take() }?.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error): once.withLock { $0.take() }?.resume(throwing: error)
                default: break
                }
            }
            listener.newConnectionHandler = { [self] connection in
                connection.start(queue: .global())
                receive(connection, buffer: Data())
            }
            listener.start(queue: .global())
        }
        self.port.withLock { $0 = port }
    }

    func stop() { listener.cancel() }

    // MARK: HTTP

    /// Reads one request: the head up to the blank line, then `Content-Length` bytes.
    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, isComplete, error in
            let buffer = buffer + (data ?? Data())
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                let length = head.dropFirst().compactMap { line -> Int? in
                    let parts = line.split(separator: ":", maxSplits: 1)
                    return parts.count == 2 && parts[0].lowercased() == "content-length" ? Int(parts[1].trimmingCharacters(in: .whitespaces)) : nil
                }.first ?? 0
                let body = Data(buffer[end.upperBound...])
                if body.count >= length {
                    let line = head.first?.split(separator: " ").map(String.init) ?? []
                    Task { await respond(connection, method: line.first ?? "", target: line.count > 1 ? line[1] : "", body: body.prefix(length)) }
                    return
                }
            }
            if isComplete || error != nil { connection.cancel(); return }
            receive(connection, buffer: buffer)
        }
    }

    private func respond(_ connection: NWConnection, method: String, target: String, body: Data) async {
        // GET opens Claude Code's server-to-client stream, which Mel doesn't use.
        guard target == path else { return Self.send(connection, status: "404 Not Found") }
        guard method == "POST" else { return Self.send(connection, status: method == "DELETE" ? "200 OK" : "405 Method Not Allowed") }
        guard let message = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let id = message["id"] else {
            return Self.send(connection, status: "202 Accepted")   // a notification
        }
        let params = message["params"] as? [String: Any] ?? [:]
        switch message["method"] as? String {
        case "initialize":
            Self.send(connection, json: Self.reply(id, ["protocolVersion": params["protocolVersion"] ?? "2025-11-25", "capabilities": ["tools": [:]],
                                                        "serverInfo": ["name": "mel", "version": "1"]]))
        case "tools/list":
            Self.send(connection, json: Self.reply(id, ["tools": [[
                "name": "approve", "description": "Asks the user in Mel.",
                "inputSchema": ["type": "object", "required": ["tool_name", "input"],
                                "properties": ["tool_name": ["type": "string"], "input": ["type": "object"], "tool_use_id": ["type": "string"]]],
            ]]]))
        case "tools/call":
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            let input = arguments["input"] as? [String: Any] ?? [:]
            let request = Self.ask(tool: arguments["tool_name"] as? String ?? "", input: input, id: arguments["tool_use_id"] as? String ?? UUID().uuidString)
            let token = ((params["_meta"] as? [String: Any])?["progressToken"]).flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .fragmentsAllowed) }
            connection.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n".utf8), completion: .idempotent)
            let allowed = await waitForUser(request, connection: connection, token: token)
            let decision: [String: Any] = allowed ? ["behavior": "allow", "updatedInput": input]
                : ["behavior": "deny", "message": "The user said no in Mel. Don't try another way around it; say in your report what you needed and why."]
            let text = String(decoding: (try? JSONSerialization.data(withJSONObject: decision)) ?? Data(), as: UTF8.self)
            connection.send(content: Self.event(Self.reply(id, ["content": [["type": "text", "text": text]]])), completion: .contentProcessed { _ in connection.cancel() })
        default:
            Self.send(connection, json: Self.reply(id, [:]))
        }
    }

    /// The user's answer; meanwhile a progress note every `keepAlive`, so Claude Code's tool timeout doesn't run out.
    private func waitForUser(_ request: PermissionAsk, connection: NWConnection, token: Data?) async -> Bool {
        asks.withLock { $0 += 1 }
        defer { asks.withLock { $0 -= 1 } }
        let pings = Task { [keepAlive] in
            var waited = 0
            while true {
                try await Task.sleep(for: keepAlive)
                waited += 1
                guard let token else { continue }
                let note = #"{"jsonrpc":"2.0","method":"notifications/progress","params":{"progressToken":"#
                    + String(decoding: token, as: UTF8.self) + #","progress":\#(waited),"message":"Waiting for the user in Mel"}}"#
                connection.send(content: Data("event: message\ndata: \(note)\n\n".utf8), completion: .idempotent)
            }
        }
        defer { pings.cancel() }
        return await ask(request)
    }

    /// What Claude Code asks for, with the allow rule that covers exactly it. Paths are absolute (`//…`), like the run's rules.
    static func ask(tool: String, input: [String: Any], id: String) -> PermissionAsk {
        let detail = input["command"] as? String ?? input["file_path"] as? String ?? input["path"] as? String ?? ""
        let rule = detail.isEmpty ? tool : tool == "Bash" ? "Bash(\(detail))" : "\(tool)(/\(detail))"
        return PermissionAsk(id: id, tool: tool, detail: detail, rule: rule)
    }

    private static func reply(_ id: Any, _ result: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    private static func event(_ message: [String: Any]) -> Data {
        Data("event: message\ndata: ".utf8) + ((try? JSONSerialization.data(withJSONObject: message)) ?? Data()) + Data("\n\n".utf8)
    }

    private static func send(_ connection: NWConnection, status: String) {
        connection.send(content: Data("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8),
                        completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func send(_ connection: NWConnection, json: [String: Any]) {
        let body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        connection.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8) + body,
                        completion: .contentProcessed { _ in connection.cancel() })
    }
}
