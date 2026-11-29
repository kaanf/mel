import Foundation
import MelSpec

public struct AgentRequest: Sendable {
    public var prompt: String                // sent on stdin
    public var workingDirectory: URL         // project folder (parent of specs/)
    public var resumeSessionID: String?
    public var persistSession: Bool          // false → --no-session-persistence
    public var systemPrompt: String?         // stage contract → --append-system-prompt
    public var allowsTools: Bool             // false: files are inline (analyze, impact), no Read/Glob/Grep
    /// A build run (OQ #40): may also change files in `folders` and run `commands`; nothing else.
    public var build: BuildAccess?
    /// nil: the user's own Claude Code default.
    public var model: AgentModel?
    /// Codex's `--model` (OQ #55); Claude Code uses `model`.
    public var codexModel: CodexModel?
    /// nil: the model's own default effort.
    public var effort: AgentEffort?
    /// A build run asks the user through this for what its rules don't allow (OQ #40); nil refuses it.
    public var ask: (@Sendable (PermissionAsk) async -> Bool)?
    /// Set by the runner: where `ask` is served for Claude Code's `--permission-prompt-tool`.
    public var permissionServer: URL?

    public init(prompt: String, workingDirectory: URL, resumeSessionID: String? = nil, persistSession: Bool,
                systemPrompt: String? = nil, allowsTools: Bool = true, build: BuildAccess? = nil, model: AgentModel? = .opus, effort: AgentEffort? = nil,
                ask: (@Sendable (PermissionAsk) async -> Bool)? = nil) {
        self.prompt = prompt
        self.workingDirectory = workingDirectory
        self.resumeSessionID = resumeSessionID
        self.persistSession = persistSession
        self.systemPrompt = systemPrompt
        self.allowsTools = allowsTools
        self.build = build
        self.model = model
        self.effort = effort
        self.ask = ask
    }
}

/// What a build run may do besides reading: write in the task's folders (anywhere in the project
/// when it names none) and run these exact commands, plus what the user allowed (`rules`, Claude Code's own syntax).
public struct BuildAccess: Sendable, Hashable {
    public var folders: [String]
    public var commands: [String]
    public var rules: [String]
    /// Test files written before the task was built (OQ #55): denied, whatever the rules allow.
    public var locked: [String]

    public init(folders: [String], commands: [String], rules: [String] = [], locked: [String] = []) {
        self.folders = folders
        self.commands = commands
        self.rules = rules
        self.locked = locked
    }
}

public enum AgentEvent: Sendable, Hashable {
    case session(String)
    case text(String)                 // delta or whole message text
    case step(String)                 // "read specs/PRODUCT.md"
    case rateLimit(allowed: Bool, resetsAt: Date?)
    case usage(tokens: Int, output: Int = 0, cacheWrite: Int = 0)   // what the run counts on the board, just before done/failed
    case denied([String])             // build runs: what the permission rules refused, "Bash: mkdir -p greet"
    case done(result: String)         // final result text
    case failed(StopReason)
}

/// What SpecSession depends on. AgentRunner implements it; tests use a fake.
public protocol AgentRunning: Sendable {
    func run(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, Error>
    func stop() async
}

public protocol AgentAdapter: Sendable {
    func detect(extraPaths: [String]) async -> AgentStatus
    func loginCommand(executable: URL) -> String
    func arguments(for request: AgentRequest) -> [String]
    func environment(path: String) -> [String: String]
    func parse(line: Substring) -> [AgentEvent]
}
