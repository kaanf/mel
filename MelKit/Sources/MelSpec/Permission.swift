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

    /// What every build run may do without asking, in the forms Claude Code's own rules miss (`git -C /app commit`).
    static let builtIn: Set<String> = ["Bash(git add *)", "Bash(git commit *)"]

    /// Covered by what the user allowed: this exact ask, or every piece of the command, each a read or
    /// allowed by its start. A command with `$(…)` or backticks runs more than its pieces show, so it asks.
    public func isAllowed(by allowed: Set<String>) -> Bool {
        if allowed.contains(rule) { return true }
        guard isCommand, !detail.contains("$("), !detail.contains("`") else { return false }
        let allowed = allowed.union(Self.builtIn)
        let pieces = ShellCommand.pieces(detail).compactMap { piece in ShellCommand.prefix(ShellCommand.words(piece)).map { (piece, $0) } }
        return !pieces.isEmpty && pieces.allSatisfy { piece, prefix in ShellCommand.reads(piece) || allowed.contains("Bash(\(prefix) *)") }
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
        return pieces(command).compactMap { prefix(words($0)) }.filter { seen.insert($0).inserted }
    }

    /// A piece's words without a leading `VAR=value`, and without git's options before its subcommand:
    /// `git -C /app commit` is `git commit` (task 4 of a real spec stopped on it, 2026-11-28).
    static func words(_ piece: String) -> [Substring] {
        var words = Array(piece.split(whereSeparator: \.isWhitespace).drop { $0.contains("=") && $0.first?.isLetter == true })
        if words.first == "git" {
            var i = 1
            while i < words.count, words[i].hasPrefix("-") { i += words[i] == "-C" || words[i] == "-c" ? 2 : 1 }
            words.removeSubrange(1..<min(i, words.count))
        }
        return words
    }

    static func prefix(_ words: [Substring]) -> String? {
        guard let program = words.first.map(String.init), program != "cd" else { return nil }
        if subcommandTools.contains(program), words.count > 1, !words[1].hasPrefix("-") { return "\(program) \(words[1])" }
        return program
    }

    /// A piece that only reads, so it runs without asking. Anything with `>` may write, and so asks.
    static func reads(_ piece: String) -> Bool {
        let words = words(piece)
        guard let program = words.first, !piece.contains(">") else { return false }
        switch program {
        case "cat", "ls", "head", "tail", "grep", "rg", "wc", "pwd": return true
        case "sed": return words.contains("-n") && !words.contains { $0.hasPrefix("-i") }
        case "git": return words.count > 1 && ["status", "diff", "log", "show", "ls-files"].contains(words[1])
        default: return false
        }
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
