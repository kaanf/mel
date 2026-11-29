import Foundation

/// The spec's conversation with the main model. Drafts, changes and rewrites resume it, so a file
/// it already holds is read from the prompt cache instead of being sent again: a prompt carries
/// only the files the conversation hasn't seen as they are now.
public struct Conversation: Codable, Hashable, Sendable {
    /// Claude Code's session ID, for `--resume`.
    public var id: String
    /// Each file as the conversation last saw it (its own draft, its own edits applied, or the text a
    /// prompt sent), by fingerprint.
    public var seen: [DocKind: UInt64] = [:]
    /// Mel's own edits to files the conversation holds (a scope move, Remove, Undo), not told yet: the
    /// next prompt carries these instead of the whole files.
    public var pending: [Change.Edit]?
    /// The last turn's step and output: the next turn writes that reply to the prompt cache.
    public var last: Turn?
    /// Characters sent and received so far.
    public var size = 0

    /// Past this many characters the next run starts a new conversation, well before Claude Code
    /// would compact it (a compacted conversation no longer holds the files word for word).
    public static let limit = 400_000

    public struct Turn: Codable, Hashable, Sendable {
        public var step: TokenStep
        public var output: Int
    }

    public init(id: String) {
        self.id = id
    }

    /// The files of `kinds` the conversation hasn't seen as `documents` has them now.
    public func unseen(_ kinds: [DocKind], in documents: [DocKind: String]) -> [DocKind] {
        kinds.filter { seen[$0] != Self.fingerprint(documents[$0] ?? "") }
    }

    public mutating func saw(_ texts: [DocKind: String]) {
        for (kind, text) in texts { seen[kind] = Self.fingerprint(text) }
    }

    /// Mel changed `kind` itself. When the conversation holds `old`, the next prompt tells it the edit;
    /// otherwise (or when the edit is longer than the file) the file goes whole.
    public mutating func edited(_ kind: DocKind, from old: String, to new: String) {
        guard seen[kind] == Self.fingerprint(old), let patch = Patch(from: old, to: new) else { return }
        pending = (pending ?? []) + patch.edits.map { Change.Edit(file: kind, old: $0.old, new: $0.new) }
        seen[kind] = Self.fingerprint(new)
    }

    /// The opening of the next prompt when Mel edited files itself since the last turn.
    public var pendingNote: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let pending, !pending.isEmpty, let json = try? encoder.encode(Change(edits: pending)) else { return nil }
        return "Since your last turn Mel edited these files itself. Hold them with these edits applied in order, each `old` replaced once by `new`:\n\n" + String(decoding: json, as: UTF8.self)
    }

    /// The next prompt sends these files again.
    public mutating func forget(_ kinds: some Sequence<DocKind>) {
        let kinds = Set(kinds)
        for kind in kinds { seen[kind] = nil }
        pending?.removeAll { kinds.contains($0.file) }
    }

    /// FNV-1a over the UTF-8 bytes: stable across launches, unlike `Hasher`.
    static func fingerprint(_ text: String) -> UInt64 {
        text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }
}
