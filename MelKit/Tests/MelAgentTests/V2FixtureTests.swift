import Foundation
import Testing
@testable import MelAgent
import MelSpec

/// v2 runs of core's prompts, recorded with docs/research/v2-prompts/. Checks the stream and the
/// JSON keys only; core's decoders (`ProjectContext.decode`, `AnalyzeResult.decode`, …) get their own tests.
struct V2FixtureTests {
    let claude = ClaudeCode()

    func events(_ name: String) throws -> [AgentEvent] {
        try fixtureText("claude-2.1.311-\(name).jsonl").split(separator: "\n").flatMap { claude.parse(line: $0) }
    }

    func result(_ name: String) throws -> String {
        let events = try events(name)
        guard case .done(let result) = events.last else { throw Failure.noResult }
        #expect(events.map { if case .text(let t) = $0 { t } else { "" } }.joined() == result)
        return result
    }

    /// The reply's outermost `{…}`: analyze came back inside a ```json fence once.
    func object(_ name: String) throws -> [String: Any] {
        let reply = try result(name)
        let start = try #require(reply.firstIndex(of: "{")), end = try #require(reply.lastIndex(of: "}"))
        return try #require(JSONSerialization.jsonObject(with: Data(reply[start...end].utf8)) as? [String: Any])
    }

    enum Failure: Error { case noResult }

    @Test func projectContext() throws {
        let context = try object("project-context")
        #expect(Set(context.keys) == ["product", "tech", "structure", "principles", "read", "sources"])
        let structure = try #require(context["structure"] as? String)
        #expect(structure.contains("## Modules\n\n- FocusTimer — Sources/FocusTimer\n- TimerCore — Sources/TimerCore"))
    }

    @Test func intake() throws {
        let intake = try object("intake")
        let questions = try #require(intake["questions"] as? [[String: Any]])
        #expect((1...3).contains(questions.count))
        for question in questions {
            #expect(Set(question.keys) == ["id", "title", "why", "shapes", "options"])
        }
        let coverage = try #require(intake["coverage"] as? [[String: String]])
        #expect(coverage.allSatisfy { ["covered", "asking", "notYet", "later"].contains($0["state"]) })
    }

    /// Since 0.5 a draft carries no step markers; the trailer is the only comment Mel takes out.
    @Test func draftWithTrailer() throws {
        let draft = try result("draft")
        #expect(draft.hasPrefix("# Requirements\n"))
        #expect(!draft.contains("mel:step"))
        let trailer = try #require(draft.firstMatch(of: #/<!-- mel:questions\n(.*)\n-->$/#.dotMatchesNewlines()))
        let questions = try #require(JSONSerialization.jsonObject(with: Data(trailer.1.utf8)) as? [[String: Any]])
        #expect((1...3).contains(questions.count))
        #expect(questions.allSatisfy { $0["shapes"] == nil })  // left out; DraftText.questions defaults it to the file's kind
    }

    @Test func analyze() throws {
        // Contradictions only (8.3): coverage, stats and missing tasks are Mel's own checks.
        let analysis = try object("analyze")
        #expect(Set(analysis.keys) == ["issues"])
        let issues = try #require(analysis["issues"] as? [[String: Any]])
        #expect(issues.allSatisfy { Set($0.keys) == ["id", "location", "text", "ids", "actions"] })
        #expect(issues.allSatisfy { ($0["actions"] as? [Any])?.count == 2 })
    }

    /// Recorded with `allowsTools: false` (`--tools ""`): files are inline, so one turn and no steps.
    /// Change runs have the conversation's tools now (`resumed-change`); these keep their reply shape.
    @Test func analyzeAndChangeRunWithoutTools() throws {
        for name in ["analyze", "revise", "change"] {
            #expect(try fixtureText("claude-2.1.311-\(name).jsonl").contains(#""tools":[]"#))
            #expect(try events(name).allSatisfy { if case .step = $0 { false } else { true } })
        }
    }

    /// `result.usage` of a patch run: output 1364 + input 2 + cache creation 2957; its 649 cache-read tokens don't count (OQ #26).
    @Test func usageCountsOutputAndUncachedInput() throws {
        let events = try events("revise")
        #expect(events.dropLast().last == .usage(tokens: 4_323, output: 1_364, cacheWrite: 2_957))
        #expect(events.count { if case .usage = $0 { true } else { false } } == 1)
    }

    /// A change resumed in the spec's conversation (Opus, Read/Glob/Grep, as on every turn), its file
    /// only named: the edit is placed from what the conversation holds, and the earlier turn is read
    /// from the cache (10,439 tokens), so only output 82 + input 4 + cache creation 1,515 count.
    @Test func resumedChangeReadsTheConversationFromTheCache() throws {
        #expect(try fixtureText("claude-2.1.311-resumed-change.jsonl").contains(#""tools":["Glob","Grep","Read"]"#))
        let events = try events("resumed-change")
        #expect(events.dropLast().last == .usage(tokens: 1_601, output: 82, cacheWrite: 1_515))
        let change = try Change.decode(try result("resumed-change"))
        #expect(change.edits.map(\.file) == [.requirements])
        #expect(change.edits.first?.old == "THE APP SHALL open Terminal with Claude Code's own login command.")
    }

    /// Attachments under specs/<slug>/.mel/attachments/ open with Read under the read-only flags, images included.
    @Test func attachmentsAreReadable() throws {
        let events = try events("attachments")
        #expect(events.contains(.step("read attachments/crash.log")))
        #expect(events.contains(.step("read attachments/shot.png")))
        #expect(try result("attachments").contains("token expired (code 4012)"))
    }

    /// A build run (OQ #40): Write in the task's folder, the check and `git commit` allowed; a `mkdir`
    /// through Bash refused and reported in `permission_denials`; the report is the reply's last JSON object.
    @Test func buildRunStepsDenialsAndReport() throws {
        let events = try events("build-run")
        let steps = events.compactMap { if case .step(let step) = $0 { step } else { nil } }
        #expect(steps.contains("write greet/hello.txt"))
        #expect(steps.contains("run sh check.sh"))
        let denied = events.compactMap { if case .denied(let list) = $0 { list } else { nil } }.first
        #expect(denied?.count == 1)
        #expect(denied?.first?.hasPrefix("Bash: mkdir -p greet") == true)
        guard case .done(let reply) = events.last else { Issue.record("no result"); return }
        #expect(reply.contains(#""refused""#))
    }
}
