import Foundation
import MelSpec

/// Disk access for a project's own files (V2.md §3): `.mel/project/`, `.mel/allowed.txt`, `specs/current/`,
/// AGENTS.md and the folder itself. Every write is atomic; what runs from the app is async, off the caller's actor.
public enum ProjectStore {
    /// `<project>/.mel/project/`.
    public static func contextFolder(project: URL) -> URL {
        project.appending(path: ".mel/project", directoryHint: .isDirectory)
    }

    /// The four context files, or nil until A3 has run. A missing file reads as empty. Synchronous for the
    /// library's load at launch.
    public static func readContext(project: URL) -> ProjectContext? {
        let folder = contextFolder(project: project)
        guard FileManager.default.fileExists(atPath: folder.path) else { return nil }
        let texts = ProjectContext.fileNames.map { (try? String(contentsOf: folder.appending(path: $0), encoding: .utf8)) ?? "" }
        let meta = (try? Data(contentsOf: folder.appending(path: metaFile))).flatMap { try? JSONDecoder().decode(Meta.self, from: $0) }
        return ProjectContext(product: texts[0], tech: texts[1], structure: texts[2], principles: texts[3], read: meta?.read ?? [], sources: meta?.sources ?? [:])
    }

    @concurrent public static func writeContext(_ context: ProjectContext, project: URL) async throws {
        let folder = contextFolder(project: project)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in zip(ProjectContext.fileNames, [context.product, context.tech, context.structure, context.principles]) {
            try Data(text.utf8).write(to: folder.appending(path: name), options: .atomic)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Meta(read: context.read, sources: context.sources)).write(to: folder.appending(path: metaFile), options: .atomic)
    }

    /// A3's "What Mel read" rows and card state words, next to the four files.
    private static let metaFile = "context.json"

    private struct Meta: Codable {
        var read: [ReadItem]
        var sources: [String: String]
    }

    /// Settings › Specs "Add Rule": appends `- rule` to `principles.md`. Returns the context as it is now.
    @discardableResult
    @concurrent public static func addRule(_ rule: String, project: URL) async throws -> ProjectContext? {
        let url = contextFolder(project: project).appending(path: "principles.md")
        var text = (try? String(contentsOf: url, encoding: .utf8)) ?? "# Principles\n"
        while text.last?.isNewline == true { text.removeLast() }
        text += "\n- \(rule.trimmingCharacters(in: .whitespacesAndNewlines))\n"
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
        return readContext(project: project)
    }

    /// Settings › Specs: takes the first `- rule` line with this text out of `principles.md`. Returns the context as it is now.
    @concurrent public static func removeRule(_ rule: String, project: URL) async throws -> ProjectContext? {
        let url = contextFolder(project: project).appending(path: "principles.md")
        var lines = try String(contentsOf: url, encoding: .utf8).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if let i = lines.firstIndex(of: "- \(rule)") {
            lines.remove(at: i)
            try Data(lines.joined(separator: "\n").utf8).write(to: url, options: .atomic)
        }
        return readContext(project: project)
    }

    // MARK: Allowed while building (OQ #40)

    /// "Always in this project": Claude Code allow rules, one per line, in `.mel/allowed.txt` (not `.mel/project/`,
    /// whose presence means the project was read).
    public static func allowedFile(project: URL) -> URL { project.appending(path: ".mel/allowed.txt") }

    /// Only whole `Tool(…)` lines: 0.13 saved multi-line commands, whose lines aren't rules.
    @concurrent public static func readAllowed(project: URL) async -> [String] {
        ((try? String(contentsOf: allowedFile(project: project), encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline)
            .filter { $0.wholeMatch(of: /[A-Z][A-Za-z]*\(.*\)/) != nil }.map(String.init)
    }

    /// Returns the rules as they are now.
    @discardableResult
    @concurrent public static func addAllowed(_ new: [String], project: URL) async throws -> [String] {
        let rules = await readAllowed(project: project)
        let added = new.filter { !rules.contains($0) }
        guard !added.isEmpty else { return rules }
        try writeAllowed(rules + added, project: project)
        return rules + added
    }

    /// Returns the rules as they are now.
    @discardableResult
    @concurrent public static func removeAllowed(_ rule: String, project: URL) async throws -> [String] {
        let rules = await readAllowed(project: project).filter { $0 != rule }
        try writeAllowed(rules, project: project)
        return rules
    }

    private static func writeAllowed(_ rules: [String], project: URL) throws {
        let url = allowedFile(project: project)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(rules.map { $0 + "\n" }.joined().utf8).write(to: url, options: .atomic)
    }

    // MARK: The project spec (`specs/current/`, OQ #45)

    public static func projectSpecFolder(project: URL) -> URL {
        project.appending(path: "specs/current", directoryHint: .isDirectory)
    }

    /// Every area file in `specs/current/`, or nil when the folder isn't there.
    @concurrent public static func readProjectSpec(project: URL) async -> ProjectSpec? {
        let folder = projectSpecFolder(project: project)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) else { return nil }
        let areas = names.filter { $0.hasSuffix(".md") }.compactMap { name in
            (try? String(contentsOf: folder.appending(path: name), encoding: .utf8)).flatMap { ProjectSpec.area(file: name, text: $0) }
        }
        return ProjectSpec(areas: areas)
    }

    /// The area files `names` as they are now (nil: not there), for Undo.
    @concurrent public static func readProjectSpecFiles(_ names: Set<String>, project: URL) async -> [String: String?] {
        let folder = projectSpecFolder(project: project)
        return Dictionary(uniqueKeysWithValues: names.map { ($0, try? String(contentsOf: folder.appending(path: $0), encoding: .utf8)) })
    }

    /// Writes the areas of `files` (all when nil); an area with no rules left is removed.
    @concurrent public static func writeProjectSpec(_ spec: ProjectSpec, files: Set<String>? = nil, project: URL) async throws {
        let folder = projectSpecFolder(project: project)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for area in spec.areas where files?.contains(area.file) ?? true {
            try Data(area.markdown.utf8).write(to: folder.appending(path: area.file), options: .atomic)
        }
    }

    /// Undo: each file back as it was (nil: it didn't exist).
    @concurrent public static func restoreProjectSpec(_ texts: [String: String?], project: URL) async throws {
        let folder = projectSpecFolder(project: project)
        for (name, text) in texts {
            let url = folder.appending(path: name)
            if let text { try Data(text.utf8).write(to: url, options: .atomic) } else { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// True for a folder with nothing but dotfiles: there is no code to read yet.
    @concurrent public static func isEmpty(project: URL) async -> Bool {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: project.path)) ?? []
        return items.allSatisfy { $0.hasPrefix(".") }
    }

    /// Start from an Idea: creates `<parent>/<slug>/` (`<slug>-2`… if taken) and returns it.
    public static func createProject(name: String, parent: URL) throws -> URL {
        let folder = SpecStore.freeFolder(name: name, in: parent)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.normalizedFolder
    }

    // MARK: The folder and AGENTS.md

    /// "Write AGENTS.md": Mel's marked block for one spec added or updated; the rest of the file stays.
    @concurrent public static func writeAgentsFile(block: String, project: URL) async throws {
        let url = project.appending(path: "AGENTS.md")
        let existing = try? String(contentsOf: url, encoding: .utf8)
        try Data(AgentsFile.merge(existing: existing, block: block).utf8).write(to: url, options: .atomic)
    }

    /// A file Mel writes in the project, such as a task's check script, with its folders.
    @concurrent public static func write(_ text: String, to url: URL) async throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    /// The size of `paths` in the project, in bytes (a missing file counts 0).
    @concurrent public static func bytes(of paths: [String], project: URL) async -> Int {
        paths.reduce(0) { $0 + ((try? FileManager.default.attributesOfItem(atPath: project.appending(path: $1).path(percentEncoded: false))[.size] as? Int) ?? 0) }
    }

    /// Renames a project or spec folder.
    @concurrent public static func move(_ folder: URL, to new: URL) async throws {
        try FileManager.default.moveItem(at: folder, to: new)
    }

    /// Move to Trash: the whole folder, code included.
    @concurrent public static func trash(_ folder: URL) async throws {
        try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
    }
}
