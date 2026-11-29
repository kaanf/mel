import Foundation
import MelSpec
import Testing
@testable import MelAgent

struct CodexTests {
    let folder = URL(fileURLWithPath: "/tmp/project")

    func events(_ name: String, _ codex: Codex = Codex()) throws -> [AgentEvent] {
        try fixtureText(name).split(separator: "\n").flatMap { codex.parse(line: $0) }
    }

    @Test func testsRunWritesInTheProjectWithoutTheUsersPlugins() {
        var request = AgentRequest(prompt: "x", workingDirectory: folder, persistSession: false, build: BuildAccess(folders: [], commands: []), effort: .low)
        request.codexModel = .sol
        let args = Codex().arguments(for: request)
        #expect(args.starts(with: ["exec", "--json", "--skip-git-repo-check", "-s", "workspace-write"]))
        #expect(args.contains("plugins") && args.contains("hooks") && args.contains("apps"))
        #expect(args.containsSequence(["-m", "gpt-6.2-sol"]))
        #expect(args.containsSequence(["-c", #"model_reasoning_effort="low""#]))
        #expect(args.suffix(2) == ["--ephemeral", "-"])
    }

    @Test func otherRunsOnlyRead() {
        let args = Codex().arguments(for: AgentRequest(prompt: "x", workingDirectory: folder, persistSession: true))
        #expect(args.containsSequence(["-s", "read-only"]))
        #expect(!args.contains("--ephemeral"))
    }

    @Test func environmentLeavesTheAPIKeyOut() {
        #expect(Set(Codex().environment(path: "/bin").keys) == ["HOME", "USER", "PATH", "TERM", "NO_COLOR"])
    }

    @Test func testsRunFixture() throws {
        let events = try events("codex-0.172.0-tests-run.jsonl")
        #expect(events.first == .session("01a2256d-912c-7272-bdcf-b0d3a0ba502c"))
        #expect(events.contains(.step("run node --test tests/math.test.js")))
        #expect(events.contains(.step("write tests/math.test.js")))
        // 133140 input − 105728 cached + 239 output.
        #expect(events.contains(.usage(tokens: 27_651)))
        #expect(events.last == .done(result: "DONE"))
    }

    @Test func unknownModelFails() throws {
        let events = try events("codex-0.172.0-unknown-model.jsonl")
        #expect(events.contains(.failed(.crashed("The 'no-such-model' model is not supported when using Codex with a ChatGPT account."))))
        #expect(!events.contains { if case .done = $0 { true } else { false } })
    }

    @Test func detection() {
        #expect(Codex.version(from: "codex-cli 0.172.0\n") == "0.172.0")
        #expect(Codex.isSignedIn(loginStatus: "Logged in using ChatGPT\n"))
        #expect(!Codex.isSignedIn(loginStatus: "Logged in using an API key - sk-…\n"))
        #expect(!Codex.isSignedIn(loginStatus: "Not logged in\n"))
    }
}

extension Array where Element: Equatable {
    func containsSequence(_ part: [Element]) -> Bool {
        guard part.count <= count else { return false }
        return indices.dropLast(part.count - 1).contains { Array(self[$0..<$0 + part.count]) == part }
    }
}
