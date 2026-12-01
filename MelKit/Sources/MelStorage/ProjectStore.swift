import Foundation
import MelSpec

/// Disk access for a project's own files (V2.md §3, V3.md §2): `specs/project/`, `.mel/allowed.txt`, `specs/current/`,
/// AGENTS.md and the folder itself. Every write is atomic; what runs from the app is async, off the caller's actor.
public enum ProjectStore {
    /// `<project>/specs/project/`, the project spec (OQ #57).
    public static func contextFolder(project: URL) -> URL {
        project.appending(path: "specs/project", directoryHint: .isDirectory)
    }

    /// The project spec, or nil until the scan or a New project wrote it. Synchronous for the library's load at launch.
    public static func readContext(project: URL) -> ProjectContext? {
        let folder = contextFolder(project: project)
        guard FileManager.default.fileExists(atPath: folder.path) else { return nil }
        let texts = ProjectContext.fileNames.map { (try? String(contentsOf: folder.appending(path: $0), encoding: .utf8)) ?? "" }
        return ProjectContext(product: texts[0], architecture: texts[1], experience: texts[2], decisions: texts[3], features: texts[4])
    }

    /// Writes the files that aren't empty; the others stay as they are. Returns the project spec as it is now.
    @discardableResult
    @concurrent public static func writeContext(_ context: ProjectContext, project: URL) async throws -> ProjectContext? {
        let folder = contextFolder(project: project)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in zip(ProjectContext.fileNames, context.texts) where !text.isEmpty {
            try Data(text.utf8).write(to: folder.appending(path: name), options: .atomic)
        }
        return readContext(project: project)
    }

    /// Settings › Specs "Add Rule": appends `- rule` to ARCHITECTURE.md's `## Rules`. Returns the project spec as it is now.
    @discardableResult
    @concurrent public static func addRule(_ rule: String, project: URL) async throws -> ProjectContext? {
        let architecture = readContext(project: project)?.architecture ?? ""
        return try await writeContext(ProjectContext(architecture: ProjectContext.addingRule(rule, to: architecture)), project: project)
    }

    /// Settings › Specs: takes the first `- rule` line with this text out of `## Rules`. Returns the project spec as it is now.
    @concurrent public static func removeRule(_ rule: String, project: URL) async throws -> ProjectContext? {
        guard let architecture = readContext(project: project)?.architecture, !architecture.isEmpty else { return readContext(project: project) }
        return try await writeContext(ProjectContext(architecture: ProjectContext.removingRule(rule, from: architecture)), project: project)
    }

    // MARK: Allowed while building (OQ #40)

    /// "Always in this project": Claude Code allow rules, one per line, in `.mel/allowed.txt`.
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
