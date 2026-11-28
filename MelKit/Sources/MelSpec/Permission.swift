import Foundation

/// A build run wants something its allow rules don't cover (OQ #40): Claude Code waits while Mel asks the user.
public struct PermissionAsk: Sendable, Hashable, Identifiable {
    /// Claude Code's tool use id.
    public var id: String
    /// "Bash", "Edit", "Write".
    public var tool: String
    /// The command for Bash, the absolute path for a file tool.
    public var detail: String
    /// Claude Code's allow rule for exactly this, kept by "This task" and "Always in this project":
    /// `Bash(pnpm install)`, `Edit(//Users/me/app/package.json)`.
    public var rule: String

    public init(id: String, tool: String, detail: String, rule: String) {
        self.id = id
        self.tool = tool
        self.detail = detail
        self.rule = rule
    }

    public var isCommand: Bool { tool == "Bash" }

    /// A file inside `specs/` or `.mel/` of the project at `root` (its resolved path): Mel is their only
    /// writer, so it's refused without asking.
    public func isProtected(root: String) -> Bool {
        guard !isCommand else { return false }
        let root = root.trimmingCharacters(in: ["/"])
        let path = detail.split(separator: "/").joined(separator: "/")   // `a//specs` is `a/specs`
        return ["specs/", ".mel/"].contains { path.hasPrefix("\(root)/\($0)") }
    }
}

/// How long an Allow lasts.
public enum PermissionScope: Sendable, Hashable {
    case once
    /// The rest of this task's runs.
    case task
    /// Saved in the project's `.mel/allowed.txt`; Settings › Specs lists it.
    case project
}

public enum AllowedRule {
    /// Settings › Specs: `Bash(pnpm install)` → "pnpm install", `Edit(//a/b/c)` → "Edit b/c".
    public static func label(_ rule: String) -> String {
        guard let open = rule.firstIndex(of: "("), rule.hasSuffix(")") else { return rule }
        let tool = rule[..<open], inner = rule[rule.index(after: open)..<rule.index(before: rule.endIndex)]
        return tool == "Bash" ? String(inner) : "\(tool) " + inner.split(separator: "/").suffix(2).joined(separator: "/")
    }
}
