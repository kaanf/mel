import Foundation

/// `specs/project/FEATURES.md` (V3.md §4): the features in build order, with their state. Mel writes it; the
/// board edits it in Swift (V3-1, no run). A feature's number is its place in the list; the edits below
/// renumber `needs` with it.
public struct FeatureList: Hashable, Sendable {
    public var features: [Feature]
    /// How many features are above `<!-- MVP line -->`; nil without the line.
    public var mvpCount: Int?

    public init(features: [Feature] = [], mvpCount: Int? = nil) {
        self.features = features
        self.mvpCount = mvpCount
    }

    public struct Feature: Hashable, Sendable {
        public var title: String
        public var state: State
        /// One sentence: what the user gets.
        public var summary: String
        /// `specs/<slug>/` once the feature has a folder.
        public var spec: String?
        /// The numbers of the features it builds on.
        public var needs: [Int]

        public init(title: String, state: State = .planned, summary: String, spec: String? = nil, needs: [Int] = []) {
            self.title = title
            self.state = state
            self.summary = summary
            self.spec = spec
            self.needs = needs
        }
    }

    public enum State: String, CaseIterable, Hashable, Sendable {
        case planned = "Planned", writing = "Writing", building = "Building", done = "Done"
    }

    /// `## <n>. <title> · <state>` entries; lines before the first entry (the `# Features` title) are skipped.
    /// A heading without a known state is Planned.
    public static func parse(_ text: String) -> FeatureList {
        var list = FeatureList()
        var summary: [Substring] = []
        func close() {
            guard !list.features.isEmpty, !summary.isEmpty else { return }
            list.features[list.features.count - 1].summary = summary.joined(separator: " ")
            summary = []
        }
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimming(while: \.isWhitespace)
            if line == "<!-- MVP line -->" {
                close()
                list.mvpCount = list.features.count
            } else if line.hasPrefix("## ") {
                close()
                var heading = line.dropFirst(3)
                if let dot = heading.firstIndex(of: "."), Int(heading[..<dot]) != nil { heading = heading[heading.index(after: dot)...] }
                var title = heading.trimming(while: \.isWhitespace)
                var state = State.planned
                if let split = title.range(of: " · ", options: .backwards), let known = State(rawValue: String(title[split.upperBound...])) {
                    state = known
                    title = title[..<split.lowerBound]
                }
                list.features.append(Feature(title: String(title), state: state, summary: ""))
            } else if !list.features.isEmpty {
                let i = list.features.count - 1
                if line.hasPrefix("Spec:") {
                    list.features[i].spec = String(line.dropFirst(5).trimming(while: \.isWhitespace))
                } else if line.hasPrefix("Needs:") {
                    list.features[i].needs = line.dropFirst(6).split(separator: ",").compactMap { Int($0.trimming(while: \.isWhitespace)) }
                } else if !line.hasPrefix(">"), !line.hasPrefix("<!--") {
                    // A callout or comment the agent added anyway isn't part of the sentence.
                    summary.append(line)
                }
            }
        }
        close()
        return list
    }

    /// The feature Plan starts next (V3-1): the first Planned one in the first version, then the first Later one.
    public var next: Int? {
        let mvp = mvpCount ?? features.count
        return features.prefix(mvp).firstIndex { $0.state == .planned } ?? features.indices.dropFirst(mvp).first { features[$0].state == .planned }
    }

    // MARK: Edits on the board

    /// Only a feature nobody has started moves or goes.
    public func isEditable(_ i: Int) -> Bool { features.indices.contains(i) && features[i].state == .planned }

    /// Swaps feature `i` with its neighbor `i + by` (±1), when both are Planned. The MVP line stays where it is,
    /// so a feature moved across it changes sides.
    public mutating func move(_ i: Int, by offset: Int) {
        let j = i + offset
        guard abs(offset) == 1, isEditable(i), isEditable(j) else { return }
        features.swapAt(i, j)
        renumber { $0 == i + 1 ? j + 1 : $0 == j + 1 ? i + 1 : $0 }
    }

    public mutating func remove(_ i: Int) {
        guard isEditable(i) else { return }
        features.remove(at: i)
        if let mvp = mvpCount, i < mvp { mvpCount = mvp - 1 }
        renumber { $0 == i + 1 ? nil : $0 > i + 1 ? $0 - 1 : $0 }
    }

    /// "Add feature": a Planned feature just above the MVP line (at the end without one). Its sentence is
    /// written when its spec starts.
    public mutating func add(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let at = mvpCount ?? features.count
        features.insert(Feature(title: title.prefix(1).uppercased() + title.dropFirst(), summary: ""), at: at)
        if let mvp = mvpCount { mvpCount = mvp + 1 }
        renumber { $0 > at ? $0 + 1 : $0 }
    }

    /// Maps every `Needs:` number; nil drops it.
    private mutating func renumber(_ map: (Int) -> Int?) {
        for i in features.indices { features[i].needs = features[i].needs.compactMap(map) }
    }

    public var markdown: String {
        var lines = ["# Features"]
        for (i, feature) in features.enumerated() {
            if i == mvpCount { lines += ["", "<!-- MVP line -->"] }
            lines += ["", "## \(i + 1). \(feature.title) · \(feature.state.rawValue)"]
            if !feature.summary.isEmpty { lines.append(feature.summary) }
            if let spec = feature.spec { lines.append("Spec: \(spec)") }
            if !feature.needs.isEmpty { lines.append("Needs: " + feature.needs.map(String.init).joined(separator: ", ")) }
        }
        if mvpCount == features.count, !features.isEmpty { lines += ["", "<!-- MVP line -->"] }
        return lines.joined(separator: "\n") + "\n"
    }
}
