import Foundation

/// Prompt templates bundled from `Prompts/*.md`, filled by plain `{{placeholder}}` replacement.
/// Drafting, change and rewrite prompts share the rules through `{{rules}}`, which `build` fills itself:
/// `rules.md`, or `rules-no-gaps.md` when the user turned "Let Mel fill small gaps" off.
/// With a `language`, `language.md` is appended so every prompt of a spec writes in it; with
/// `whenThen` off, `ears.md` asks for EARS criteria instead (Settings › Specs, OQ #48).
public enum Prompt: String, CaseIterable, Sendable {
    case project, intake
    /// V2-42 Ask Mel: a reply about one intake question; nothing is written.
    case ask
    case product, requirements, experience, architecture, tasks, spec, features
    /// A New project's ARCHITECTURE.md and EXPERIENCE.md: the whole product, before any feature or criterion.
    case projectArchitecture = "project-architecture", projectExperience = "project-experience"
    /// A feature from FEATURES.md: its ARCHITECTURE.md holds patches to the project's (OQ #58).
    case featureArchitecture = "feature-architecture"
    /// One patch run across the written files; replies with a `Change`.
    case change
    /// Streams a whole file again, only after a change couldn't be placed (OQ #25).
    case rewrite, analyze
    case `continue`

    /// `projectFeature`: the spec is a feature of FEATURES.md.
    public init(drafting kind: DocKind, size: SpecSize, projectFeature: Bool = false) {
        switch (kind, size) {
        case (.architecture, .project): self = .projectArchitecture
        case (.architecture, _) where projectFeature: self = .featureArchitecture
        case (.experience, .project): self = .projectExperience
        default: self = Prompt(rawValue: kind.rawValue)!
        }
    }

    /// The template with each `{{key}}` replaced by `values[key]` in one pass, so values that
    /// contain `{{…}}` themselves are left alone. Unknown keys stay as written.
    public func build(_ values: [String: String], fillGaps: Bool = true, whenThen: Bool = true, language: SpecLanguage? = nil) -> String {
        let values = values.merging(["rules": Self.load(fillGaps ? "rules" : "rules-no-gaps")]) { mine, _ in mine }
        var output = ""
        var rest = Self.load(rawValue)[...]
        while let open = rest.range(of: "{{"), let close = rest[open.upperBound...].range(of: "}}") {
            output += rest[..<open.lowerBound]
            output += values[String(rest[open.upperBound..<close.lowerBound])] ?? String(rest[open.lowerBound..<close.upperBound])
            rest = rest[close.upperBound...]
        }
        output += rest
        if !whenThen { output += "\n\n" + Self.load("ears") }
        guard let language else { return output }
        return output + "\n\n" + Self.load("language").replacing("{{language}}", with: language.promptName)
    }

    static func load(_ name: String) -> String {
        let url = Bundle.module.url(forResource: name, withExtension: "md")!
        return try! String(contentsOf: url, encoding: .utf8)
    }
}

// Prompt text for `{{steps}}`, `{{files}}` and `{{kinds}}`.
extension DocKind {
    /// The file's steps as a numbered list.
    public var stepsText: String {
        draftSteps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }
}

extension SpecSize {
    /// "REQUIREMENTS.md, ARCHITECTURE.md, TASKS.md".
    public var filesText: String {
        files.map(\.fileName).joined(separator: ", ")
            + (self == .technical ? ". This is a technical change (a refactor, migration, upgrade or performance work), designed first: ARCHITECTURE.md describes the change to how it is built; REQUIREMENTS.md is derived from it and says what must keep working and how to know it worked" : "")
    }

    /// "`requirements`, `architecture`, `tasks`": the JSON values a reply may use for a file.
    public var kindsText: String { files.map { "`\($0.rawValue)`" }.joined(separator: ", ") }
}
