import Foundation
import Testing
import MelSpec
@testable import MelStorage

final class ProjectStoreTests {
    let parent = FileManager.default.temporaryDirectory.appending(path: "mel-tests-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit { try? FileManager.default.removeItem(at: parent) }

    @Test func contextRoundTripsAndRulesAppend() async throws {
        let project = try ProjectStore.createProject(name: "Yoga Studio", parent: parent)
        #expect(project.lastPathComponent == "yoga-studio")
        #expect(ProjectStore.readContext(project: project) == nil)

        let context = ProjectContext(product: "# Product\n", architecture: "# Architecture\n\n## Rules\n\n- Small PRs\n\n## Data\n\nSQLite.\n")
        #expect(try await ProjectStore.writeContext(context, project: project) == context)
        #expect(FileManager.default.fileExists(atPath: project.appending(path: "specs/project/PRODUCT.md").path))
        #expect(!FileManager.default.fileExists(atPath: project.appending(path: "specs/project/FEATURES.md").path))

        let added = try await ProjectStore.addRule("No new dependencies ", project: project)
        #expect(added?.architecture == "# Architecture\n\n## Rules\n\n- Small PRs\n- No new dependencies\n\n## Data\n\nSQLite.\n")
        #expect(added?.rules == ["Small PRs", "No new dependencies"])
        #expect(ProjectStore.readContext(project: project) == added)
        #expect(try await ProjectStore.removeRule("Small PRs", project: project)?.rules == ["No new dependencies"])
        // A file the scan didn't write stays as it is.
        try await ProjectStore.writeContext(ProjectContext(features: "# Features\n"), project: project)
        #expect(ProjectStore.readContext(project: project)?.product == "# Product\n")
    }

    @Test func ruleGoesToANewRulesSection() {
        #expect(ProjectContext.addingRule("Small PRs", to: "") == "# Architecture\n\n## Rules\n\n- Small PRs\n")
        #expect(ProjectContext.addingRule("B", to: "# Architecture\n\n## Stack\n\nSwift\n\n## Rules\n") == "# Architecture\n\n## Stack\n\nSwift\n\n## Rules\n\n- B\n")
    }

    /// OQ #40: lines left by 0.13's multi-line commands aren't read back as rules.
    @Test func allowedKeepsOnlyWholeRules() async throws {
        let project = try ProjectStore.createProject(name: "Allowed", parent: parent)
        try FileManager.default.createDirectory(at: project.appending(path: ".mel"), withIntermediateDirectories: true)
        try "Bash(cd a; python3 - <<'EOF'\nprint(1)\nEOF\nsh x.sh)\nBash(pnpm test *)\n".write(to: ProjectStore.allowedFile(project: project), atomically: true, encoding: .utf8)
        #expect(await ProjectStore.readAllowed(project: project) == ["Bash(pnpm test *)"])
        #expect(try await ProjectStore.addAllowed(["Bash(pnpm test *)", "Bash(mkdir *)"], project: project) == ["Bash(pnpm test *)", "Bash(mkdir *)"])
        #expect(await ProjectStore.readAllowed(project: project) == ["Bash(pnpm test *)", "Bash(mkdir *)"])
        #expect(try await ProjectStore.removeAllowed("Bash(pnpm test *)", project: project) == ["Bash(mkdir *)"])
    }

    @Test func emptyFolderIgnoresDotfiles() async throws {
        let project = try ProjectStore.createProject(name: "New", parent: parent)
        #expect(await ProjectStore.isEmpty(project: project))
        try FileManager.default.createDirectory(at: project.appending(path: ".git"), withIntermediateDirectories: true)
        #expect(await ProjectStore.isEmpty(project: project))
        try "x".write(to: project.appending(path: "main.swift"), atomically: true, encoding: .utf8)
        #expect(!(await ProjectStore.isEmpty(project: project)))
    }

    @Test func newProjectNeverReusesAFolder() throws {
        let first = try ProjectStore.createProject(name: "Climbing Gym", parent: parent)
        let second = try ProjectStore.createProject(name: "Climbing Gym", parent: parent)
        #expect([first, second].map(\.lastPathComponent) == ["climbing-gym", "climbing-gym-2"])
    }
}
