import Foundation
import MelSpec
import Synchronization
import Testing
@testable import MelAgent

/// Replays the requests Claude Code 2.1.311 sent to `--permission-prompt-tool` (fixture `permission-mcp`).
struct PermissionServerTests {
    func requests() throws -> [Data] {
        try fixtureText("claude-2.1.311-permission-mcp.jsonl").split(separator: "\n").map { Data($0.utf8) }
    }

    func post(_ body: Data, to url: URL) async throws -> (status: Int, text: String) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data, as: UTF8.self))
    }

    /// The tools/call answer: the JSON in the last event's text content.
    func decision(_ text: String) throws -> [String: Any] {
        let line = try #require(text.components(separatedBy: "\n").last { $0.hasPrefix("data: ") })
        let message = try #require(JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any])
        let content = try #require(((message["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String)
        return try #require(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
    }

    @Test func answersTheHandshakeAndListsApprove() async throws {
        let server = try PermissionServer { _ in true }
        try await server.start()
        defer { server.stop() }
        let lines = try requests()
        #expect(try await post(lines[0], to: server.url).status == 200)   // server/discover
        #expect(try await post(lines[1], to: server.url).text.contains(#""protocolVersion":"2025-11-25""#))
        #expect(try await post(lines[2], to: server.url).status == 202)   // notifications/initialized
        #expect(try await post(lines[3], to: server.url).text.contains(#""name":"approve""#))
    }

    @Test func allowsWithTheInputItWasGiven() async throws {
        let asked = Mutex<[PermissionAsk]>([])
        let server = try PermissionServer { ask in asked.withLock { $0.append(ask) }; return true }
        try await server.start()
        defer { server.stop() }
        let reply = try await post(requests()[4], to: server.url)
        #expect(asked.withLock { $0 } == [PermissionAsk(id: "toolu_01YDGBHRrhD6XFygHpsrRfv6", tool: "Bash", detail: "echo hi > made-by-bash.txt", rule: "Bash(echo hi > made-by-bash.txt)")])
        let decision = try decision(reply.text)
        #expect(decision["behavior"] as? String == "allow")
        #expect((decision["updatedInput"] as? [String: Any])?["command"] as? String == "echo hi > made-by-bash.txt")
    }

    /// A slow answer streams progress notes with Claude Code's token, then the deny.
    @Test func keepsTheCallAliveThenDenies() async throws {
        let server = try PermissionServer(keepAlive: .milliseconds(50)) { _ in
            try? await Task.sleep(for: .milliseconds(180))
            return false
        }
        try await server.start()
        defer { server.stop() }
        let text = try await post(requests()[4], to: server.url).text
        #expect(text.contains(#""method":"notifications/progress","params":{"progressToken":2"#))
        #expect(try decision(text)["behavior"] as? String == "deny")
        #expect(!server.isWaiting)
    }

    @Test func refusesAnotherPath() async throws {
        let server = try PermissionServer { _ in true }
        try await server.start()
        defer { server.stop() }
        let other = URL(string: "http://127.0.0.1:\(server.url.port!)/mcp")!
        #expect(try await post(requests()[4], to: other).status == 404)
    }

    @Test func fileToolsGetAnAbsoluteRule() {
        let ask = PermissionServer.ask(tool: "Write", input: ["file_path": "/Users/me/app/package.json"], id: "t")
        #expect(ask.rule == "Write(//Users/me/app/package.json)")
        #expect(ask.isProtected(root: "/Users/me/app") == false)
        #expect(PermissionServer.ask(tool: "Edit", input: ["file_path": "/Users/me/app/specs/x/TASKS.md"], id: "t").isProtected(root: "/Users/me/app"))
        #expect(PermissionServer.ask(tool: "Write", input: ["file_path": "/Users/me/app//specs/x/TASKS.md"], id: "t").isProtected(root: "/Users/me/app/"))
        #expect(AllowedRule.label("Bash(pnpm install)") == "pnpm install")
        #expect(AllowedRule.label(ask.rule) == "Write app/package.json")
    }
}
