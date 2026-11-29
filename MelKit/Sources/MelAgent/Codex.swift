import Foundation
import MelSpec
import Synchronization

/// Codex CLI for a task's tests (OQ #55), verified on codex-cli 0.172.0 (fixtures `codex-0.172.0-*`).
/// `codex exec --json` streams one event per line; the reply is the last agent message.
public final class Codex: AgentAdapter {
    /// The last agent message of the run going on: `turn.completed` carries no text.
    private let reply = Mutex("")

    public init() {}

    // MARK: Detection

    public func detect(extraPaths: [String]) async -> AgentStatus {
        let path = (await ShellPath.loginPATH().split(separator: ":").map(String.init) + extraPaths).joined(separator: ":")
        guard let executable = ShellPath.find("codex", in: path.split(separator: ":").map(String.init)) else { return .missing }
        let environment = environment(path: path)
        guard let version = await Subprocess.run(executable, ["--version"], environment: environment),
              version.status == 0, let number = Self.version(from: version.stdout) else {
            return .broken("`codex --version` failed.")
        }
        let login = await Subprocess.run(executable, ["login", "status"], environment: environment, stderr: true)
        return Self.isSignedIn(loginStatus: login?.stdout ?? "") ? .ready(executable: executable, version: number) : .notSignedIn(executable: executable)
    }

    /// "codex-cli 0.172.0" → "0.172.0"
    static func version(from output: String) -> String? {
        output.split(whereSeparator: \.isWhitespace).last.map(String.init)
    }

    /// Signed in with ChatGPT. An API key counts as signed out: Mel never bills an API.
    static func isSignedIn(loginStatus: String) -> Bool {
        loginStatus.contains("Logged in using ChatGPT")
    }

    public func loginCommand(executable: URL) -> String {
        "\(ClaudeCode.shellQuoted(executable.path)) login"
    }

    // MARK: Invocation

    /// Writes only in the project (`workspace-write`) for a build run, else reads only. The user's own
    /// plugins, hooks and apps stay off: they cost tokens and could act outside the run (real run 2026-11-29).
    public func arguments(for request: AgentRequest) -> [String] {
        var arguments = ["exec", "--json", "--skip-git-repo-check",
                         "-s", request.build != nil ? "workspace-write" : "read-only",
                         "--disable", "plugins", "--disable", "hooks", "--disable", "apps", "--disable", "browser_use", "--disable", "computer_use"]
        if let model = request.codexModel { arguments += ["-m", model.rawValue] }
        if let effort = request.effort { arguments += ["-c", "model_reasoning_effort=\"\(effort.rawValue)\""] }
        if !request.persistSession { arguments.append("--ephemeral") }
        return arguments + ["-"]
    }

    /// Allowlist only: OPENAI_API_KEY would switch to API billing.
    public func environment(path: String) -> [String: String] {
        ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": path, "TERM": "dumb", "NO_COLOR": "1"]
    }

    // MARK: Stream

    public func parse(line: Substring) -> [AgentEvent] {
        guard let record = try? JSONDecoder().decode(Record.self, from: Data(line.utf8)) else { return [] }
        switch record.type {
        case "thread.started":
            reply.withLock { $0 = "" }
            return record.thread_id.map { [.session($0)] } ?? []
        case "item.started":
            guard let item = record.item else { return [] }
            switch item.type {
            case "command_execution": return [.step("run \(Self.command(item.command ?? ""))")]
            case "file_change": return (item.changes ?? []).map { .step("\($0.kind == "add" ? "write" : "edit") \(ClaudeCode.shortPath($0.path))") }
            default: return []
            }
        case "item.completed":
            guard let item = record.item, item.type == "agent_message", let text = item.text else { return [] }
            reply.withLock { $0 = text }
            return [.text(text + "\n")]
        case "turn.completed":
            // Output + uncached input, as for Claude Code (OQ #26).
            let usage = record.usage.map { [AgentEvent.usage(tokens: $0.output_tokens + max(0, $0.input_tokens - ($0.cached_input_tokens ?? 0)))] } ?? []
            return usage + [.done(result: reply.withLock { $0 })]
        case "turn.failed", "error":
            return [.failed(Self.reason(for: record.error?.message ?? record.message ?? "Codex failed."))]
        default:
            return []
        }
    }

    static func reason(for message: String) -> StopReason {
        let lowered = message.lowercased()
        if lowered.contains("usage limit") || lowered.contains("rate limit") { return .usageLimit(resetsAt: nil) }
        if lowered.contains("not logged in") || lowered.contains("login") && lowered.contains("required") { return .signedOut }
        return .crashed(message)
    }

    /// `/bin/zsh -lc 'node --test x'` → `node --test x`
    static func command(_ command: String) -> String {
        guard let range = command.range(of: " -lc ") else { return command }
        return String(command[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
    }

    struct Record: Decodable {
        var type: String
        var thread_id: String?
        var item: Item?
        var usage: Usage?
        var error: Message?
        var message: String?

        struct Item: Decodable { var type: String; var text: String?; var command: String?; var changes: [Change]? }
        struct Change: Decodable { var path: String; var kind: String }
        struct Usage: Decodable { var input_tokens: Int; var cached_input_tokens: Int?; var output_tokens: Int }
        struct Message: Decodable { var message: String }
    }
}
