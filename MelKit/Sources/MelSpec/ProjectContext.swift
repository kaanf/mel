import Foundation

/// The project spec in `specs/project/` (V3.md §2, OQ #57): written by the scan or a New project, included in
/// every later prompt. A missing file reads as empty.
public struct ProjectContext: Hashable, Sendable {
    public var product: String
    public var architecture: String
    public var experience: String
    public var decisions: String
    public var features: String

    public init(product: String = "", architecture: String = "", experience: String = "", decisions: String = "", features: String = "") {
        self.product = product
        self.architecture = architecture
        self.experience = experience
        self.decisions = decisions
        self.features = features
    }

    public static let fileNames = ["PRODUCT.md", "ARCHITECTURE.md", "EXPERIENCE.md", "DECISIONS.md", "FEATURES.md"]

    /// The files' texts in `fileNames` order.
    public var texts: [String] { [product, architecture, experience, decisions, features] }

    /// ARCHITECTURE.md's `## Modules` list (`- Name — path`): B1's "Builds on" chips.
    public var modules: [Module] {
        Self.section("Modules", of: architecture).compactMap { line in
            guard line.hasPrefix("- "), let dash = line.range(of: " — ") else { return nil }
            var name = line[line.index(line.startIndex, offsetBy: 2)..<dash.lowerBound].trimming(while: \.isWhitespace)
            // "FocusTimer (executable CLI)" → "FocusTimer".
            if name.hasSuffix(")"), let open = name.lastIndex(of: "(") { name = name[..<open].trimming(while: \.isWhitespace) }
            return Module(name: String(name), path: String(line[dash.upperBound...].trimming(while: { $0.isWhitespace || $0 == "`" })))
        }
    }

    /// The `- rule` lines of ARCHITECTURE.md's `## Rules`: Settings › Specs "Rules every agent follows".
    public var rules: [String] {
        Self.section("Rules", of: architecture).filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
    }

    /// The lines under `## title`, up to the next `## `.
    private static func section(_ title: String, of text: String) -> [Substring] {
        var inside = false
        var lines: [Substring] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("## ") { inside = line.dropFirst(3).trimming(while: \.isWhitespace) == title } else if inside { lines.append(line) }
        }
        return lines
    }

    /// Settings › Specs "Add Rule": ARCHITECTURE.md with `- rule` after the last line of `## Rules`, which is
    /// added at the end when missing.
    public static func addingRule(_ rule: String, to architecture: String) -> String {
        var lines = architecture.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        while lines.last?.isEmpty == true { lines.removeLast() }
        let new = "- " + rule.trimmingCharacters(in: .whitespacesAndNewlines)
        if let heading = lines.firstIndex(of: "## Rules") {
            let end = lines[(heading + 1)...].firstIndex { $0.hasPrefix("## ") } ?? lines.endIndex
            let last = lines[heading..<end].lastIndex { !$0.isEmpty } ?? heading
            lines.insert(contentsOf: last == heading ? ["", new] : [new], at: last + 1)
        } else {
            if lines.isEmpty { lines = ["# Architecture"] }
            lines += ["", "## Rules", "", new]
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Settings › Specs: ARCHITECTURE.md without the first `- rule` line of `## Rules` with this text.
    public static func removingRule(_ rule: String, from architecture: String) -> String {
        var lines = architecture.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        guard let heading = lines.firstIndex(of: "## Rules") else { return architecture }
        let end = lines[(heading + 1)...].firstIndex { $0.hasPrefix("## ") } ?? lines.endIndex
        if let i = lines[heading..<end].firstIndex(of: "- \(rule)") { lines.remove(at: i) }
        return lines.joined(separator: "\n")
    }

    /// A feature spec's `{{project}}` (V3.md §5): the project spec with only this feature's FEATURES.md entry and
    /// the features it needs, not the whole list.
    public func promptText(feature i: Int) -> String {
        let list = FeatureList.parse(features)
        guard list.features.indices.contains(i) else { return promptText }
        let feature = list.features[i]
        var entry = "## \(i + 1). \(feature.title)\n\(feature.summary)"
        let needs = feature.needs.filter { list.features.indices.contains($0 - 1) }
        if !needs.isEmpty {
            entry += "\n\nIt builds on these features, already built: their code is in the repo.\n"
                + needs.map { "- \($0). \(list.features[$0 - 1].title): \(list.features[$0 - 1].summary)" }.joined(separator: "\n")
        }
        let files = ProjectContext(product: product, architecture: architecture, experience: experience, decisions: decisions).promptText
        return files + "\n\n### This feature (from specs/project/FEATURES.md, feature \(i + 1) of \(list.features.count))\n\n" + entry
    }

    /// Every later prompt's `{{project}}`: the files that aren't empty.
    public var promptText: String {
        zip(Self.fileNames, texts)
            .map { ($0, $1.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$1.isEmpty }
            .map { "### specs/project/\($0)\n\n\($1)" }
            .joined(separator: "\n\n")
    }
}

/// The scan's JSON reply (A3): four Markdown parts, kept as PRODUCT.md and ARCHITECTURE.md (OQ #57), and the
/// first `specs/current/` areas when they were asked for (OQ #45).
public struct ProjectScan: Decodable, Sendable {
    public var product: String
    public var tech: String
    public var structure: String
    public var principles: String
    public var areas: [ScannedArea]

    public struct ScannedArea: Codable, Hashable, Sendable {
        public var file: String
        public var title: String
        public var rules: [String]
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        product = try c.decode(String.self, forKey: .product)
        tech = try c.decode(String.self, forKey: .tech)
        structure = try c.decode(String.self, forKey: .structure)
        principles = try c.decode(String.self, forKey: .principles)
        areas = try c.decodeIfPresent([ScannedArea].self, forKey: .areas) ?? []
    }

    private enum CodingKeys: String, CodingKey { case product, tech, structure, principles, areas }

    /// Decodes `{"product": …, "tech": …, "structure": …, "principles": …}`.
    public static func decode(_ reply: String) throws -> ProjectScan {
        try JSONDecoder().decode(ProjectScan.self, from: jsonObject(in: reply))
    }

    /// PRODUCT.md and ARCHITECTURE.md: tech → `## Stack`, structure's own sections (`## Modules` …), principles → `## Rules`.
    public var context: ProjectContext {
        var structure = Self.body(self.structure)
        if !structure.isEmpty, !structure.hasPrefix("## ") { structure = "## Structure\n\n" + structure }
        let parts = ["# Architecture", "## Stack\n\n" + Self.demoted(Self.body(tech)), structure, "## Rules\n\n" + Self.demoted(Self.body(principles))]
        return ProjectContext(product: product.trimmingCharacters(in: .whitespacesAndNewlines) + "\n",
                              architecture: parts.filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n")
    }

    /// The text without its `# Title` line.
    private static func body(_ text: String) -> String {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("# ") { text = String(text.drop { !$0.isNewline }) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every heading one level down, so it sits under the section it joins. Code blocks stay as they are.
    private static func demoted(_ text: String) -> String {
        var inCode = false
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            if line.hasPrefix("```") { inCode.toggle() }
            return !inCode && line.hasPrefix("#") ? "#" + line : String(line)
        }.joined(separator: "\n")
    }
}

public struct Module: Codable, Hashable, Sendable {
    public var name: String
    public var path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

/// A library entry: a folder, usually a git repo. Its specs are in `specs/*/`.
public struct Project: Identifiable, Hashable, Sendable {
    public var folder: URL        // last known location when missing
    public var isMissing: Bool
    /// `specs/project/` exists (the scan or a New project wrote it).
    public var hasContext: Bool
    public var id: URL { folder }
    public var name: String { folder.lastPathComponent }

    public init(folder: URL, isMissing: Bool = false, hasContext: Bool = false) {
        self.folder = folder.normalizedFolder
        self.isMissing = isMissing
        self.hasContext = hasContext
    }
}

extension URL {
    /// One form for a folder, so project URLs compare and key dictionaries reliably: standardized,
    /// with a trailing slash. No disk access: bookmarks and pickers already give real paths.
    public var normalizedFolder: URL {
        URL(filePath: standardizedFileURL.path(percentEncoded: false), directoryHint: .isDirectory)
    }
}

/// A2: a git repo found one level under `~/Developer`, with its meta line ("Kotlin · edited today").
public struct FoundRepository: Identifiable, Hashable, Sendable {
    public var url: URL
    public var language: String?
    public var modified: Date?
    public var id: URL { url }

    public init(url: URL, language: String? = nil, modified: Date? = nil) {
        self.url = url
        self.language = language
        self.modified = modified
    }
}
