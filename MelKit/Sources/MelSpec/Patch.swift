import Foundation

/// A revise reply (OQ #25): passages to replace in one file. Mel holds the rest of the file,
/// so it stays word for word.
public struct Patch: Codable, Hashable, Sendable {
    public var edits: [Edit]

    public struct Edit: Codable, Hashable, Sendable {
        public var old: String
        public var new: String

        public init(old: String, new: String) {
            self.old = old
            self.new = new
        }
    }

    public init(edits: [Edit]) {
        self.edits = edits
    }

    /// The one edit that turns `old` into `new`: the lines between their common start and end, widened
    /// by a line at a time until it places. Nil when nothing changed, or when the edit is no shorter
    /// than `new` itself (sending the file is cheaper then).
    public init?(from old: String, to new: String) {
        guard old != new else { return nil }
        let a = old.split(separator: "\n", omittingEmptySubsequences: false)
        let b = new.split(separator: "\n", omittingEmptySubsequences: false)
        var start = zip(a, b).prefix { $0 == $1 }.count
        var end = 0
        while end < min(a.count, b.count) - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        while true {
            let patch = Patch(edits: [Edit(old: a[start..<a.count - end].joined(separator: "\n"), new: b[start..<b.count - end].joined(separator: "\n"))])
            if patch.apply(to: old) == new {
                guard patch.edits[0].old.count + patch.edits[0].new.count < new.count else { return nil }
                self = patch
                return
            }
            guard start > 0 || end > 0 else { return nil }
            if start > 0 { start -= 1 } else { end -= 1 }
        }
    }

    /// `text` with the edits applied in order, or nil when one can't be placed: its `old` must
    /// occur exactly once, character for character. Nothing is applied in part.
    public func apply(to text: String) -> String? {
        var result = text
        for edit in edits {
            guard let range = result.range(of: edit.old, options: .literal),
                  result[result.index(after: range.lowerBound)...].range(of: edit.old, options: .literal) == nil else { return nil }
            result.replaceSubrange(range, with: edit.new)
        }
        return result
    }

    /// Decodes the JSON object in `reply`; text around it is ignored.
    public static func decode(_ reply: String) throws -> Patch {
        try JSONDecoder().decode(Patch.self, from: jsonObject(in: reply))
    }
}
