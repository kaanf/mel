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

    /// What "This task" and "Always in this project" keep: a command's start, one per piece of a chained
    /// command (`cd x; pnpm test --watch` → `Bash(pnpm test *)`), so the next variant doesn't ask again.
    /// A file keeps its exact path.
    public var rules: [String] {
        let prefixes = isCommand ? ShellCommand.prefixes(detail) : []
        return prefixes.isEmpty ? [rule] : prefixes.map { "Bash(\($0) *)" }
    }

    /// Covered by what the user allowed: this exact ask, or every piece of the command. A command with
    /// `$(…)` or backticks runs more than its pieces show, so it asks.
    public func isAllowed(by allowed: Set<String>) -> Bool {
        if allowed.contains(rule) { return true }
        guard isCommand, !detail.contains("$("), !detail.contains("`") else { return false }
        let prefixes = ShellCommand.prefixes(detail)
        return !prefixes.isEmpty && prefixes.allSatisfy { allowed.contains("Bash(\($0) *)") }
    }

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

/// Just enough shell to name what a Bash ask runs (OQ #40).
public enum ShellCommand {
    /// Tools whose first word is a subcommand: `git status`, `pnpm test`, `npm run`.
    static let subcommandTools: Set<String> = ["git", "npm", "pnpm", "yarn", "bun", "npx", "bunx", "cargo", "go", "swift",
                                               "docker", "gh", "uv", "pip", "pip3", "brew", "make", "deno", "poetry", "bundle", "xcrun"]

    /// Each piece's program, plus its subcommand for the tools above. `cd` and `VAR=value` are skipped.
    public static func prefixes(_ command: String) -> [String] {
        var seen = Set<String>()
        return pieces(command).compactMap { piece -> String? in
            let words = piece.split(whereSeparator: \.isWhitespace).drop { $0.contains("=") && $0.first?.isLetter == true }
            guard let program = words.first.map(String.init), program != "cd" else { return nil }
            let rest = words.dropFirst()
            if subcommandTools.contains(program), let sub = rest.first, !sub.hasPrefix("-") { return "\(program) \(sub)" }
            return program
        }.filter { seen.insert($0).inserted }
    }

    /// The simple commands of a chain, split on `;`, `&&`, `||`, `|` and new lines outside quotes; heredoc
    /// bodies are left out.
    static func pieces(_ command: String) -> [String] {
        let chars = Array(command)
        var pieces: [String] = [], current = "", quote: Character?, heredoc: String?
        var i = 0
        func end() {
            let piece = current.trimmingCharacters(in: .whitespaces)
            if !piece.isEmpty { pieces.append(piece) }
            current = ""
        }
        while i < chars.count {
            let c = chars[i], next = i + 1 < chars.count ? chars[i + 1] : nil
            if let q = quote {
                if c == q { quote = nil }
                current.append(c)
            } else if c == "'" || c == "\"" {
                quote = c
                current.append(c)
            } else if c == "<", next == "<", i + 2 < chars.count, chars[i + 2] != "<" {
                // `<<'EOF'`, `<<-EOF`: the body starts on the next line and ends at a line that is just the word.
                var j = i + 2
                if j < chars.count, chars[j] == "-" { j += 1 }
                while j < chars.count, chars[j] == " " { j += 1 }
                var word = ""
                while j < chars.count, !chars[j].isWhitespace, !";|&<>()".contains(chars[j]) { word.append(chars[j]); j += 1 }
                heredoc = word.filter { !"'\"\\".contains($0) }
                i = j
                continue
            } else if c == "\\", next == "\n" {
                current.append(" ")
                i += 2
                continue
            } else if c == "\n" {
                end()
                i += 1
                if let word = heredoc {
                    while i < chars.count {
                        let line = chars[i...].prefix { $0 != "\n" }
                        i += line.count + 1
                        if String(line).trimmingCharacters(in: .whitespaces) == word { break }
                    }
                    heredoc = nil
                }
                continue
            } else if c == "&", current.last == ">" || current.last == "<" || next == ">" {
                current.append(c)   // `2>&1`, `&>`
            } else if c == ";" || c == "|" || c == "&" {
                end()
            } else {
                current.append(c)
            }
            i += 1
        }
        end()
        return pieces
    }
}
