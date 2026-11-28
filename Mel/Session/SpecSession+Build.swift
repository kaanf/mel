import Foundation
import MelAgent
import MelSpec
import MelStorage
import MelSystem

extension SpecSession {
    // MARK: - Build (V2-3)

    func status(of task: SpecTask) -> TaskStatus { spec.status(of: task, in: steps) }

    func prompt(of task: SpecTask) -> String { task.buildPrompt(slug: slug, of: tasks.count) }

    /// A Tell Mel change made the task differ from the prompt the user ran (V2-13).
    func promptChanged(_ task: SpecTask) -> Bool { spec.promptChanged(task.number, now: prompt(of: task)) }

    /// Copy prompt: the task's short prompt goes on the clipboard and the task is Running.
    func copyPrompt(of task: SpecTask) {
        SystemActions.copy(prompt(of: task))
        spec.started(task.number, prompt: prompt(of: task))
        uncommitted.remove(task.number)
        // The commit to look for the task's own after; outside a repo there is none and nothing is checked.
        Task {
            guard let head = await Git.head(at: projectFolder) else { return }
            spec.based(task.number, on: head)
        }
    }

    /// Git has a commit with the task's `Mel-Task:` line since its prompt was copied. True when git
    /// can't tell (no repo, a run from before 0.7): only a known miss holds the task back.
    private func isCommitted(_ task: SpecTask) async -> Bool {
        guard let base = spec.runs?[task.number]?.base else { return true }
        let found = await Git.hasCommit(with: task.trailer(slug: slug), since: base, in: projectFolder)
        if found == false { uncommitted.insert(task.number) } else { uncommitted.remove(task.number) }
        return found != false
    }

    /// Copy fix prompt: the failed check and its output; the task is Running again.
    func copyFixPrompt(of task: SpecTask) {
        guard case .failed(let output) = status(of: task) else { return }
        SystemActions.copy(task.fixPrompt(slug: slug, of: tasks.count, output: output))
        spec.started(task.number, prompt: prompt(of: task))
    }

    /// Check it: Mel runs the task's verify command on this Mac. No agent, no tokens.
    func check(_ task: SpecTask) async {
        guard let app, !task.verify.isEmpty, !checking.contains(task.number), tellingTask != task.number else { return }
        checking.insert(task.number)
        guard await isCommitted(task) else {
            checking.remove(task.number)
            return
        }
        let result = await app.runCheck(task.verify, projectFolder)
        checking.remove(task.number)
        spec.finished(task.number, passed: result.passed, output: result.output, prompt: prompt(of: task), of: tasks)
        if result.passed { await publish() }
    }

    /// "Mark done without the check": only once the task's commit is there.
    func markDone(_ task: SpecTask) async {
        guard await isCommitted(task) else { return }
        spec.finished(task.number, passed: true, byHand: true, prompt: prompt(of: task), of: tasks)
        await publish()
    }

    func reopen(_ task: SpecTask) {
        spec.reopen(task.number)
    }

    /// "Start over" on the built banner: every task back to the start.
    func startOver() {
        spec.startOver()
    }

    // MARK: - Run in Mel (V2-17, OQ #39–42)

    static let buildStepLimit = 200
    /// `specs/<slug>` and the project context: Mel writes them, so they never block Run or go into a task's stash.
    var melPaths: [String] { [String(spec.folder.path(percentEncoded: false).dropFirst(projectFolder.path(percentEncoded: false).count)).trimmingCharacters(in: ["/"]), ".mel"] }
    /// The spec's branch; every task commits to it (OQ #41).
    var branch: String { "mel/\(slug)" }

    /// Run: Claude Code builds the task in the background, allowed only its folders, its check and
    /// git commit. A stopped task goes on in the same session with its changes. When it ends, the
    /// report goes on the card, its decisions into DECISIONS.md, and Mel runs the check.
    func run(_ task: SpecTask, answer: String? = nil) async {
        guard work == .idle, let app, !app.isAgentBusy else { return }
        problems[.task(task.number)] = nil
        guard await Git.isRepository(projectFolder) else {
            problems[.task(task.number)] = "Run needs a git repository in \(projectFolder.lastPathComponent). Copy prompt still works."
            return
        }
        let status = status(of: task)
        let goesOn: Bool = switch status { case .stopped, .asking, .failed: true; default: false }
        let resume = goesOn ? spec.runs?[task.number]?.session : nil
        if resume == nil {
            let files = await Git.uncommitted(in: projectFolder, excluding: melPaths) ?? []
            guard files.isEmpty else {
                blockedRun = BlockedRun(task: task.number, files: files)
                return
            }
        }
        blockedRun = nil
        do {
            let current = Git.branch(at: projectFolder)
            try await Git.switchTo(branch: branch, in: projectFolder)
            if spec.base == nil, let current, current != branch { spec.base = current }
        } catch {
            problems[.task(task.number)] = "Couldn’t switch to \(branch): \(error.localizedDescription)"
            return
        }
        if resume == nil {
            spec.started(task.number, prompt: prompt(of: task))
            if let head = await Git.head(at: projectFolder) { spec.based(task.number, on: head) }
        } else {
            spec.resumed(task.number)
        }
        uncommitted.remove(task.number)
        work = .building(task: task.number)
        activity = []
        denied = []
        let failed: String? = if case .failed(let output) = status { output } else { nil }
        let prompt = resume == nil ? task.runPrompt(slug: slug, of: tasks.count)
            : answer.map(task.answerPrompt) ?? failed.map { task.fixRunPrompt(slug: slug, output: $0) } ?? "Go on with task \(task.number) from where you stopped; your changes are still there. End with the JSON object, as before."
        // The check as one command the run may call (Claude Code splits compound commands for its rules).
        var commands: [String] = []
        if !task.verify.isEmpty {
            let script = task.checkScript(slug: slug)
            do {
                try await ProjectStore.write(task.verify + "\n", to: projectFolder.appending(path: script))
                commands = ["sh \(script)"]
            } catch {
                problems[.task(task.number)] = "Couldn’t write the task’s check: \(error.localizedDescription)"
            }
        }
        projectAllowed = await ProjectStore.readAllowed(project: projectFolder)
        let access = BuildAccess(folders: task.changes, commands: commands, rules: projectAllowed + (taskAllowed[task.number] ?? []).sorted())
        let end = await buildRun(prompt, task: task.number, access: access, resume: resume)
        work = .idle
        switch end {
        case .done(let reply) where BuildQuestion.parse(reply) != nil && BuildReport.parse(reply) == nil:
            // V2-18: it stops on a question; the answer goes on in the same session.
            spec.asked(task.number, BuildQuestion.parse(reply))
            app.notify("Task \(task.number) asks a question", spec.name, nil)
        case .done(let reply):
            var report = BuildReport.parse(reply) ?? BuildReport(works: [], notDone: ["Claude Code didn’t say what it did. Show the changed files to see."])
            if report.refused.isEmpty { report.refused = denied }
            spec.reported(task.number, report)
            for decision in report.decisions {
                _ = addDecision(title: decision.title, reason: decision.why + (decision.instead.isEmpty ? "" : " Instead: \(decision.instead)"), source: "Task \(task.number), while building")
            }
            if task.verify.isEmpty { await markDone(task) } else { await check(task) }
        case .stopped(let reason):
            spec.stopped(task.number)
            if reason != .user { problems[.task(task.number)] = Self.message(reason) }
        case .refused:
            spec.reopen(task.number)
        }
    }

    /// The first task that can run now, in the order of the steps.
    var nextTask: SpecTask? { steps.flatMap(\.tasks).first { status(of: $0) == .ready } }

    /// Run the rest: the open tasks one after another, each once the one before passed its check and is
    /// committed. It stops at a question, a failed check, changes that block Run, or Stop.
    func runRest() async {
        guard !runsRest else { return }
        runsRest = true
        defer { runsRest = false }
        while let task = nextTask {
            await run(task)
            guard case .done = status(of: task) else { return }
        }
    }

    // MARK: Asks while building (OQ #40)

    /// Claude Code gives up on an ask after 30 minutes (MCP_TOOL_TIMEOUT); Mel says no a little before.
    static let askTimeout: Duration = .seconds(25 * 60)

    /// A build run's ask (OQ #40). Spec files are refused without asking and what the user already allowed for
    /// this task or project goes through; anything else waits for Allow or Deny on the Build aside or a banner.
    func ask(_ ask: PermissionAsk, task: Int) async -> Bool {
        if ask.isProtected(root: projectFolder.resolvingSymlinksInPath().path(percentEncoded: false)) { return false }
        if app?.allowsAll(in: projectFolder) == true { return true }
        if ask.isAllowed(by: taskAllowed[task, default: []].union(projectAllowed)) { return true }
        asks.append(ask)
        app?.notifyAsk("Task \(task) \(ask.isCommand ? "wants to run a command" : "wants to change a file")", ask.detail, spec.id, ask.id)
        let expiry = Task { [weak self] in
            try await Task.sleep(for: Self.askTimeout)
            self?.answer(ask: ask.id, allow: nil)
        }
        defer { expiry.cancel() }
        return await withCheckedContinuation { replies[ask.id] = $0 }
    }

    /// Allow for as long as `scope` says, or Deny (nil). From the Build aside or the banner.
    func answer(ask id: PermissionAsk.ID, allow scope: PermissionScope?) {
        guard let i = asks.firstIndex(where: { $0.id == id }) else { return }
        let ask = asks.remove(at: i)
        app?.withdrawAsk(id)
        switch scope {
        case .task: if let task = runningTask { taskAllowed[task, default: []].formUnion(ask.rules) }
        case .project:
            projectAllowed += ask.rules.filter { !projectAllowed.contains($0) }
            let place = place
            Task {
                do { try await app?.allow(ask.rules, in: projectFolder) } catch { problems[place] = "Couldn’t save the allowed command: \(error.localizedDescription)" }
            }
        case .once, nil: break
        }
        replies.removeValue(forKey: id)?.resume(returning: scope != nil)
    }
}
