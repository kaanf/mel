import Foundation

/// V2-42 Ask Mel: a short talk about one intake question before the user answers it. The talk never
/// goes into the spec; only the answer picked on the card does.
public struct AskMessage: Hashable, Sendable {
    public var fromUser: Bool
    public var reply: AskReply

    public static func user(_ text: String) -> AskMessage { AskMessage(fromUser: true, reply: AskReply(text: text)) }
    public static func mel(_ reply: AskReply) -> AskMessage { AskMessage(fromUser: false, reply: reply) }
}

/// Mel's reply: its text, an optional Good / Watch out pair, and the options it points to (`Use: 2`).
public struct AskReply: Hashable, Sendable {
    public var text: String
    public var good: String?
    public var watch: String?
    /// Option indexes, 0-based.
    public var use: [Int] = []

    public init(text: String, good: String? = nil, watch: String? = nil, use: [Int] = []) {
        self.text = text
        self.good = good
        self.watch = watch
        self.use = use
    }

    /// Reads `Good:`, `Watch out:` and `Use: 1, 3` lines out of the reply; the rest is its text.
    /// Option numbers outside `options` are dropped.
    public static func parse(_ reply: String, options: Int) -> AskReply {
        var result = AskReply(text: "")
        var lines: [Substring] = []
        for line in reply.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "*_"))
            if let value = trimmed.value(after: "Good:") {
                result.good = value
            } else if let value = trimmed.value(after: "Watch out:") {
                result.watch = value
            } else if let value = trimmed.value(after: "Use:") {
                result.use = value.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)).map { $0 - 1 } }
                    .filter { (0..<options).contains($0) }
            } else {
                lines.append(line)
            }
        }
        result.text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }
}

private extension String {
    func value(after label: String) -> String? {
        guard lowercased().hasPrefix(label.lowercased()) else { return nil }
        let value = dropFirst(label.count).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*_")))
        return value.isEmpty ? nil : value
    }
}

// Prompt text for `{{question}}`, `{{options}}` and `{{talk}}` of `ask.md`.
extension Question {
    /// "1. Class packs bought in the app: Members buy a pack of 10" per option.
    public var optionsText: String {
        options.enumerated().map { "\($0.offset + 1). \($0.element.label)" + ($0.element.note.isEmpty ? "" : ": \($0.element.note)") }
            .joined(separator: "\n")
    }
}

extension [AskMessage] {
    /// The talk so far, one "User:" / "Mel:" line each.
    public var talkText: String {
        guard !isEmpty else { return "(nothing yet)" }
        return map { ($0.fromUser ? "User: " : "Mel: ") + $0.reply.text }.joined(separator: "\n")
    }
}
