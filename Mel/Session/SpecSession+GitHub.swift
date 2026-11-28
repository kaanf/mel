import Foundation
import MelAgent
import MelSpec
import MelStorage
import MelSystem

extension SpecSession {
    // MARK: - GitHub (GH-4, OQ #44)

    /// The project's GitHub repo, `owner/name`; nil without one.
    var gitHubRepo: String? { app?.remotes[Project(folder: projectFolder).id] }

    /// Start Building with a GitHub repo: the branch the spec was committed on goes up first, so the
    /// pull request has a base (a new repo has none).
    func pushBase() async {
        guard gitHubRepo != nil, let cli = app?.gitHubCLI, let base = Git.branch(at: projectFolder), base != branch else { return }
        do {
            try await cli.push(branch: base, in: projectFolder)
            problems[.push] = nil
        } catch {
            problems[.push] = "Couldn’t push \(base) to GitHub: \(error.localizedDescription)"
        }
    }

    /// A task done with a GitHub repo: the spec branch is pushed (no agent, no tokens), and once the
    /// last task is done Mel opens the pull request. Also Push again.
    func publish() async {
        guard gitHubRepo != nil, let cli = app?.gitHubCLI, spec.pullRequest?.merged != true else { return }
        guard await Git.hasBranch(branch, in: projectFolder) else { return }
        do {
            try await cli.push(branch: branch, in: projectFolder)
        } catch {
            problems[.push] = "Couldn’t push to GitHub: \(error.localizedDescription)"
            return
        }
        problems[.push] = nil
        spec.pushedDone()
        guard spec.build == .done, spec.pullRequest == nil else { return await refreshPullRequest() }
        let closes = tasks.filter { spec.runs?[$0.number]?.state == .done }.compactMap { spec.issues?[$0.number] }
        let (title, body) = (spec.name, PullRequest.body(slug: slug, reports: tasks.compactMap { spec.runs?[$0.number]?.report }, closes: closes))
        do {
            let output = try await cli.createPullRequest(branch: branch, title: title, body: body, in: projectFolder)
            spec.pullRequest = PullRequest(created: output)
        } catch {
            problems[.push] = "Pushed, but the pull request couldn’t be opened: \(error.localizedDescription)"
            return
        }
        await refreshPullRequest()
    }

    /// GH-4: GitHub's checks and whether the pull request was merged (by Mel's Merge when checks pass, or on GitHub).
    func refreshPullRequest() async {
        guard let pull = spec.pullRequest, !pull.merged, let cli = app?.gitHubCLI else { return }
        guard let json = try? await cli.pullRequest(pull.number, in: projectFolder),
              let status = try? PullRequestStatus.parse(json: json) else { return }
        pullStatus = status
        if status.state == .merged { merged() }
    }

    /// GH-4 Merge pull request, or Merge when checks pass (`auto`): squashed on GitHub, the branch deleted,
    /// this Mac back on an up-to-date default branch.
    func mergePullRequest(auto: Bool) async {
        guard let pull = spec.pullRequest, !pull.merged, let cli = app?.gitHubCLI, work == .idle else { return }
        work = .merging
        defer { work = .idle }
        do {
            try await cli.merge(pull.number, auto: auto, in: projectFolder)
            problems[.push] = nil
        } catch {
            problems[.push] = "GitHub didn’t merge #\(pull.number): \(error.localizedDescription)"
            return
        }
        if auto {
            spec.pullRequest?.autoMerge = true
            await refreshPullRequest()
        } else {
            merged()
        }
    }

    private func merged() {
        spec.pullRequest?.merged = true
        pullStatus = pullStatus.map { PullRequestStatus(state: .merged, checks: $0.checks) }
    }

    func openPullRequest() {
        guard let url = spec.pullRequest?.url else { return }
        SystemActions.open(url)
    }

    /// ‹ Plan: the board with the finished plan (V2-10).
    func reopenPlan() {
        spec.reopenPlan()
    }

    // MARK: - Merge into main (V2-22, V2-23)

    /// Where the spec branch goes back into; "main" for a spec whose first run was before 0.11.
    var baseBranch: String { spec.base ?? "main" }

    /// Merge into main: refused over changes that aren't committed; a conflict changes nothing and
    /// shows its files (V2-23); otherwise `base` gets the tasks' commits and the spec branch goes.
    func mergeIntoMain() async {
        guard spec.build == .done, spec.mergedInto == nil, work == .idle else { return }
        let (folder, base) = (projectFolder, baseBranch)
        work = .merging
        defer { work = .idle }
        problems[.merge] = nil
        do {
            let dirty = await Git.uncommitted(in: folder, excluding: melPaths) ?? []
            guard dirty.isEmpty else {
                problems[.merge] = "Commit or put aside your changes first: \(dirty.prefix(3).joined(separator: ", "))\(dirty.count > 3 ? "…" : ""). Nothing was merged."
                return
            }
            let files = try await Git.conflicts(merging: branch, into: base, in: folder)
            guard files.isEmpty else {
                mergeConflict = MergeConflict(files: files, tokens: ConflictRun.tokens(fileBytes: await ProjectStore.bytes(of: files, project: folder)))
                return
            }
            mergeConflict = nil
            try await Git.merge(branch, into: base, in: folder)
        } catch {
            problems[.merge] = "Couldn’t merge into \(base): \(error.localizedDescription)"
            return
        }
        spec.mergedInto = base
        resolveReport = nil
    }

    func cancelMerge() { mergeConflict = nil }

    /// "Let Claude Code resolve it": one more run on the spec branch that resolves only the conflicted
    /// files and commits the merge, with a report. A run that doesn't finish puts both branches back.
    func resolveConflict() async {
        guard let conflict = mergeConflict, work == .idle else { return }
        let (folder, base) = (projectFolder, baseBranch)
        do {
            try await Git.startMerge(of: base, on: branch, in: folder)
        } catch {
            problems[.merge] = "Couldn’t start the merge: \(error.localizedDescription)"
            return
        }
        let access = BuildAccess(folders: conflict.files, commands: [])
        projectAllowed = await ProjectStore.readAllowed(project: folder)
        activity = []
        denied = []
        // Task 0: the merge belongs to no task; its tokens count toward building.
        let end = await doing(.resolving) { await buildRun(ConflictRun.prompt(base: base, branch: branch, files: conflict.files), task: 0, access: access, resume: nil) }
        let unfinished = Git.isMerging(in: folder)
        if case .done(let reply) = end, !unfinished {
            let report = BuildReport.parse(reply) ?? BuildReport()
            for decision in report.decisions {
                _ = addDecision(title: decision.title, reason: decision.why + (decision.instead.isEmpty ? "" : " Instead: \(decision.instead)"), source: "Merging \(base), while building")
            }
            resolveReport = report
            mergeConflict = nil
            return
        }
        try? await Git.abortMerge(in: folder)
        if case .stopped(let reason) = end, reason != .user { problems[.merge] = Self.message(reason) }
        else if case .done = end { problems[.merge] = "Claude Code didn’t finish the merge. Nothing was merged; \(base) and \(branch) are as they were." }
    }

    /// "Open in Terminal": the merge started on the spec branch, for the user to resolve and commit;
    /// Merge into main afterwards finds no conflict.
    func openMergeInTerminal() {
        do { try SystemActions.openInTerminal(command: "git checkout \(branch) && git merge \(baseBranch)", in: projectFolder) } catch { problems[.merge] = error.localizedDescription }
    }

    /// V2-18: the user's answer goes into DECISIONS.md, then the task goes on where it stopped.
    func answer(_ task: SpecTask, with answer: String) async {
        guard case .asking(let question) = status(of: task), !answer.isEmpty else { return }
        _ = addDecision(title: question.title, reason: answer, source: "Task \(task.number) asked while building")
        await run(task, answer: answer)
    }

    /// V2-20: "Commit them, then run" or "Put them aside, then run".
    func clearBlockedRun(commit: Bool) async {
        guard let blocked = blockedRun, let task = tasks.first(where: { $0.number == blocked.task }) else { return }
        do {
            if commit { try await Git.commitAll(message: "chore: my changes before Mel’s task \(task.number)", excluding: melPaths, in: projectFolder) }
            else { try await Git.stash(message: "Mel: before task \(task.number)", excluding: melPaths, in: projectFolder) }
        } catch {
            problems[.task(task.number)] = error.localizedDescription
            return
        }
        blockedRun = nil
        await run(task)
    }

    func cancelBlockedRun() { blockedRun = nil }

    /// V2-21 Undo: the stopped task's changes go into a stash (never deleted) and it is ready again.
    func undoStopped(_ task: SpecTask) async {
        do {
            try await Git.stash(message: "Mel: undone task \(task.number)", excluding: melPaths, in: projectFolder)
        } catch {
            problems[.task(task.number)] = error.localizedDescription
            return
        }
        spec.reopen(task.number)
    }

    /// "Open Terminal here": Claude Code in the project, ready for a pasted prompt.
    func openTerminal() {
        do { try SystemActions.openInTerminal(command: "claude", in: projectFolder) } catch { problems[place] = error.localizedDescription }
    }
}
