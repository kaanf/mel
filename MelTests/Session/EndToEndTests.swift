import Foundation
import Synchronization
import Testing
import MelAgent
import MelSpec
import MelStorage
import MelSystem
@testable import Mel

/// The fixtures live in the MelAgentTests bundle; the app's tests read them from the source tree.
nonisolated private let fixtures = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "MelKit/Tests/MelAgentTests/Fixtures")

/// The runs a test expects, in order, and the requests Mel actually made.
nonisolated private final class Script: Sendable {
    private struct State {
        var runs: [(fixture: String, mode: [String])]
        var requests: [AgentRequest] = []
        var claudeArguments: [[String]] = []
    }
    private let state: Mutex<State>

    init(_ runs: [(String, [String])]) { state = Mutex(State(runs: runs.map { ($0.0, $0.1) })) }

    var requests: [AgentRequest] { state.withLock { $0.requests } }
    var claudeArguments: [[String]] { state.withLock { $0.claudeArguments } }

    func next(for request: AgentRequest) -> (URL, [String]) {
        state.withLock { s in
            s.requests.append(request)
            s.claudeArguments.append(ClaudeCode().arguments(for: request))
            // A run the test didn't expect fails (no such fixture) instead of crashing the suite.
            let run = s.runs.isEmpty ? ("unexpected-run", []) : s.runs.removeFirst()
            return (fixtures.appending(path: run.0), run.1)
        }
    }
}

/// Claude Code's own parsing and environment; the process is `fake-claude.sh` replaying the next run.
nonisolated private struct ScriptedClaude: AgentAdapter {
    let script: Script

    func detect(extraPaths: [String]) async -> AgentStatus { .missing }
    func loginCommand(executable: URL) -> String { "" }
    func arguments(for request: AgentRequest) -> [String] {
        let (fixture, mode) = script.next(for: request)
        return [fixtures.appending(path: "fake-claude.sh").path, fixture.path] + mode
    }
    func environment(path: String) -> [String: String] { ClaudeCode().environment(path: path) }
    func parse(line: Substring) -> [AgentEvent] { ClaudeCode().parse(line: line) }
}

/// The real AgentRunner, ClaudeCode parsing and disk, with `fake-claude.sh` in place of `claude`, on the board.
@MainActor
final class EndToEndTests {
    let parent = FileManager.default.temporaryDirectory.appending(path: "mel-e2e-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var notifications: [String] = []

    private func makeApp(_ runs: [(String, [String])]) -> (AppState, Script) {
        let script = Script(runs)
        let app = AppState(adapter: ScriptedClaude(script: script),
                           makeRunner: { AgentRunner(adapter: ScriptedClaude(script: script), executable: $0) },
                           defaults: UserDefaults(suiteName: "mel-e2e-\(UUID().uuidString)")!)
        app.agent = .ready(executable: URL(filePath: "/bin/sh"), version: "test")
        app.developerFolder = parent.appending(path: "Developer", directoryHint: .isDirectory)
        app.notify = { [unowned self] title, _, _ in notifications.append(title) }
        app.authorizeNotifications = {}
        app.hasTool = { _, _ in true }
        return (app, script)
    }

    /// A project folder with a README, added to the library.
    private func project(_ app: AppState, _ name: String) throws -> Project {
        let folder = parent.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "# \(name)\n".write(to: folder.appending(path: "README.md"), atomically: true, encoding: .utf8)
        return try app.addProject(folder)
    }

    private func newSpec(_ app: AppState, _ name: String = "Yoga Studio", size: SpecSize = .product) throws -> SpecSession {
        try app.createSpec(name: name, idea: "Members book yoga classes and buy class packs.", size: size, project: nil, parent: parent)
    }

    private func wait(_ what: String, until done: () -> Bool) async throws {
        for _ in 0..<500 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(done(), "timed out waiting for \(what)")
    }

    private func text(_ session: SpecSession, _ path: String) throws -> String {
        try String(contentsOf: session.spec.folder.appending(path: path), encoding: .utf8)
    }

    /// Writes every file of the spec and checks the disk matches the session.
    private func expectOnDisk(_ session: SpecSession) async throws {
        await session.flush()
        for kind in session.spec.size.files {
            #expect(try text(session, kind.fileName) == session.documents[kind])
            #expect(!(try text(session, kind.fileName)).contains("<!-- mel:"))
        }
        #expect(try SpecStore.loadState(in: session.spec.folder) == session.spec)
    }

    @Test func quickFix() async throws {
        let (app, script) = makeApp([("e2e/v2/qf-intake.jsonl", []), ("e2e/v2/qf-spec.jsonl", [])])
        let project = try project(app, "yoga")
        let session = try app.createSpec(name: "Double booking", idea: "Two taps book twice.", size: .quickFix, project: project)

        await session.start()
        #expect(session.spec.intakeCard?.text == "How should the fix be verified?")
        #expect(script.claudeArguments[0].contains("--no-session-persistence"))
        await session.answerIntake(.option(0, note: nil))

        // One file, no check: the plan is ready.
        #expect(session.spec.stage == .board)
        #expect(session.documents[.spec]?.hasPrefix("# Spec\n\n## What breaks\n\nTwo quick taps") == true)
        #expect(session.documents[.spec]?.hasSuffix("## Out of scope\n\n- Waitlist\n") == true)
        #expect(script.requests[1].prompt.contains("How should the fix be verified? A unit test"))
        #expect(session.spec.isReady)
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        #expect(session.spec.stage == .done)
        #expect(session.tasks.map { $0.buildPrompt(slug: "double-booking", of: 1) } == ["Task 1 of 1 in specs/double-booking.\nRead AGENTS.md first, then only: SPEC.md.\nBuild: the fix SPEC.md describes.\nWhen it's done, commit with a Conventional Commits message (feat:, fix: …) whose last line is: Mel-Task: double-booking/1\nIf the plan doesn’t fit what you find, stop and say why instead of changing the plan."])
        try await expectOnDisk(session)
        #expect(script.requests.count == 2)
        #expect(script.requests.allSatisfy { $0.workingDirectory == project.folder })
    }

    @Test func featureWithProjectContextAndAttachments() async throws {
        let (app, script) = makeApp([
            ("claude-2.1.311-project-context.jsonl", []),
            ("e2e/v2/ft-intake.jsonl", []),
            ("e2e/v2/ft-requirements.jsonl", []),
            ("e2e/v2/ft-architecture.jsonl", []),
            ("e2e/v2/ft-tasks.jsonl", []),
            ("e2e/v2/ft-analyze.jsonl", []),
        ])
        let project = try project(app, "focus-timer")

        // The project is read once; Mel writes `specs/project/`.
        await app.readContext(of: project)
        #expect(app.contextErrors.isEmpty)
        #expect(app.readingContext.isEmpty)
        #expect(app.contexts[project.id]?.modules.isEmpty == false)
        #expect(app.projects.first?.hasContext == true)
        #expect(ProjectStore.readContext(project: project.folder) == app.contexts[project.id])

        // New with an attached log file.
        let log = parent.appending(path: "crash.log")
        try "Fatal error at launch".write(to: log, atomically: true, encoding: .utf8)
        let session = try app.createSpec(name: "Waitlist", idea: "Members join a waitlist for full classes.", size: .feature, project: project)
        try await session.attach([log])

        await session.start()
        #expect(session.spec.questions.count == 2)
        #expect(script.requests[1].prompt.contains("FocusTimer is a command-line Pomodoro timer"))
        #expect(script.requests[1].prompt.contains("specs/waitlist/.mel/attachments/crash.log"))

        // Skip after one answer: the other becomes Mel's guess. Then the files, one at a time.
        await session.answerIntake(.option(0, note: nil))
        await session.skipIntake()
        #expect(script.requests[2].prompt.contains("FocusTimer is a command-line Pomodoro timer"))
        #expect(script.requests[2].prompt.contains("- Is there a booking limit per member?\n- Edge cases"))
        #expect(session.documents[.requirements]?.hasPrefix("# Requirements\n\n## 1. Waitlist\n\nP1 · MVP") == true)
        #expect(session.summary(.requirements).criteria == 1)
        for _ in 0..<3 where !session.spec.isReady { await session.writeNow() }

        // The check: no tools, a reply in a JSON fence, no contradictions.
        #expect(script.requests[5].allowsTools == false)
        #expect(session.spec.analyze == .passed)
        #expect(session.spec.analysis?.coverage.first?.id == "1.1")
        #expect(session.summary(.tasks).uncoveredCriteria.isEmpty)
        #expect(session.spec.isReady)

        let agents = project.folder.appending(path: "AGENTS.md")
        #expect(!FileManager.default.fileExists(atPath: agents.path))
        try await session.startBuilding(commitToGit: false, writeAgentsFile: true)
        #expect(session.spec.stage == .done)
        #expect(try text(session, "prompts/task-01.md").contains("Waitlist store"))
        let agentsText = try String(contentsOf: agents, encoding: .utf8)
        #expect(agentsText.contains("## Spec: Waitlist"))
        #expect(agentsText.contains("`specs/project/`"))
        #expect(session.decisions.map(\.title) == ["Should the schedule work offline?"])
        try await expectOnDisk(session)
        #expect(script.requests.count == 6)

        // The sidebar's groups: Building after the handoff, Done when the user says so.
        session.setBuild(.building)
        session.setBuild(.done)
        #expect(app.specs.first?.build == .done)
    }

    /// Wave 9 through the real runner and parser: Run on a Feature's first task stops on a question,
    /// the answer resumes the session and ends with a report, git has the commit, the check passes.
    @Test func featureBuildsInMel() async throws {
        let (app, script) = makeApp([
            ("e2e/v2/ft-intake.jsonl", []),
            ("e2e/v2/ft-requirements.jsonl", []),
            ("e2e/v2/ft-architecture.jsonl", []),
            ("e2e/v2/ft-tasks.jsonl", []),
            ("e2e/v2/ft-analyze.jsonl", []),
            ("e2e/v2/ft-build-question.jsonl", []),
            ("e2e/v2/ft-build-report.jsonl", []),
        ])
        let session = try newSpec(app, "Waitlist", size: .feature)
        let repo = session.spec.project
        for arguments in [["init", "--quiet"], ["add", "-A"], ["commit", "--quiet", "-m", "Start"]] { try git(repo, arguments) }
        await session.start()
        await session.skipIntake()
        for _ in 0..<3 where !session.spec.isReady { await session.writeNow() }
        #expect(session.spec.isReady)
        try await session.startBuilding(commitToGit: true, writeAgentsFile: false)
        let task = session.tasks[0]

        await session.run(task)
        guard case .asking(let question) = session.status(of: task) else { Issue.record("task 1 should ask"); return }
        #expect(question.title == "How long is a freed spot held?")
        let build = try #require(script.claudeArguments.last)
        #expect(build[build.firstIndex(of: "--model")! + 1] == "claude-sonnet-5-5")
        #expect(build.contains("Bash(sh specs/waitlist/.mel/checks/task-1.sh)"))
        #expect(build.contains { $0.hasPrefix("Edit(//") })
        #expect(try String(contentsOf: repo.appending(path: "specs/waitlist/.mel/checks/task-1.sh"), encoding: .utf8) == "swift test --filter Waitlist\n")
        #expect(Git.branch(at: repo) == "mel/waitlist")

        await session.answer(task, with: "2 hours")
        #expect(script.requests.last?.resumeSessionID == "e2e00000-0000-4000-8000-000000000020")
        let run = try #require(session.spec.runs?[task.number])
        #expect(run.report?.works == ["Members can join the waitlist for a full class."])
        #expect(run.report?.refused == ["Bash: rm -rf .build"])
        #expect(run.tokens == 2_910 + 3_510)
        #expect(session.decisions.prefix(2).map(\.title) == ["The waitlist is kept on the phone", "How long is a freed spot held?"])
        #expect(session.activity.map(\.text).contains("run swift test --filter Waitlist"))

        // The fake agent commits nothing: Mel waits for the commit, then the check passes.
        #expect(session.uncommitted == [task.number])
        try git(repo, ["commit", "--quiet", "--allow-empty", "-m", "feat: waitlist store\n\n" + task.trailer(slug: "waitlist")])
        app.runCheck = { _, _ in Check.Result(passed: true, output: "") }
        await session.check(task)
        if case .done = session.status(of: task) {} else { Issue.record("task 1 should be done") }
        #expect(script.requests.count == 7)
    }

    /// 9.4 through the real runner: a task run in Mel whose check fails goes on in its session with the
    /// output, passes, and Merge into main brings the spec branch back into main and deletes it.
    @Test func featureFixesAFailedCheckThenMergesIntoMain() async throws {
        let (app, script) = makeApp([
            ("e2e/v2/ft-intake.jsonl", []),
            ("e2e/v2/ft-requirements.jsonl", []),
            ("e2e/v2/ft-architecture.jsonl", []),
            ("e2e/v2/ft-tasks.jsonl", []),
            ("e2e/v2/ft-analyze.jsonl", []),
            ("e2e/v2/ft-build-report.jsonl", []),
            ("e2e/v2/ft-build-report.jsonl", []),
        ])
        let session = try newSpec(app, "Waitlist", size: .feature)
        let repo = session.spec.project
        for arguments in [["init", "--quiet", "-b", "main"], ["add", "-A"], ["commit", "--quiet", "-m", "Start"]] { try git(repo, arguments) }
        await session.start()
        await session.skipIntake()
        for _ in 0..<3 where !session.spec.isReady { await session.writeNow() }
        try await session.startBuilding(commitToGit: true, writeAgentsFile: false)
        let task = session.tasks[0]
        app.runCheck = { _, _ in Check.Result(passed: false, output: "Waitlist.swift:12: expected 2 hours") }

        await session.run(task)
        #expect(session.spec.base == "main")
        try git(repo, ["commit", "--quiet", "--allow-empty", "-m", "feat: waitlist store\n\n" + task.trailer(slug: "waitlist")])
        await session.check(task)
        guard case .failed = session.status(of: task) else { Issue.record("the check should fail"); return }

        app.runCheck = { _, _ in Check.Result(passed: true, output: "") }
        await session.run(task)
        let fix = try #require(script.requests.last)
        #expect(fix.resumeSessionID == "e2e00000-0000-4000-8000-000000000020")
        #expect(fix.prompt.contains("The check failed:\nWaitlist.swift:12: expected 2 hours"))
        #expect(session.spec.build == .done)

        await session.mergeIntoMain()
        #expect(session.spec.mergedInto == "main")
        #expect(Git.branch(at: repo) == "main")
        #expect(!(await Git.hasBranch("mel/waitlist", in: repo)))
        #expect(script.requests.count == 7)
    }

    /// GH-4 with a fake `gh` and a bare repo as origin's push URL: Start Building pushes main, each
    /// task done pushes the spec branch, the last one opens the pull request, Merge merges it.
    @Test func featureShipsThroughGitHub() async throws {
        let (app, _) = makeApp([
            ("e2e/v2/ft-intake.jsonl", []),
            ("e2e/v2/ft-requirements.jsonl", []),
            ("e2e/v2/ft-architecture.jsonl", []),
            ("e2e/v2/ft-tasks.jsonl", []),
            ("e2e/v2/ft-analyze.jsonl", []),
        ])
        let repo = parent.appending(path: "waitlist-app", directoryHint: .isDirectory)
        let remote = parent.appending(path: "remote.git", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try "# Waitlist\n".write(to: repo.appending(path: "README.md"), atomically: true, encoding: .utf8)
        try git(parent, ["init", "--quiet", "--bare", remote.path])
        for arguments in [["init", "--quiet", "-b", "main"], ["add", "-A"], ["commit", "--quiet", "-m", "Start"],
                          ["remote", "add", "origin", "https://github.com/kaanf/waitlist-app.git"], ["remote", "set-url", "--push", "origin", remote.path]] {
            try git(repo, arguments)
        }
        let gh = parent.appending(path: "gh")
        try """
            #!/bin/sh
            echo "$@" >> "$(dirname "$0")/gh.log"
            case "$1 $2" in
            "pr create") echo "https://github.com/kaanf/waitlist-app/pull/7" ;;
            "pr view") echo '{"state":"OPEN","statusCheckRollup":[{"name":"test","status":"COMPLETED","conclusion":"SUCCESS"}]}' ;;
            esac

            """.write(to: gh, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh.path)
        app.gitHubCLI = GitHubCLI(executable: gh)
        let project = try app.addProject(repo)
        #expect(app.remotes[project.id] == "kaanf/waitlist-app")

        let session = try app.createSpec(name: "Waitlist", idea: "Members join a waitlist for full classes.", size: .feature, project: project)
        await session.start()
        await session.skipIntake()
        for _ in 0..<3 where !session.spec.isReady { await session.writeNow() }
        try await session.startBuilding(commitToGit: true, writeAgentsFile: false)
        let pushed = { (branch: String) in FileManager.default.fileExists(atPath: remote.appending(path: "refs/heads/\(branch)").path) }
        #expect(pushed("main"))
        #expect(session.problems[.push] == nil)

        // Each task on the spec branch: one commit per task, then done.
        try git(repo, ["checkout", "--quiet", "-b", session.branch])
        for task in session.tasks {
            session.spec.started(task.number)
            session.spec.based(task.number, on: try #require(await Git.head(at: repo)))
            try git(repo, ["commit", "--quiet", "--allow-empty", "-m", "feat: task \(task.number)\n\n" + task.trailer(slug: "waitlist")])
            await session.markDone(task)
            #expect(session.spec.runs?[task.number]?.pushed == true)
        }
        #expect(pushed(session.branch))
        let pull = try #require(session.spec.pullRequest)
        #expect(pull.number == 7 && !pull.merged)
        #expect(session.pullStatus?.checks.map(\.name) == ["test"])

        await session.mergePullRequest(auto: false)
        #expect(session.spec.pullRequest?.merged == true)
        #expect(session.spec.sidebarNote == "Merged · #7")
        let log = try String(contentsOf: parent.appending(path: "gh.log"), encoding: .utf8).split(separator: "\n")
        #expect(log.first?.hasPrefix("pr create --head mel/waitlist --title Waitlist --body Built by Mel") == true)
        #expect(log.last == "pr merge 7 --squash --delete-branch")
    }

    /// V2-35 with a fake `gh`: one issue per task with the spec's label; a task sent once isn't sent again.
    @Test func tasksAreSentAsGitHubIssuesOnce() async throws {
        let (app, _) = makeApp([
            ("e2e/v2/ft-intake.jsonl", []),
            ("e2e/v2/ft-requirements.jsonl", []),
            ("e2e/v2/ft-architecture.jsonl", []),
            ("e2e/v2/ft-tasks.jsonl", []),
            ("e2e/v2/ft-analyze.jsonl", []),
        ])
        let repo = parent.appending(path: "waitlist-app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try "# Waitlist\n".write(to: repo.appending(path: "README.md"), atomically: true, encoding: .utf8)
        for arguments in [["init", "--quiet", "-b", "main"], ["add", "-A"], ["commit", "--quiet", "-m", "Start"], ["remote", "add", "origin", "https://github.com/kaanf/waitlist-app.git"]] {
            try git(repo, arguments)
        }
        let gh = parent.appending(path: "gh")
        try """
            #!/bin/sh
            echo "$@" >> "$(dirname "$0")/gh.log"
            case "$1 $2" in
            "issue create") echo "https://github.com/kaanf/waitlist-app/issues/12" ;;
            esac

            """.write(to: gh, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh.path)
        app.gitHubCLI = GitHubCLI(executable: gh)
        let project = try app.addProject(repo)
        let session = try app.createSpec(name: "Waitlist", idea: "Members join a waitlist for full classes.", size: .feature, project: project)
        await session.start()
        await session.skipIntake()
        for _ in 0..<3 where !session.spec.isReady { await session.writeNow() }

        await session.sendTasks(to: .github, team: nil, checklist: true, milestones: true)
        #expect(session.spec.issues == [1: "#12"])
        #expect(session.sendResult == "Created 1 GitHub issue (#12)")
        let log = try String(contentsOf: parent.appending(path: "gh.log"), encoding: .utf8)
        #expect(log.contains("label create mel · waitlist --force"))
        #expect(log.contains("issue create --title Waitlist store --body Task 1 of the spec `specs/waitlist`"))
        #expect(log.contains("--label mel · waitlist"))

        await session.sendTasks(to: .github, team: nil, checklist: true, milestones: true)
        #expect(try String(contentsOf: parent.appending(path: "gh.log"), encoding: .utf8).components(separatedBy: "issue create").count == 2)
    }

    private func git(_ repo: URL, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-c", "user.name=Mel Tests", "-c", "user.email=tests@example.com"] + arguments
        process.currentDirectoryURL = repo
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
    }

    /// A New product on the board: gating, one change run for an answer, Mel's own check as a card,
    /// a change that can't be placed, and what costs no run at all.
    @Test func productOnTheBoard() async throws {
        let (app, script) = makeApp([
            ("e2e/v2/pr-intake.jsonl", []),
            ("e2e/v2/pr-product.jsonl", []),
            ("e2e/v2/pr-requirements-asked.jsonl", []),
            ("e2e/v2/pr-change-answer.jsonl", []),
            ("e2e/v2/pr-experience.jsonl", []),
            ("e2e/v2/pr-architecture.jsonl", []),
            ("e2e/v2/pr-tasks.jsonl", []),
            ("e2e/v2/pr-analyze-issues.jsonl", []),
            ("e2e/v2/pr-change-task.jsonl", []),
            ("e2e/v2/pr-change-unplaced.jsonl", []),
            ("e2e/v2/pr-architecture.jsonl", []),
            ("e2e/v2/pr-change-remove.jsonl", []),
        ])
        let session = try app.createSpec(name: Spec.untitledName, idea: "Members book yoga classes and buy class packs.", size: .product, project: nil, parent: parent)
        await session.start()
        #expect(session.spec.name == "Yoga Studio Booking")   // the intake names it, and its folders
        #expect(session.spec.folder.path.hasSuffix("/yoga-studio-booking/specs/yoga-studio-booking"))
        await session.answerIntake(.option(0, note: nil))
        await session.answerIntake(.text("iPhone, then Android"))

        // Files one at a time: EXPERIENCE.md waits for the question REQUIREMENTS.md asked.
        #expect(script.requests.count == 3)
        #expect(script.requests[1].prompt.contains("Which platforms first? iPhone, then Android"))
        #expect(session.spec.written == [.product, .requirements])
        #expect(session.spec.openCards.map(\.text) == ["How long is a waitlist spot held?"])
        #expect(session.spec.gate?.file == .experience)
        #expect(session.documents[.requirements]?.contains("mel:questions") == false)

        // The answer goes in as one patch, then the rest is written and checked.
        await session.answerCard(try #require(session.spec.openCards.first?.id), .option(0, note: nil))
        #expect(script.requests[3].allowsTools)
        #expect(script.requests[3].prompt.contains("How long is a waitlist spot held?"))
        #expect(session.documents[.requirements]?.contains("- 3.2 WHEN a waitlist spot is offered, THE APP SHALL hold it for 2 hours.") == true)
        #expect(session.documents[.requirements]?.hasPrefix("# Requirements\n\n## 1. Book a class\n\nP1 · MVP") == true)   // the rest word for word
        #expect(session.spec.written == SpecSize.product.files)
        #expect(script.requests.count == 8)

        // The agent found no contradiction; Mel's own check by ID found a P1 criterion without a task.
        let issue = try #require(session.spec.openCards.first)
        #expect(session.spec.openCards.count == 1)
        #expect(issue.text.contains("2.1"))
        #expect(!session.spec.isReady)
        await session.answerCard(issue.id, .option(issue.options.count - 1, note: nil))
        #expect(script.requests.count == 9)
        #expect(session.tasks.map(\.title) == ["Booking store", "Class packs"])
        #expect(session.spec.analyze == .passed)   // checked again for free
        #expect(session.spec.isReady)

        // Tell Mel: one edit has no place in ARCHITECTURE.md, so nothing changes until the user chooses.
        let before = session.documents
        #expect(await session.tell("Members can book while offline."))
        #expect(session.spec.unplacedChange?.files == [.architecture])
        #expect(session.documents == before)
        await session.rewriteUnplaced()
        #expect(script.requests.count == 11)
        #expect(script.requests[10].prompt.contains("Members can book while offline."))
        #expect(session.spec.unplacedChange == nil)
        #expect(session.documents[.requirements]?.contains("- A booking made offline waits and syncs later.") == true)   // the edit that did fit
        #expect(session.lastChange?.line == "Rewrote ARCHITECTURE.md")

        // Remove: Mel cuts the story itself; one run looks for what was built on it (nothing here).
        #expect(session.removal(ofStory: "3")?.summary == "Also removes requirements 3.1 and 3.2.")
        await session.removeStory("3")
        #expect(script.requests.count == 12)
        #expect(script.requests[11].prompt.contains("Story 3 “Waitlist” was removed from REQUIREMENTS.md"))
        #expect(session.documents[.requirements]?.contains("## 3. Waitlist") == false)
        #expect(session.spec.removedStories?.map(\.id) == ["3"])

        // Free: a scope move is a text edit.
        session.moveStory("2", toLater: true)
        #expect(session.stories.map(\.isFirst) == [true, false])
        #expect(script.requests.count == 12)
        #expect(session.spec.tokenTotal == 0)   // the scripted results carry no usage

        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        #expect(session.spec.stage == .done)
        #expect(try text(session, "prompts/task-02.md").contains("Class packs"))
        #expect(session.decisions.map(\.source).contains("Tell Mel") == false)   // the rewrite's decision stands in for it
        #expect(session.decisions.contains { $0.title == "Rewrote ARCHITECTURE.md" })
        #expect(session.decisions.contains { $0.title.hasPrefix("Removed: ") })
        try await expectOnDisk(session)
    }

    /// A spec's intake runs while the project is still being read: nothing waits for the context.
    @Test func startReadsTheProjectInTheBackground() async throws {
        let (app, script) = makeApp([("claude-2.1.311-project-context.jsonl", []), ("e2e/v2/ft-intake.jsonl", [])])
        let folder = parent.appending(path: "focus-timer", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "# FocusTimer\n".write(to: folder.appending(path: "README.md"), atomically: true, encoding: .utf8)

        let project = try app.startProject(folder)
        #expect(app.currentProject == project)
        try await wait("the context run") { script.requests.count == 1 }
        let session = try app.createSpec(name: "Waitlist", idea: "Members join a waitlist.", size: .feature, project: project)
        await session.start()
        #expect(session.problems.isEmpty)
        #expect(session.spec.questions.count == 2)
        try await wait("the context") { app.projects.first?.hasContext == true }
        #expect(app.readingContext.isEmpty)
    }

    @Test func oneSpecRunsAtATime() async throws {
        let (app, script) = makeApp([("e2e/v2/pr-requirements-partial.jsonl", ["hang"])])
        let first = try newSpec(app, "First")
        let second = try newSpec(app, "Second")

        let running = Task { await first.start() }
        try await wait("the first run") { first.isRunning && script.requests.count == 1 }
        await second.start()
        #expect(second.problems[.plan] != nil)
        #expect(!second.isRunning)
        #expect(script.requests.count == 1)

        await first.stop()
        await running.value
        #expect(app.runningSpecID == nil)
        #expect(first.problems.isEmpty)   // a user Stop isn't an error
    }

    @Test func unknownSessionOnResumeRedraftsTheFile() async throws {
        let (app, script) = makeApp([
            ("e2e/v2/pr-intake.jsonl", []),
            ("e2e/v2/pr-product.jsonl", []),
            ("e2e/v2/pr-requirements-partial.jsonl", ["hang"]),
            ("claude-2.1.311-unknown-resume.jsonl", []),
            ("e2e/v2/pr-requirements-full.jsonl", []),
            ("e2e/v2/pr-requirements-partial.jsonl", ["hang"]),   // stands in for EXPERIENCE.md, stopped below
        ])
        let session = try newSpec(app)
        await session.start()
        #expect(session.spec.name == "Yoga Studio")   // a typed name stays
        let writing = Task {
            await session.skipIntake()
            await session.writeNow()   // PRODUCT.md's questions become guesses
        }
        try await wait("the partial draft") { script.requests.count == 3 && !session.activity.isEmpty }
        await session.stop()
        await writing.value
        #expect(session.spec.halted?.file == .requirements)

        // The stored session is gone: REQUIREMENTS.md is written again from the start, then the board goes on.
        let resuming = Task {
            await session.resumeBoard()
            await session.writeNow()
        }
        try await wait("the next file") { script.requests.count == 6 }
        await session.stop()
        await resuming.value
        #expect(session.spec.halted?.file == .experience)
        #expect(script.requests[3].resumeSessionID != nil)
        #expect(script.requests[4].resumeSessionID == nil)
        // The new conversation gets what the lost one held: the idea and PRODUCT.md.
        #expect(!script.requests[2].prompt.contains("### PRODUCT.md"))
        #expect(script.requests[4].prompt.contains("### PRODUCT.md"))
        #expect(script.requests[4].prompt.contains(session.spec.idea))
        #expect(session.spec.written == [.product, .requirements])
        #expect(session.summary(.requirements).stories == 3)
        #expect(!notifications.contains { $0.contains("stopped") })   // never shown to the user
    }
}
