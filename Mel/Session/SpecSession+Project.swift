import Foundation
import MelAgent
import MelSpec
import MelStorage
import MelSystem

extension SpecSession {
    // MARK: - The project spec (V2-34, OQ #45)

    /// The spec's criteria: REQUIREMENTS.md's, or a quick fix's SPEC.md.
    var specCriteria: [(id: String, text: String)] {
        (blocks[spec.size == .quickFix ? .spec : .requirements] ?? []).compactMap { block -> (id: String, text: String)? in
            if case .criterion(let id, let text) = block { (id, text) } else { nil }
        }
    }

    /// Reads `specs/current/` off the main actor and works out the changes again.
    func refreshProjectSpecChanges() async {
        let current = await ProjectStore.readProjectSpec(project: projectFolder) ?? ProjectSpec(areas: [])
        projectSpecNow = current
        projectSpecChanges = current.merging(ProjectSpec.deltas(in: specCriteria)).changes
    }

    /// "Update the project spec": the deltas go into `specs/current/` by id (Swift, no tokens) and are
    /// committed on the branch the tasks are on, so they merge with them; with GitHub they are pushed.
    func updateProjectSpec() async {
        let folder = projectFolder
        let current = await ProjectStore.readProjectSpec(project: folder) ?? ProjectSpec(areas: [])
        let (merged, changes) = current.merging(ProjectSpec.deltas(in: specCriteria))
        guard !changes.isEmpty else { return }
        let files = Set(changes.map(\.file))
        let before = await ProjectStore.readProjectSpecFiles(files, project: folder)
        do {
            try await ProjectStore.writeProjectSpec(merged, files: files, project: folder)
            await app?.readProjectSpecAreas(of: Project(folder: folder))
            if await Git.isRepository(folder) { try await Git.commit(paths: ["specs/current"], message: "docs: update how the app works today (\(slug))", in: folder) }
        } catch {
            problems[.projectSpec] = "Couldn’t update the project spec: \(error.localizedDescription)"
            return
        }
        projectSpecBefore = before
        spec.projectSpec = .updated
        projectSpecChanges = changes
        await publish()
    }

    /// Undo on the result line: the files back as they were, as one more commit.
    func undoProjectSpecUpdate() async {
        guard let before = projectSpecBefore else { return }
        let folder = projectFolder
        do {
            try await ProjectStore.restoreProjectSpec(before, project: folder)
            await app?.readProjectSpecAreas(of: Project(folder: folder))
            if await Git.isRepository(folder) { try await Git.commit(paths: ["specs/current"], message: "docs: undo the project spec update (\(slug))", in: folder) }
        } catch {
            problems[.projectSpec] = error.localizedDescription
            return
        }
        projectSpecBefore = nil
        spec.projectSpec = nil
        await publish()
    }

    /// "Not now": the card folds into a link on the built banner.
    func projectSpecLater(_ later: Bool = true) {
        spec.projectSpec = later ? .later : nil
    }

    // MARK: - Send tasks (V2-35, OQ #47)

    enum SendTarget: Hashable { case github, linear }

    /// One issue per task, built in Swift from TASKS.md and the criteria it covers.
    func issueDrafts(checklist: Bool, milestones: Bool) -> [IssueDraft] {
        IssueDraft.drafts(tasks: tasks, criteria: specCriteria, slug: slug, checklist: checklist, milestones: milestones)
    }

    /// Creates the issues of the tasks not sent yet; each number is saved as it comes, so a failure
    /// halfway leaves the sent ones sent. No tokens.
    func sendTasks(to target: SendTarget, team: LinearTeam?, checklist: Bool, milestones: Bool) async {
        guard !isSending, let app else { return }
        let drafts = issueDrafts(checklist: checklist, milestones: milestones && target == .github).filter { spec.issues?[$0.task] == nil }
        guard !drafts.isEmpty else { return }
        let (folder, label) = (projectFolder, IssueDraft.label(slug: slug))
        isSending = true
        defer { isSending = false }
        problems[.send] = nil
        sendResult = nil
        var created: [String] = []
        do {
            switch target {
            case .github:
                guard let cli = app.gitHubCLI else { return }
                let milestones = Set(drafts.compactMap(\.milestone))
                await cli.prepareIssues(label: label, milestones: milestones, in: folder)
                for draft in drafts {
                    let issue = try await cli.createIssue(title: draft.title, body: draft.body, label: label, milestone: draft.milestone, in: folder)
                    record(issue, for: draft.task, in: &created)
                }
            case .linear:
                guard let team, let client = app.linearClient else { return }
                let labelID = try? await client.label(label, team: team.id)
                for draft in drafts {
                    let issue = try await client.createIssue(title: draft.title, body: draft.body, team: team.id, label: labelID)
                    record(issue, for: draft.task, in: &created)
                }
            }
        } catch {
            problems[.send] = "Sent \(created.count) of \(drafts.count): \(error.localizedDescription)"
        }
        guard !created.isEmpty else { return }
        let place = target == .github ? "GitHub" : "Linear"
        sendResult = "Created \(created.count) \(place) \(created.count == 1 ? "issue" : "issues") (" + (created.count == 1 ? created[0] : "\(created[0]) to \(created[created.count - 1])") + ")"
    }

    private func record(_ issue: String, for task: Int, in created: inout [String]) {
        spec.issues = (spec.issues ?? [:]).merging([task: issue]) { _, new in new }
        created.append(issue)
    }

    // MARK: - Handoff and system actions

    var slug: String { spec.folder.lastPathComponent }

    /// The FEATURES.md entry whose `Spec:` is this spec's folder (V3.md §4), by index; nil for any other spec.
    var projectFeature: Int? { app?.projectFeature(of: spec) }

    func showInFinder() { SystemActions.showInFinder(spec.folder) }

    /// The sidebar's Building and Done groups; Mel can't see the coding agent, so the user moves a spec on.
    func setBuild(_ state: BuildState?) {
        guard spec.stage == .done else { return }
        spec.build = state
    }

    /// Writes `prompts/task-NN.md`.
    func writeTaskPrompts() async throws -> [URL] {
        guard let store, spec.size.files.contains(.tasks) else { return [] }
        return try await store.writeTaskPrompts(tasks, requirements: documents[.requirements] ?? "")
    }

    /// "Write AGENTS.md": adds or updates Mel's marked block only.
    private func writeAgentsMD() async throws {
        let files = spec.size.files.map(\.fileName).joined(separator: ", ")
        let context = FileManager.default.fileExists(atPath: ProjectStore.contextFolder(project: projectFolder).path)
            ? "Read the project spec in `specs/project/` (PRODUCT.md, ARCHITECTURE.md and the others there) first. " : ""
        let block = """
        ## Spec: \(spec.name)

        \(context)The spec is in `specs/\(slug)/` (\(files), DECISIONS.md). \(spec.size == .quickFix ? "" : "Work one task at a time from `specs/\(slug)/prompts/`. ")Read DECISIONS.md before changing behavior. Mel writes these files; propose changes instead of editing them.
        """
        try await ProjectStore.writeAgentsFile(block: block, project: projectFolder)
    }

    /// Writes the task prompts and, if asked, AGENTS.md; then commits `specs/<slug>/` (minus `.mel/`),
    /// `specs/project/` and AGENTS.md.
    func finish(commitToGit: Bool, writeAgentsFile: Bool) async throws {
        _ = try await writeTaskPrompts()
        if writeAgentsFile { try await writeAgentsMD() }
        guard commitToGit else { return }
        let project = projectFolder
        if !(await Git.isRepository(project)) { try await Git.initRepository(project) }
        let agents = writeAgentsFile ? ["AGENTS.md"] : []
        try await Git.commit(paths: Git.specPaths(slug: slug, project: project) + agents, message: "Add spec for \(spec.name)", in: project)
    }

    var canCommit: Bool { Git.isAvailable }
}
