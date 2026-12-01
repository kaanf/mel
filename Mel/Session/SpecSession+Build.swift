import Foundation
import MelAgent
import MelSpec
import MelStorage
import MelSystem

extension SpecSession {
    // MARK: - Build (V2-36)

    func status(of task: SpecTask) -> TaskStatus { spec.status(of: task, in: steps) }

    /// REQUIREMENTS.md's criteria by id, without their delta tag (the board's Roadmap, Build's checks).
    var criteria: [String: String] {
        Dictionary((blocks[.requirements] ?? []).compactMap { block -> (String, String)? in
            if case .criterion(let id, let text) = block { (id, ProjectSpec.tag(of: text)?.text ?? text) } else { nil }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// Git has a commit with the task's `Mel-Task:` line since its run started. True when git
    /// can't tell (no repo, a run from before 0.7): only a known miss holds the task back.
    private func isCommitted(_ task: SpecTask) async -> Bool {
        guard let base = spec.runs?[task.number]?.base else { return true }
        let found = await Git.hasCommit(with: task.trailer(slug: slug), since: base, in: projectFolder)
        if found == false { uncommitted.insert(task.number) } else { uncommitted.remove(task.number) }
        return found != false
    }

    /// After a run: Mel runs the task's verify command on this Mac. No agent, no tokens.
    func check(_ task: SpecTask) async {
        guard let app, !task.verify.isEmpty, !checking.contains(task.number), tellingTask != task.number else { return }
        checking.insert(task.number)
        guard await isCommitted(task) else {
            checking.remove(task.number)
            return
        }
        var result = await app.runCheck(task.verify, projectFolder)
        if result.passed, Acceptance.ranNoTests(result.output) {
            result = Check.Result(passed: false, output: "The check ran no tests, so it proves nothing. Make `\(task.verify)` run this task's tests.\n\(result.output)")
        }
        if result.passed, let changed = await changedTests(task), !changed.isEmpty {
            result = Check.Result(passed: false, output: "These tests were written before the task was built and must not change: \(changed.joined(separator: ", ")). Put them back and make the code pass them.")
        }
        if result.passed, let broken = await phaseCheck(after: task) { result = broken }
        checking.remove(task.number)
        spec.finished(task.number, passed: result.passed, output: result.output, of: tasks)
        if result.passed { await publish() }
    }

    // MARK: Tests before building (OQ #55)

    /// The agent Settings names writes the task's tests from its test items. Mel keeps only test files
    /// (anything else goes into a stash the user can get back), checks that a test names every item and
    /// commits them. A run that fails or stops leaves nothing behind and the task ready again.
    private func writeTests(_ task: SpecTask, commands: [String]) async -> Bool {
        work = .writingTests(task: task.number)
        activity = []
        let start = Date.now
        let end = await testRun(task.testPrompt(slug: slug, of: tasks.count), task: task.number, commands: commands)
        work = .idle
        testSpans[task.number] = start...Date.now
        let changed = await Git.uncommitted(in: projectFolder, excluding: melPaths) ?? []
        let tests = changed.filter(Acceptance.isTestPath)
        // nil: kept; "": quiet (stopped by the user, or the error is already on the card).
        var problem: String?
        switch end {
        case .done:
            let missing = Acceptance.untested(task.testItems, in: await Self.read(tests, in: projectFolder))
            // An earlier task's test file may gain cases, never lose or change one.
            let rewritten = await Git.linesRemoved(in: tests.filter(spec.lockedTests.contains), in: projectFolder) ?? []
            if tests.isEmpty {
                problem = "The tests run wrote no test files. Run again to try once more."
            } else if !rewritten.isEmpty {
                problem = "The tests run changed earlier tasks’ tests in \(rewritten.joined(separator: ", ")). Run again to write them again."
            } else if !missing.isEmpty {
                problem = "No test names \(missing.map(\.id).joined(separator: ", ")). Run again to write the tests again."
            }
        case .stopped(.user), .refused:
            problem = ""
        case .stopped(let reason):
            problem = Self.message(reason)
        }
        do {
            try await Git.stash(paths: problem == nil ? changed.filter { !tests.contains($0) } : changed,
                                message: "Mel: put aside after task \(task.number)'s tests run", in: projectFolder)
            if problem == nil {
                try await Git.commit(paths: tests, message: "test: task \(task.number) tests\n\nMel-Tests: \(slug)/\(task.number)", in: projectFolder)
                // The build run is judged from here: the tests' own commit isn't a change to them.
                if let head = await Git.head(at: projectFolder) { spec.rebased(task.number, on: head) }
            }
        } catch {
            problem = "Couldn’t keep the tests: \(error.localizedDescription)"
        }
        if let problem {
            spec.reopen(task.number)
            if !problem.isEmpty { problems[.task(task.number)] = problem }
            return false
        }
        spec.tested(task.number, files: tests)
        return true
    }

    @concurrent private static func read(_ paths: [String], in folder: URL) async -> [String] {
        paths.compactMap { try? String(contentsOf: folder.appending(path: $0), encoding: .utf8) }
    }

    /// The locked tests the task's runs changed since it started; nil when git can't tell.
    private func changedTests(_ task: SpecTask) async -> [String]? {
        guard let base = spec.runs?[task.number]?.base, !spec.lockedTests.isEmpty,
              let changed = await Git.changed(since: base, in: projectFolder) else { return nil }
        return changed.filter(spec.lockedTests.contains)
    }

    /// The last task of a phase passed: every done task's check runs again, so a later task that broke an
    /// earlier one fails here (OQ #55). Nil when all still pass.
    private func phaseCheck(after task: SpecTask) async -> Check.Result? {
        guard let app else { return nil }
        let phase = tasks.filter { $0.phase == task.phase && $0.number != task.number }
        guard phase.allSatisfy({ if case .done = status(of: $0) { true } else { false } }) else { return nil }
        var seen: Set<String> = [task.verify]
        for done in tasks where done.number != task.number && !done.verify.isEmpty && seen.insert(done.verify).inserted {
            guard case .done = status(of: done) else { continue }
            let result = await app.runCheck(done.verify, projectFolder)
            if !result.passed {
                return Check.Result(passed: false, output: "Task \(done.number)'s check fails now\(task.phase.isEmpty ? "" : ", at the end of \(task.phase)"): `\(done.verify)`. Fix it without changing its tests.\n\(result.output)")
            }
        }
        return nil
    }

    /// After a run of a task with no check in the plan: done once its commit is there.
    func markDone(_ task: SpecTask) async {
        guard await isCommitted(task) else { return }
        if let broken = await phaseCheck(after: task) {
            spec.finished(task.number, passed: false, output: broken.output, of: tasks)
            return
        }
        spec.finished(task.number, passed: true, byHand: true, of: tasks)
        await publish()
    }

    /// V2-44: Looks right on a try item, or Change.
    func tried(_ item: DoneItem, _ checked: Bool) {
        spec.tried(item.id, checked)
    }

    /// The agent Settings names for the tests, for the Build card's lines.
    var testWriter: String { app?.testAgent.name ?? TestAgent.claudeCode.name }

    func reopen(_ task: SpecTask) {
        spec.reopen(task.number)
    }

    /// "Start over" on the built banner: every task back to the start.
    func startOver() {
        spec.startOver()
    }

    // MARK: - Run in Mel (V2-17, OQ #39–42)

    static let buildStepLimit = 200
    /// `specs/<slug>`, the project spec and Mel's state: Mel writes them, so they never block Run or go into a task's stash.
    var melPaths: [String] { [String(spec.folder.path(percentEncoded: false).dropFirst(projectFolder.path(percentEncoded: false).count)).trimmingCharacters(in: ["/"]), "specs/project", ".mel"] }
    /// The spec's branch; every task commits to it (OQ #41).
    var branch: String { "mel/\(slug)" }

    /// Run: Claude Code builds the task in the background, allowed only its folders, its check and
    /// git commit. A stopped task goes on in the same session with its changes. When it ends, the
    /// report goes on the card, its decisions into DECISIONS.md, and Mel runs the check.
    func run(_ task: SpecTask, answer: String? = nil) async {
        guard work == .idle, let app, !app.isAgentBusy else { return }
        problems[.task(task.number)] = nil
        guard await Git.isRepository(projectFolder) else {
            problems[.task(task.number)] = "Run needs a git repository in \(projectFolder.lastPathComponent)."
            return
        }
        // A check that can't run here would cost a whole run that proves nothing.
        if let tool = Check.tool(of: task.verify), await !app.hasTool(tool, projectFolder) {
            problems[.task(task.number)] = "The check needs \(tool), which isn’t installed or isn’t on your shell’s PATH. Install it, then Run again."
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
            spec.started(task.number)
            if let head = await Git.head(at: projectFolder) { spec.based(task.number, on: head) }
        } else {
            spec.resumed(task.number)
        }
        // The check as one command the tests and build runs may call (Claude Code splits compound commands for its rules).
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
        if resume == nil, !task.testItems.isEmpty, spec.tests?[task.number] == nil {
            guard await writeTests(task, commands: commands) else { return }
        }
        uncommitted.remove(task.number)
        work = .building(task: task.number)
        activity = []
        buildText = ""
        buildStatus = nil
        denied = []
        let failed: String? = if case .failed(let output) = status { output } else { nil }
        let prompt = resume == nil ? task.runPrompt(slug: slug, of: tasks.count, tests: spec.tests?[task.number] ?? [], locked: spec.lockedTests)
            : answer.map(task.answerPrompt) ?? failed.map { task.fixRunPrompt(slug: slug, output: $0) } ?? "Go on with task \(task.number) from where you stopped; your changes are still there. End with the JSON object, as before."
        projectAllowed = await ProjectStore.readAllowed(project: projectFolder)
        let access = BuildAccess(folders: task.changes, commands: commands, rules: projectAllowed + (taskAllowed[task.number] ?? []).sorted(), locked: spec.lockedTests)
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

    /// A chip on a part's report (V2-37): Mel changes the spec to the other choice, then builds only
    /// that part again, saved as a new commit on top (OQ #52).
    func rechoose(_ task: SpecTask, decision: BuildReport.Decision, choice: String) async {
        let chosen = decision.choices.first ?? decision.title
        guard await tell("\(decision.title): \(choice) instead of \(chosen).", task: task), spec.unplacedChange == nil, lastChange != nil else { return }
        reopen(task)
        await run(task)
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
