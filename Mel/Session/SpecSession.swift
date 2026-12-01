import Foundation
import Observation
import MelAgent
import MelSpec
import MelStorage
import MelSystem

@Observable final class SpecSession {
    /// Every change goes to the sidebar and `.mel/state.json` by itself.
    var spec: Spec { didSet { persist() } }
    var documents: [DocKind: String] { didSet { reparse(from: oldValue) } }
    /// What the views read from the files, parsed once per change of a file rather than on every view
    /// pass (a 60 KB REQUIREMENTS.md takes ~5 ms; the board read it several times a pass).
    private(set) var blocks: [DocKind: [Block]] = [:]
    /// The tasks on Build and in Build order.
    private(set) var tasks: [SpecTask] = []
    /// V2-3: the tasks in steps.
    private(set) var steps: [BuildStep] = []
    /// Tasks whose check is running now.
    var checking: Set<Int> = []
    /// Tasks whose run ended without the commit git should have since it started.
    var uncommitted: Set<Int> = []
    private(set) var stories: [Story] = []
    private var summaries: [DocKind: DocSummary] = [:]
    var liveText: String
    var activity: [ActivityLine]
    /// Where an error shows: the card or panel of the work it came from (R7).
    enum Place: Hashable { case plan, tell, ask, task(Int), push, merge, send, projectSpec }
    /// One error per place; a job starting again clears only its own place.
    var problems: [Place: String] = [:]
    var conflict: DocKind?
    /// Board: the last change's result line, until dismissed or undone.
    var lastChange: ChangeResult?
    /// What Mel is doing now; one thing at a time. An agent run or a merge starts only from `.idle`.
    enum Work: Hashable {
        case idle
        case intake
        /// V2-42: Mel answers what the user asked about the intake question.
        case askingMel
        case drafting(DocKind)
        /// Tell Mel (its request, and on Build the task it came from), or the cards' answers, Remove,
        /// Restore and Update (no request).
        case changing(request: String?, task: Int?)
        /// "Rewrite FILE" (V2-27 → working).
        case rewriting(DocKind)
        case checkingPlan
        /// V2-17: the task Mel is running with Claude Code.
        case building(task: Int)
        /// OQ #55: the agent Settings names writes the task's tests before it is built.
        case writingTests(task: Int)
        /// Claude Code is resolving the merge conflict.
        case resolving
        /// A pull request merge or Merge into main.
        case merging
    }
    var work: Work = .idle
    /// A Claude Code run is going for this spec.
    var isRunning: Bool { work != .idle && work != .merging }
    var runningTask: Int? {
        switch work {
        case .building(let task), .writingTests(let task): task
        default: nil
        }
    }
    var testingTask: Int? { if case .writingTests(let task) = work { task } else { nil } }
    /// Build: the task a running Tell Mel request came from; its check waits for the change (V2-12).
    var tellingTask: Int? { if case .changing(_, let task) = work { task } else { nil } }
    /// The request Mel is placing.
    var telling: String? {
        switch work {
        case .changing(let request, _): request
        case .rewriting: spec.unplacedChange?.request
        default: nil
        }
    }
    var rewriting: DocKind? { if case .rewriting(let kind) = work { kind } else { nil } }
    var isResolving: Bool { work == .resolving }
    var isMerging: Bool { work == .merging }
    /// The place of what Mel is doing now, for errors that belong to no card: idle is the plan.
    var place: Place {
        switch work {
        case .idle, .intake, .drafting, .checkingPlan, .changing(request: nil, _): .plan
        case .changing, .rewriting: .tell
        case .askingMel: .ask
        case .building(let task), .writingTests(let task): .task(task)
        case .resolving, .merging: .merge
        }
    }
    /// V2-20: Run refused because these files have changes that aren't committed.
    var blockedRun: BlockedRun?
    struct BlockedRun: Hashable { var task: Int; var files: [String] }
    /// What the run's permission rules refused (`permission_denials`), for its report.
    var denied: [String] = []
    /// A build run waiting on the user (OQ #40), first asked first; Claude Code waits for each answer.
    var asks: [PermissionAsk] = []
    @ObservationIgnored var replies: [PermissionAsk.ID: CheckedContinuation<Bool, Never>] = [:]
    /// "Allow for this task": rules for the task's later asks and runs, until Mel quits.
    @ObservationIgnored var taskAllowed: [Int: Set<String>] = [:]
    /// "Always in this project": read once when a build run starts, so an ask doesn't go to disk.
    @ObservationIgnored var projectAllowed: [String] = []
    /// Text of each file as Mel last wrote it (`.mel/approved/`), for the edit banner's Update and Undo.
    var snapshots: [DocKind: String] = [:]
    /// DECISIONS.md, newest first.
    var decisions: [Decision] = []
    /// GH-4: the pull request on GitHub now (checks, merged), read when Build shows it.
    var pullStatus: PullRequestStatus?
    /// Run the rest is going: the open tasks one after another (V2-17).
    var runsRest = false
    /// V2-23: merging the spec branch into its base would conflict on these files; nothing was merged.
    var mergeConflict: MergeConflict?
    struct MergeConflict: Hashable { var files: [String]; var tokens: Int }
    /// V2-23: what Claude Code did resolving the conflict; Merge into main follows.
    var resolveReport: BuildReport?
    /// The project spec files as they were before "Update the project spec", for its Undo.
    var projectSpecBefore: [String: String?]?
    /// What this spec's criteria do to `specs/current/` (V2-34), merged by id on a copy: nothing is written.
    var projectSpecChanges: [ProjectSpec.Change] = []
    /// V3-3: what a feature's Done changed in the project spec, for its result line and Undo.
    var featureDone: FeatureDone?
    struct FeatureDone: Hashable {
        var architecture: String?
        var decisions: [Decision]
        var projectDecisions: [Decision]
        var architectureChanges: Int
        var kept: Int
        /// The ARCHITECTURE patches no longer placed: V2-7 was raised on the project spec instead.
        var unplaced: Bool
    }
    /// `specs/current/` as last read, for the built showcase's areas (V2-38).
    var projectSpecNow = ProjectSpec(areas: [])
    /// Send tasks (V2-35): a send is going, and what the last one created ("Created 3 GitHub issues (#42 to #44)").
    var isSending = false
    var sendResult: String?

    @ObservationIgnored weak var app: AppState?
    @ObservationIgnored var store: SpecStore?
    @ObservationIgnored var watcher: FileWatcher?
    /// File writes and state saves, in order.
    @ObservationIgnored var io: Task<Void, Never>?
    /// The text Mel last wrote per file; tells an external edit from unsaved editor text.
    @ObservationIgnored var saved: [DocKind: String] = [:]
    @ObservationIgnored var pendingSaves: [DocKind: Task<Void, Never>] = [:]
    @ObservationIgnored var conflictText = ""

    @ObservationIgnored private var runner: (any AgentRunning)?
    @ObservationIgnored private var running: Task<RunEnd, Never>?
    @ObservationIgnored var reply = ""
    /// Tell Mel (V2-24 to V2-27): the words in the box and its attachments, kept while the panel is closed.
    var tellDraft = ""
    /// When each task's tests were written this session, for the Build card's Tests step (V2-43).
    var testSpans: [Int: ClosedRange<Date>] = [:]
    var tellFiles: [URL] = []
    /// V2-42 Ask Mel: the intake question it is open for, each question's talk, and the reply so far.
    var askQuestion: String?
    var askThreads: [String: [AskMessage]] = [:]
    var askLive = ""
    @ObservationIgnored var askReply = ""
    /// The files the reply of the request Mel is placing has named so far (V2-25's live steps).
    var tellFound: [DocKind] = []
    @ObservationIgnored var tellReply = ""
    /// A build run's text so far, for its status lines.
    @ObservationIgnored var buildText = ""
    /// The running part's last `Status:` line (V2-36's live sentence).
    var buildStatus: BuildStatus?
    @ObservationIgnored private var wroteAt = ContinuousClock.now
    @ObservationIgnored private var shownAt = ContinuousClock.now
    /// The files the prompt being built sends; the conversation has seen them once its run is done.
    @ObservationIgnored var sending: [DocKind: String] = [:]

    enum RunEnd { case done(String), stopped(StopReason), refused }

    /// A session on disk. Reads the spec's files once; they are small.
    init(spec: Spec, app: AppState) {
        let store = SpecStore(folder: spec.folder)
        var documents: [DocKind: String] = [:]
        for kind in spec.size.files {
            documents[kind] = try? String(contentsOf: store.url(kind), encoding: .utf8)
        }
        self.spec = spec
        self.documents = documents
        self.liveText = ""
        self.activity = []
        self.app = app
        self.store = store
        self.saved = documents
        reparse(from: [:])
        self.decisions = (try? String(contentsOf: spec.folder.appending(path: "DECISIONS.md"), encoding: .utf8)).map(Decision.parse) ?? []
        watch()
        let files = spec.size.files
        Task {
            var snapshots: [DocKind: String] = [:]
            for kind in files { snapshots[kind] = await store.snapshot(kind) }
            // A file written meanwhile wins.
            self.snapshots = snapshots.merging(self.snapshots) { _, new in new }
        }
    }

    private init(spec: Spec, documents: [DocKind: String], liveText: String, activity: [ActivityLine], conflict: DocKind?, snapshots: [DocKind: String], decisions: [Decision]) {
        self.snapshots = snapshots
        self.decisions = decisions
        self.spec = spec
        self.documents = documents
        self.liveText = liveText
        self.activity = activity
        self.conflict = conflict
        self.store = nil
        reparse(from: [:])
    }

    var currentQuestion: Question? { spec.questions.first { $0.round == .intake && $0.answer == nil } }
    var answeredQuestions: [Question] { spec.questions.filter { $0.round == .intake && $0.answer != nil } }

    /// The heading the draft being written has reached ("2. Buy a class pack"), for the board's working line.
    var writingSection: String? {
        guard let start = liveText.range(of: "\n#", options: .backwards)?.upperBound ?? (liveText.hasPrefix("#") ? liveText.startIndex : nil) else { return nil }
        let line = liveText[start...].prefix { !$0.isNewline }.drop { $0 == "#" || $0 == " " }
        return line.isEmpty ? nil : String(line)
    }

    func summary(_ kind: DocKind) -> DocSummary { summaries[kind] ?? DocSummary() }

    /// Parses the files that changed since `old`.
    private func reparse(from old: [DocKind: String]) {
        let changed = Set(old.keys).union(documents.keys).filter { old[$0] != documents[$0] }
        for kind in changed {
            let text = documents[kind] ?? ""
            blocks[kind] = MarkdownParser.blocks(text)
            summaries[kind] = MarkdownParser.summary(text, kind: kind)
        }
        if changed.contains(.tasks) || changed.contains(.spec) {
            // A Quick fix has no TASKS.md: its build is one task, the fix SPEC.md describes.
            let before = tasks
            tasks = documents[.spec] != nil ? [SpecTask(number: 1, title: "the fix SPEC.md describes", priority: "", covers: [], reads: "SPEC.md", verify: "")] : SpecTask.parse(documents[.tasks] ?? "")
            steps = BuildStep.steps(tasks)
            if !before.isEmpty { spec.retested(from: before, to: tasks) }
        }
        if changed.contains(.requirements) { stories = Story.parse(documents[.requirements] ?? "") }
        if changed.contains(.tasks) || changed.contains(.requirements) {
            var summary = summaries[.tasks] ?? MarkdownParser.summary("", kind: .tasks)
            summary.uncoveredCriteria = MarkdownParser.uncoveredCriteria(requirements: documents[.requirements] ?? "", tasks: documents[.tasks] ?? "")
            summaries[.tasks] = summary
        }
    }

    // MARK: - Agent runs

    func stop() async {
        guard let runner else { return }
        await runner.stop()
        _ = await running?.value
    }

    /// A text delta while drafting: the preview updates at most 5 times a second (each update parses and
    /// lays out the open file again), the file every 500 ms.
    private func received(_ text: String) {
        let kind: DocKind
        switch work {
        case .drafting(let drafting), .rewriting(let drafting):
            kind = drafting
        case .changing(.some, _):
            // A Tell Mel reply is JSON edits: the files it names, as it names them.
            tellReply += text
            let named = DocKind.allCases.filter { tellReply.contains("\"\($0.rawValue)\"") || tellReply.contains($0.fileName) }
            if named != tellFound { tellFound = named }
            return
        case .askingMel:
            askReply += text
            let now = ContinuousClock.now
            guard now - shownAt >= .milliseconds(200) else { return }
            shownAt = now
            askLive = AskReply.parse(askReply, options: 0).text
            return
        case .building:
            buildText += text
            let now = ContinuousClock.now
            guard now - shownAt >= .milliseconds(200) || text.contains("\n") else { return }
            shownAt = now
            let status = BuildStatus.last(in: buildText)
            if status != buildStatus { buildStatus = status }
            // Only the tail holds the last line.
            if buildText.count > 4_000 { buildText = String(buildText.suffix(1_000)) }
            return
        default:
            return
        }
        reply += text
        let now = ContinuousClock.now
        if now - shownAt >= .milliseconds(200) {
            shownAt = now
            liveText = DraftText.file(fromReply: reply, kind: kind)
        }
        if now - wroteAt >= .milliseconds(500) {
            wroteAt = now
            write(DraftText.file(fromReply: reply, kind: kind), for: kind)
        }
    }

    /// A short run outside the spec's conversation (intake, the plan's check), at its own effort.
    func quickRun(_ prompt: String, step: TokenStep, effort: AgentEffort, tools: Bool) async -> RunEnd {
        await agentRun(step: step) { app in
            AgentRequest(prompt: prompt, workingDirectory: projectFolder, persistSession: false, allowsTools: tools,
                         model: app.model(for: ModelStep(step)), effort: effort)
        }
    }

    /// A run in the spec's conversation (drafts, changes, rewrites): resumed, so what it already
    /// holds comes from the prompt cache. Model and tools stay the same on every turn, since either
    /// change invalidates the cache (OQ #36). A lost conversation is dropped; the caller runs again without it.
    func converse(_ prompt: String, step: TokenStep) async -> RunEnd {
        let sent = sending
        sending = [:]
        let prompt = spec.conversation?.pendingNote.map { $0 + "\n\n" + prompt } ?? prompt
        let end = await agentRun(step: step, session: { [weak self] id in
            guard let self else { return }
            if spec.conversation == nil { spec.conversation = Conversation(id: id) } else { spec.conversation?.id = id }
        }, turn: true) { app in
            AgentRequest(prompt: prompt, workingDirectory: projectFolder, resumeSessionID: spec.conversation?.id, persistSession: true,
                         model: app.model(for: ModelStep(step)), effort: .medium)
        }
        switch end {
        case .done(let reply):
            spec.conversation?.saw(sent)
            spec.conversation?.pending = nil
            spec.conversation?.size += prompt.count + reply.count
        case .stopped(.sessionNotFound):
            spec.conversation = nil
        case .stopped, .refused:
            break
        }
        return end
    }

    /// A build run for `task` (0: the merge conflict, which belongs to no task): only `access` and what
    /// the user allows (`ask`), at most `buildStepLimit` steps. Its session and tokens go on the task's run.
    func buildRun(_ prompt: String, task: Int, access: BuildAccess, resume: String?) async -> RunEnd {
        await agentRun(step: .build, stepLimit: Self.buildStepLimit,
                       session: { [weak self] id in self?.spec.opened(task, session: id) },
                       spent: { [weak self] tokens in self?.spec.spent(tokens, on: task) }) { app in
            AgentRequest(prompt: prompt, workingDirectory: projectFolder, resumeSessionID: resume, persistSession: true, build: access,
                         model: app.model(for: .building), effort: .medium,
                         ask: { [weak self] ask in await self?.ask(ask, task: task) ?? false })
        }
    }

    /// A task's tests (OQ #55), by the agent and model Settings names; nothing is resumed.
    func testRun(_ prompt: String, task: Int, commands: [String]) async -> RunEnd {
        await agentRun(step: .tests, stepLimit: Self.buildStepLimit, runner: { $0.testRunner() }) { app in
            var request = AgentRequest(prompt: prompt, workingDirectory: projectFolder, persistSession: false, build: BuildAccess(folders: [], commands: commands, locked: spec.lockedTests),
                                       model: app.model(for: .tests), effort: .medium)
            request.codexModel = app.codexModel
            return request
        }
    }

    /// One agent run; only one runs at a time across the app (`AppState.isAgentBusy`). Reads its events
    /// into the live text, steps and tokens; `session` and `spent` take what belongs to the run's kind.
    private func agentRun(step: TokenStep, stepLimit: Int? = nil, runner: (AppState) -> (any AgentRunning)? = { $0.agentRunner() },
                          session: @escaping (String) -> Void = { _ in },
                          spent: @escaping (Int) -> Void = { _ in }, turn: Bool = false, request: (AppState) -> AgentRequest) async -> RunEnd {
        guard let app else { return .refused }
        guard !app.isAgentBusy else {
            problems[place] = "Another spec is running. Wait for it to finish or stop it."
            return .refused
        }
        guard let runner = runner(app) else {
            problems[place] = step == .tests && app.testAgent == .codex ? "Codex isn't ready. Check Settings › Agents." : "Claude Code isn't ready. Check Settings."
            return .refused
        }
        problems[place] = nil
        app.requestNotificationsOnce()
        let request = request(app)
        app.runningSpecID = spec.id
        self.runner = runner
        let task = Task { () -> RunEnd in
            var end = RunEnd.stopped(.crashed("Claude Code ended without a result."))
            do {
                loop: for try await event in runner.run(request) {
                    switch event {
                    case .session(let id):
                        session(id)
                    case .rateLimit:
                        break
                    case .text(let text):
                        received(text)
                    case .step(let step):
                        activity.append(ActivityLine(at: .now, text: step))
                        // No --max-turns in Claude Code: a build run that loops is stopped here (OQ #42).
                        if let stepLimit, activity.count > stepLimit {
                            await runner.stop()
                            end = .stopped(.crashed("Stopped after \(stepLimit) steps without finishing."))
                            break loop
                        }
                    case .denied(let list):
                        denied += list
                    case .usage(let tokens, let output, let cacheWrite):
                        if turn { spec.addTurn(tokens, output: output, cacheWrite: cacheWrite, to: step) } else { spec.addTokens(tokens, to: step) }
                        spent(tokens)
                    case .done(let result):
                        end = .done(result)
                        break loop
                    case .failed(let reason):
                        end = .stopped(reason)
                        break loop
                    }
                }
            } catch {
                end = .stopped(.crashed(error.localizedDescription))
            }
            // An ask still open has nobody waiting for it any more.
            for ask in asks { answer(ask: ask.id, allow: nil) }
            // Cleared here, before any waiter resumes, so a run started next isn't undone.
            self.runner = nil
            if app.runningSpecID == spec.id { app.runningSpecID = nil }
            return end
        }
        running = task
        return await task.value
    }

    /// A new conversation starts before one grows past `Conversation.limit`.
    func trimConversation() {
        if let size = spec.conversation?.size, size > Conversation.limit { spec.conversation = nil }
    }

    static func message(_ reason: StopReason) -> String {
        switch reason {
        case .usageLimit: "Your plan's usage limit was reached. Try again when it resets."
        case .signedOut: "Claude Code is signed out. Sign in, then try again."
        case .timeout: "Claude Code stopped responding."
        case .crashed, .sessionNotFound, .user: "Claude Code stopped unexpectedly."
        }
    }

    static func preview(_ spec: Spec, documents: [DocKind: String] = [:], liveText: String = "", activity: [ActivityLine] = [], work: Work = .idle, conflict: DocKind? = nil, snapshots: [DocKind: String] = [:], decisions: [Decision] = [], lastChange: ChangeResult? = nil, blockedRun: BlockedRun? = nil, pullStatus: PullRequestStatus? = nil, mergeConflict: MergeConflict? = nil, resolveReport: BuildReport? = nil, tellFound: [DocKind] = [], tellDraft: String = "", asks: [PermissionAsk] = [], problems: [Place: String] = [:], buildStatus: BuildStatus? = nil) -> SpecSession {
        let session = SpecSession(spec: spec, documents: documents, liveText: liveText, activity: activity, conflict: conflict, snapshots: snapshots, decisions: decisions)
        session.work = work
        session.lastChange = lastChange
        session.blockedRun = blockedRun
        session.pullStatus = pullStatus
        session.problems = problems
        session.mergeConflict = mergeConflict
        session.resolveReport = resolveReport
        session.tellFound = tellFound
        session.tellDraft = tellDraft
        session.asks = asks
        session.buildStatus = buildStatus
        return session
    }
}

extension Question {
    /// The same question under another id.
    func with(id: String) -> Question {
        Question(id: id, title: title, why: why, shapes: shapes, round: round, options: options, answer: answer, about: about)
    }
}
