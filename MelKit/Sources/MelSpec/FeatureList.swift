import Foundation

/// `specs/project/FEATURES.md` (V3.md §4): the features in build order, with their state. Mel writes it; the
/// board edits it in Swift. A feature's number is its place in the list, so `needs` follows a reorder only
/// when the caller renumbers it.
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
                } else {
                    summary.append(line)
                }
            }
        }
        close()
        return list
    }

    public var markdown: String {
        var lines = ["# Features"]
        for (i, feature) in features.enumerated() {
            if i == mvpCount { lines += ["", "<!-- MVP line -->"] }
            lines += ["", "## \(i + 1). \(feature.title) · \(feature.state.rawValue)", feature.summary]
            if let spec = feature.spec { lines.append("Spec: \(spec)") }
            if !feature.needs.isEmpty { lines.append("Needs: " + feature.needs.map(String.init).joined(separator: ", ")) }
        }
        if mvpCount == features.count, !features.isEmpty { lines += ["", "<!-- MVP line -->"] }
        return lines.joined(separator: "\n") + "\n"
    }
}
