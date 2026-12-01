import Foundation
import Synchronization
import Testing
import MelAgent
import MelSpec
import MelStorage
import MelSystem
@testable import Mel

/// Plays scripted replies, one per run. A reply without `done`/`failed` stays open until `stop()`.
private final class ScriptedRunner: AgentRunning {
    private struct State {
        var replies: [[AgentEvent]]
        var requests: [AgentRequest] = []
        var open: AsyncThrowingStream<AgentEvent, Error>.Continuation?
        /// What the agent does on disk before it replies (a build run's commit).
        var onRun: (@Sendable (AgentRequest) -> Void)?
    }
    private let state: Mutex<State>

    init(_ replies: [[AgentEvent]]) { state = Mutex(State(replies: replies)) }

    var requests: [AgentRequest] { state.withLock { $0.requests } }
    var hasOpenRun: Bool { state.withLock { $0.open != nil } }

    func add(_ replies: [[AgentEvent]]) { state.withLock { $0.replies += replies } }
    func onRun(_ action: (@Sendable (AgentRequest) -> Void)?) { state.withLock { $0.onRun = action } }

    func run(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, Error> {
        AsyncThrowingStream { continuation in
            let (events, onRun) = state.withLock { s in
                s.requests.append(request)
                return (s.replies.isEmpty ? [] : s.replies.removeFirst(), s.onRun)
            }
            onRun?(request)
            for event in events { continuation.yield(event) }
            switch events.last {
            case .done, .failed: continuation.finish()
            default: state.withLock { $0.open = continuation }
            }
        }
    }

    func stop() async {
        let open = state.withLock { s in defer { s.open = nil }; return s.open }
        open?.yield(.failed(.user))
        open?.finish()
    }
}

private struct NoAdapter: AgentAdapter {
    func detect(extraPaths: [String]) async -> AgentStatus { .missing }
    func loginCommand(executable: URL) -> String { "" }
    func arguments(for request: AgentRequest) -> [String] { [] }
    func environment(path: String) -> [String: String] { [:] }
    func parse(line: Substring) -> [AgentEvent] { [] }
}

/// The V2 board, driven through SpecSession with scripted agent replies.
@MainActor
final class BoardSessionTests {
    let parent = FileManager.default.temporaryDirectory.appending(path: "mel-board-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var app: AppState?
    private var notifications: [String] = []

    init() throws { try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true) }

    private func makeSession(_ replies: [[AgentEvent]], size: SpecSize = .feature) throws -> (SpecSession, ScriptedRunner) {
        let runner = ScriptedRunner(replies)
        let app = AppState(adapter: NoAdapter(), makeRunner: { _ in runner }, defaults: UserDefaults(suiteName: "mel-tests-\(UUID().uuidString)")!)
        app.agent = .ready(executable: URL(filePath: "/usr/bin/true"), version: "test")
        app.notify = { [unowned self] title, _, _ in notifications.append(title) }
        app.authorizeNotifications = {}
        app.notifyAsk = { [unowned self] title, _, _, _ in notifications.append(title) }
        app.withdrawAsk = { _ in }
        app.hasTool = { _, _ in true }
        let session = try app.createSpec(name: "Yoga Studio", idea: "Members book yoga classes.", size: size, project: nil, parent: parent)
        self.app = app
        return (session, runner)
    }

    // Replies
    private let intake = #"{"coverage":[],"questions":[{"id":"pay","title":"How do members pay?","why":"Shapes checkout.","shapes":"requirements","options":[{"label":"Class packs","suggested":true},{"label":"At the desk"}]},{"id":"phones","title":"Which phones first?","shapes":"architecture","options":[{"label":"iOS"},{"label":"Both"}]}]}"#
    private let noQuestions = #"{"coverage":[],"questions":[]}"#
    private let requirements = """
    # Requirements

    ## 1. Book a class

    P1 · MVP

    As a member, I want to book a class.

    - 1.1 WHEN a member taps Book, THE APP SHALL reserve a spot.

    <!-- MVP line -->

    ## 2. Gift cards

    P2

    As a member, I want to buy a gift card.

    - 2.1 WHEN a member pays, THE APP SHALL email the gift card.

    """
    private let trailer = #"<!-- mel:questions [{"id":"waitlist","title":"Is there a waitlist?","about":"full classes","options":[{"label":"Yes","suggested":true},{"label":"No"}]}] -->"#
    private let openQuestion = "\n> [!OPEN QUESTION]\n> How long is a spot held?\n"
    private let architecture = "# Architecture\n\n## Modules\n\n- Booking: reserves spots.\n- Gifts: sends gift cards.\n"
    private let tasks = "# Tasks\n\n- [ ] 1. Booking store\n  - Priority: P1\n  - Covers: 1.1\n  - Verify: `swift test`\n- [ ] 2. Gift mail\n  - Priority: P2\n  - Covers: 2.1\n"
    private let agree = #"{"issues":[]}"#
    private let disagree = #"{"issues":[{"id":"c1","location":"REQUIREMENTS 1.1 · ARCHITECTURE › Modules","text":"One spot against two.","ids":["1.1"],"actions":[{"label":"One Spot","fix":"Say one spot in ARCHITECTURE.md.","files":["architecture"]},{"label":"Two Spots","fix":"Say two spots in criterion 1.1.","files":["requirements"]}]}]}"#

    private func file(_ text: String, session id: String? = nil) -> [AgentEvent] {
        (id.map { [.session($0)] } ?? []) + [.text(text), .done(result: "")]
    }

    private func change(_ edits: (DocKind, String, String)..., tokens: Int? = nil) -> [AgentEvent] {
        let change = Change(edits: edits.map { Change.Edit(file: $0.0, old: $0.1, new: $0.2) })
        return (tokens.map { [.usage(tokens: $0)] } ?? []) + [.done(result: String(decoding: try! JSONEncoder().encode(change), as: UTF8.self))]
    }

    /// No intake questions → three files → check with no contradictions → ready.
    private func readyFeature(check: String? = nil) async throws -> (SpecSession, ScriptedRunner) {
        let (session, runner) = try makeSession([[.done(result: noQuestions)], file(requirements, session: "s1"), file(architecture), file(tasks), [.done(result: check ?? agree)]])
        await session.start()
        return (session, runner)
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    private func onDisk(_ session: SpecSession, _ name: String) async throws -> String {
        await session.flush()
        return try String(contentsOf: session.spec.folder.appending(path: name), encoding: .utf8)
    }

    // MARK: - Intake, gating, check

    /// V2-42: each question to Ask Mel is one run without tools outside the conversation; nothing is answered or written.
    @Test func askMelTalksAboutTheQuestionWithoutAnsweringIt() async throws {
        let (session, runner) = try makeSession([
            [.done(result: intake)],
            [.text("Packs suit a small studio."), .done(result: "Packs suit a small studio.\nGood: one checkout.\nUse: 1")],
            [.done(result: "Desk payments need no provider.")],
        ])
        await session.start()
        session.openAsk()
        #expect(session.askQuestion == "pay")
        await session.ask("Which is cheaper to build?")
        #expect(runner.requests.count == 2)
        #expect(runner.requests[1].allowsTools == false)
        #expect(runner.requests[1].resumeSessionID == nil)
        #expect(runner.requests[1].prompt.contains("How do members pay?\n\n1. Class packs\n2. At the desk"))
        #expect(runner.requests[1].prompt.contains("## The user asks\n\nWhich is cheaper to build?"))
        #expect(session.askThread.last?.reply == AskReply(text: "Packs suit a small studio.", good: "one checkout.", use: [0]))

        await session.ask("And at the desk?")
        #expect(runner.requests[2].prompt.contains("User: Which is cheaper to build?\nMel: Packs suit a small studio."))
        #expect(session.askThread.count == 4)
        #expect(session.spec.questions.allSatisfy { $0.answer == nil })
        #expect(session.spec.written.isEmpty)

        await session.answerIntake(.option(0, note: nil))
        #expect(session.askQuestion == nil)
        #expect(session.spec.intakeCard?.id == "phones")
    }

    @Test func intakeThenFilesOneAtATimeBetweenAnswers() async throws {
        let (session, runner) = try makeSession([
            [.done(result: intake)],
            [.session("s1"), .text("<!-- mel:step 1 -->\n" + requirements + openQuestion), .text("\n" + trailer), .done(result: "")],
            change((.requirements, "> [!OPEN QUESTION]\n> How long is a spot held?\n", "- 1.2 THE APP SHALL hold a spot for 10 minutes.\n"), (.requirements, "reserve a spot.", "reserve a spot or offer the waitlist.")),
            file(architecture), file(tasks), [.done(result: agree)],
        ])
        await session.start()
        #expect(session.spec.intakeCard?.text == "How do members pay?")
        #expect(runner.requests.count == 1)
        await session.answerIntake(.option(0, note: nil))
        #expect(session.spec.intakeCard?.id == "phones")
        await session.answerIntake(.text("Android only"))

        // REQUIREMENTS.md is written; ARCHITECTURE.md waits for its two cards.
        #expect(session.spec.stage == .board)
        #expect(runner.requests.count == 2)
        #expect(runner.requests[1].prompt.contains("- Which phones first? Android only"))
        #expect(session.spec.written == [.requirements])
        #expect(session.documents[.requirements] == requirements + openQuestion)
        #expect(session.spec.cards.map(\.text) == ["Is there a waitlist?", "How long is a spot held?"])
        #expect(session.spec.cards[0].location == "REQUIREMENTS.md · about full classes")
        #expect(session.spec.gate?.answers == 2)
        #expect(notifications == ["Mel needs you"])
        #expect(session.decisions.map(\.title) == ["Which phones first?", "How do members pay?"])

        await session.answerCard("requirements-waitlist", .option(0, note: nil))
        #expect(runner.requests.count == 2)   // one card still open
        await session.answerCard("requirements-open-0", .text("10 minutes"))

        // One change run for both answers, then the other files and the check without stopping.
        #expect(runner.requests[2].prompt.contains("- REQUIREMENTS.md asked “Is there a waitlist?”. The answer: Yes\n- REQUIREMENTS.md has the open question “How long is a spot held?”. The answer: 10 minutes Remove its callout."))
        #expect(runner.requests[2].prompt.contains(#"{"edits": [{"file": "requirements", "old": "…", "new": "…"}]}"#))
        #expect(runner.requests[2].resumeSessionID == "s1")   // in the spec's conversation, which already holds the draft
        #expect(!runner.requests[2].prompt.contains("## 1. Book a class"))
        #expect(runner.requests[2].allowsTools)   // same tools on every turn, or the cache is lost
        #expect(session.documents[.requirements]?.contains("- 1.2 THE APP SHALL hold a spot for 10 minutes.") == true)
        #expect(session.documents[.requirements]?.contains("OPEN QUESTION") == false)
        // ARCHITECTURE.md: the conversation holds the changed file, so it isn't sent again, nor are the idea and the context.
        #expect(runner.requests[3].resumeSessionID == "s1")
        #expect(!runner.requests[3].prompt.contains("offer the waitlist"))
        #expect(runner.requests[3].prompt.contains("Unchanged since you last saw them in this conversation, with the edits since applied: REQUIREMENTS.md."))
        #expect(!runner.requests[3].prompt.contains("Members book yoga classes."))
        #expect(runner.requests.count == 6)
        #expect(runner.requests[5].prompt.contains("Find only contradictions"))
        #expect(session.spec.isReady)
        #expect(session.spec.analysis?.issues.map(\.id) == ["task-1.2"] || session.spec.analysis?.issues.isEmpty == true)
        #expect(session.decisions.first?.title == "How long is a spot held?")
        #expect(try await onDisk(session, "REQUIREMENTS.md") == session.documents[.requirements])
        #expect(try await onDisk(session, ".mel/approved/REQUIREMENTS.md") == session.documents[.requirements])
    }

    /// V3: New project writes `specs/project/` one file at a time; no check run; every write reaches the
    /// project spec the other specs read; the list is edited in Swift; the scan doesn't replace it.
    @Test func newProjectWritesTheProjectSpec() async throws {
        let features = "# Features\n\n## 1. Book a class · Planned\nMembers book.\n\n## 2. Waitlist · Planned\nMembers wait.\nNeeds: 1\n\n<!-- MVP line -->\n\n## 3. Gift cards · Planned\nMembers give.\n"
        let (session, runner) = try makeSession([
            [.done(result: noQuestions)],
            file("# Product\n\n## Problem\n\nBooking.\n", session: "s1"),
            file("# Architecture\n\n## Modules\n\n- Booking — Sources/Booking\n\n## Rules\n\n- Small PRs\n"),
            file("# Experience\n\n## Navigation\n\nTabs.\n"),
            file(features),
        ], size: .project)
        #expect(session.spec.folder.path().hasSuffix("/specs/project/"))
        await session.start()
        try await wait { session.spec.isReady }
        #expect(runner.requests.count == 5)   // intake and four files, no check
        #expect(runner.requests[1].prompt.contains("(none: these files are the project spec)"))
        #expect(runner.requests[2].prompt.contains("You are writing ARCHITECTURE.md for the project spec"))
        #expect(runner.requests[4].prompt.contains("You are writing FEATURES.md"))
        await session.flush()
        let project = try #require(app?.projects.first)
        try await wait { self.app?.contexts[project.id]?.features == features }
        #expect(app?.contexts[project.id]?.rules == ["Small PRs"])
        #expect(app?.projects.first?.hasContext == true)

        session.editFeatures { $0.move(1, by: 1) }
        #expect(FeatureList.parse(session.documents[.features] ?? "").features.map(\.title) == ["Book a class", "Gift cards", "Waitlist"])
        #expect(try await onDisk(session, "FEATURES.md") == session.documents[.features])
        #expect(try await onDisk(session, ".mel/approved/FEATURES.md") == session.documents[.features])
        #expect(session.spec.docs[.features] == .approved)

        // An idea's folder has no code to scan; once it has, the scan still leaves Mel's project spec alone.
        try "x".write(to: project.folder.appending(path: "main.swift"), atomically: true, encoding: .utf8)
        await app?.readContext(of: project)
        #expect(app?.contextErrors[project.id] == "Mel wrote this project spec from your idea. Change it on its board.")
        #expect(runner.requests.count == 5)
    }

    /// V3-1 Plan → V3-2: the next feature gets its own spec, reads only its entry, writes its ARCHITECTURE as
    /// patches, and FEATURES.md follows it: Writing, then Building.
    @Test func plannedFeatureGetsItsOwnSpec() async throws {
        let features = "# Features\n\n## 1. Book a class · Planned\nMembers book.\n\n## 2. Waitlist · Planned\nMembers wait.\nNeeds: 1\n"
        let featureArchitecture = "# Architecture\n\n## Changes to ARCHITECTURE\n\n```old\n- Booking — Sources/Booking\n```\n\n```new\n- Booking — Sources/Booking\n- Waitlist — Sources/Waitlist\n```\n"
        let (projectSession, runner) = try makeSession([
            [.done(result: noQuestions)], file("# Product\n", session: "s1"), file("# Architecture\n\n## Modules\n\n- Booking — Sources/Booking\n"),
            file("# Experience\n"), file(features),
        ], size: .project)
        await projectSession.start()
        try await wait { projectSession.spec.isReady }
        let app = try #require(self.app)

        runner.add([[.done(result: noQuestions)], file(requirements, session: "s2"), file(featureArchitecture), file(tasks), [.done(result: agree)]])
        let session = try #require(try app.planFeature(0, from: projectSession))
        #expect(session.spec.folder.lastPathComponent == "book-a-class")
        #expect(app.selection == session.spec.id)
        let entry = FeatureList.parse(projectSession.documents[.features] ?? "").features[0]
        #expect(entry.state == .writing && entry.spec == "specs/book-a-class/")
        #expect(session.projectFeature == 0)
        #expect(try app.planFeature(0, from: projectSession) == nil)   // already started

        await session.start()
        try await wait { session.spec.isReady }
        #expect(runner.requests[5].prompt.contains("### This feature (from specs/project/FEATURES.md, feature 1 of 2)"))
        #expect(!runner.requests[5].prompt.contains("Members wait."))
        #expect(runner.requests[7].prompt.contains("You are writing ARCHITECTURE.md for one feature of a project"))

        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        #expect(FeatureList.parse(projectSession.documents[.features] ?? "").features[0].state == .building)

        // V3-3: merged, Done folds the feature into the project spec in Swift; Undo takes it back.
        session.spec.mergedInto = "main"
        let lasting = session.addDecision(title: "Bookings are per class", reason: "Members book one class.", source: "You")
        session.addDecision(title: "The button reads Book", reason: "Short.", source: "You")
        let runs = runner.requests.count
        #expect(await session.updateProjectSpec(keeping: [lasting]))
        #expect(runner.requests.count == runs)
        #expect(projectSession.documents[.architecture]?.contains("- Booking — Sources/Booking\n- Waitlist — Sources/Waitlist") == true)
        #expect(projectSession.decisions.first?.title == "Bookings are per class")
        #expect(!session.decisions.contains { $0.title == "Bookings are per class" })
        #expect(session.decisions.contains { $0.title == "The button reads Book" })
        #expect(FeatureList.parse(projectSession.documents[.features] ?? "").features[0].state == .done)
        #expect(session.spec.projectSpec == .updated && session.featureDone?.kept == 1)
        let written = try String(contentsOf: projectSession.spec.folder.appending(path: "DECISIONS.md"), encoding: .utf8)
        #expect(written.contains("Bookings are per class"))

        await session.undoFeatureDone()
        #expect(projectSession.documents[.architecture]?.contains("Waitlist") == false)
        #expect(!projectSession.decisions.contains { $0.title == "Bookings are per class" })
        #expect(session.decisions.contains { $0.title == "Bookings are per class" })
        #expect(FeatureList.parse(projectSession.documents[.features] ?? "").features[0].state == .building)
        #expect(session.spec.projectSpec == nil)
    }

    @Test func skipAndWriteItNowCostNoExtraRun() async throws {
        let (session, runner) = try makeSession([
            [.done(result: intake)],
            [.text(requirements + openQuestion), .text("\n" + trailer), .done(result: "")],
            file(architecture), file(tasks), [.done(result: agree)],
        ])
        await session.start()
        await session.skipIntake()
        #expect(runner.requests[1].prompt.contains("- How do members pay? You decide"))
        #expect(session.spec.openCards.count == 2)
        await session.writeNow()
        #expect(runner.requests.count == 5)   // no change run: the guesses stand
        #expect(session.spec.cards.map(\.answerText) == ["Mel guessed: Yes", "Mel decided"])
        #expect(session.documents[.requirements]?.contains("OPEN QUESTION") == true)
        #expect(session.spec.isReady)
        #expect(notifications.last == "Yoga Studio is ready")
    }

    @Test func checkIssuesAreCardsAndAnswersFixThem() async throws {
        let (session, runner) = try await readyFeature(check: disagree)
        #expect(session.spec.cards.map(\.id) == ["issue-c1"])
        #expect(session.spec.cards[0].disagrees)
        #expect(!session.spec.isReady)
        #expect(session.spec.analysis?.coverage.first?.architecture == .conflict)

        runner.add([change((.architecture, "reserves spots", "reserves one spot per booking"))])
        await session.answerCard("issue-c1", .option(0, note: nil))
        #expect(runner.requests[5].prompt.contains("- Say one spot in ARCHITECTURE.md."))
        #expect(session.documents[.architecture]?.contains("one spot per booking") == true)
        #expect(runner.requests.count == 6)   // no second check on its own
        #expect(session.spec.isReady)
        #expect(session.decisions.first?.source == "You settled a conflict")

        runner.add([[.done(result: agree)]])
        await session.checkAgain()
        #expect(runner.requests.count == 7)
        #expect(session.spec.cards.isEmpty)

        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        #expect(session.spec.stage == .done)
        #expect(try await onDisk(session, "prompts/task-01.md").contains("Booking store"))
    }

    // MARK: - Tell Mel

    /// V2-24 Where: one file sends only that file. V2-26: Undo this takes one edit out and Redo puts it
    /// back; the rest stays; the result line counts what is still in.
    @Test func tellMelInOneFileAndUndoThis() async throws {
        let (session, runner) = try await readyFeature()
        runner.add([change((.requirements, "reserve a spot.", "reserve a spot and send a push."), (.requirements, "# Requirements", "# Requirements\n\nPush is on."))])
        #expect(await session.tell("Send a push.", only: .requirements))
        let prompt = try #require(runner.requests.last?.prompt)
        #expect(prompt.contains("`requirements`") && !prompt.contains("`tasks`"))
        #expect(session.lastChange?.request == "Send a push.")
        #expect(session.lastChange?.edits.count == 2)

        session.toggleEdit(0)
        #expect(session.documents[.requirements]?.contains("reserve a spot.") == true)
        #expect(session.documents[.requirements]?.contains("Push is on.") == true)
        #expect(session.lastChange?.reverted == [0])
        session.toggleEdit(0)
        #expect(session.documents[.requirements]?.contains("reserve a spot and send a push.") == true)
        #expect(session.lastChange?.reverted == [])
    }

    /// V2-34: the spec's tagged criteria go into specs/current/ by id, committed, with no run; Undo puts it back.
    @Test func theProjectSpecTakesTheChangesAndUndoes() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet", "-b", "main")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        runner.add([change((.requirements, "THE APP SHALL reserve a spot.", "THE APP SHALL reserve a spot. `Adds booking.md`"))])
        #expect(await session.tell("Tag it."))
        let runs = runner.requests.count
        await session.refreshProjectSpecChanges()
        #expect(session.projectSpecChanges.map(\.id) == ["B-1.1"])
        #expect(session.projectSpecChanges.first?.newFile == true)

        await session.updateProjectSpec()
        let file = repo.appending(path: "specs/current/booking.md")
        #expect(try String(contentsOf: file, encoding: .utf8).contains("- B-1.1 WHEN a member taps Book, THE APP SHALL reserve a spot."))
        #expect(session.spec.projectSpec == .updated)
        #expect(await Git.uncommitted(in: repo, excluding: [".mel", "specs/" + session.spec.folder.lastPathComponent])?.isEmpty == true)
        #expect(runner.requests.count == runs)

        await session.undoProjectSpecUpdate()
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        #expect(session.spec.projectSpec == nil)
    }

    @Test func tellMelPatchesFilesLogsTheWordsAndUndoes() async throws {
        let (session, runner) = try await readyFeature()
        runner.add([change((.requirements, "reserve a spot.", "reserve a spot and send a push."), (.tasks, "1. Booking store", "1. Booking store and push"), tokens: 1_800)])
        let sent = await session.tell("  Send a push when a spot is reserved. ")
        #expect(sent)
        #expect(runner.requests[5].prompt.contains("## Requests\n\n- Send a push when a spot is reserved.\n"))
        #expect(runner.requests[5].resumeSessionID == "s1")
        #expect(runner.requests[5].prompt.contains("in this conversation, with the edits since applied: REQUIREMENTS.md, ARCHITECTURE.md, TASKS.md."))
        #expect(!runner.requests[5].prompt.contains("### TASKS.md"))
        #expect(session.lastChange?.line == "Changed 1 place in REQUIREMENTS.md, 1 in TASKS.md")
        #expect(session.lastChange?.tokens == 1_800)
        #expect(session.lastChange?.passages[.tasks] == ["1. Booking store and push"])
        #expect(session.decisions.first?.source == "Tell Mel")
        #expect(session.decisions.first?.reason == "Send a push when a spot is reserved.")
        #expect(session.spec.tokens?[.changes] == 1_800)
        #expect(try await onDisk(session, "TASKS.md").contains("Booking store and push"))

        session.undoChange()
        #expect(session.documents[.requirements] == requirements)
        #expect(session.documents[.tasks] == tasks)
        #expect(session.lastChange == nil)
        #expect(session.decisions.first?.source != "Tell Mel")
        #expect(try await onDisk(session, "TASKS.md") == tasks)
        #expect(try await onDisk(session, "DECISIONS.md").contains("Send a push") == false)

        // The conversation is told the Undo as edits; no file goes whole.
        runner.add([change()])
        await session.tell("Nothing.")
        #expect(runner.requests[6].prompt.hasPrefix("Since your last turn Mel edited these files itself."))
        #expect(runner.requests[6].prompt.contains(#""file":"tasks","new":"- [ ] 1. Booking store","old":"- [ ] 1. Booking store and push""#))
        #expect(!runner.requests[6].prompt.contains("### REQUIREMENTS.md"))
        #expect(!runner.requests[6].prompt.contains("### TASKS.md"))
        // Told once.
        runner.add([change()])
        await session.tell("Nothing.")
        #expect(!runner.requests[7].prompt.contains("Since your last turn"))
    }

    @Test func unplacedChangeChangesNothingUntilRewriteOrCancel() async throws {
        let (session, runner) = try await readyFeature()
        runner.add([
            change((.requirements, "reserve a spot.", "reserve a spot, also offline."), (.architecture, "- Sync: no such line\n", "- Sync: queues bookings.\n")),
            file(architecture + "- Sync: queues bookings.\n"),
        ])
        let sent = await session.tell("Members can book offline.")
        #expect(sent)
        #expect(session.spec.unplacedChange?.files == [.architecture])
        #expect(session.documents[.requirements] == requirements)   // nothing changed, not even the edit that fit
        #expect(session.lastChange == nil)
        #expect(!session.spec.isReady)

        await session.rewriteUnplaced()
        #expect(runner.requests[6].prompt.contains("your reply is the whole new file"))
        #expect(runner.requests[6].prompt.contains("Members can book offline."))
        #expect(session.spec.unplacedChange == nil)
        #expect(session.documents[.architecture]?.hasSuffix("- Sync: queues bookings.\n") == true)
        #expect(session.documents[.requirements]?.contains("also offline") == true)
        #expect(session.lastChange?.line == "Rewrote ARCHITECTURE.md")
        #expect(session.decisions.first?.source == "You chose a full rewrite")
        #expect(session.spec.isReady)

        runner.add([change((.tasks, "no such text", "x"))])
        _ = await session.tell("Add a sync task.")
        let back = await session.cancelUnplaced()
        #expect(back == "Add a sync task.")
        #expect(session.spec.unplacedChange == nil)
        #expect(session.documents[.tasks] == tasks)
    }

    @Test func stoppedOrUnreadableTellKeepsTheRequest() async throws {
        let (session, runner) = try await readyFeature()
        runner.add([[.done(result: "I changed it.")], [.failed(.timeout)]])
        let unreadable = await session.tell("Add reminders.")
        #expect(!unreadable)
        #expect(session.problems[.tell] != nil)
        #expect(session.spec.halted == nil)
        let stopped = await session.tell("Add reminders.")
        #expect(!stopped)
        #expect(session.documents[.requirements] == requirements)
        #expect(session.spec.isReady)
    }

    // MARK: - Plan: scope and removal

    @Test func scopeMovesAreFreeAndRecheckCoverage() async throws {
        let (session, runner) = try await readyFeature()
        #expect(session.stories.map(\.isFirst) == [true, false])
        session.moveStory("2", toLater: false)
        #expect(runner.requests.count == 5)   // no run
        #expect(session.stories.map(\.isFirst) == [true, true])
        #expect(session.documents[.requirements]?.contains("## 2. Gift cards\n\nP1 · MVP") == true)
        #expect(session.spec.analysis?.stats.first?.value == "2 of 2")
        #expect(try await onDisk(session, "REQUIREMENTS.md") == session.documents[.requirements])
        session.moveStory("2", toLater: true)
        #expect(session.documents[.requirements] == requirements)
    }

    @Test func removeCutsTheStoryAndRestorePutsItBack() async throws {
        let (session, runner) = try await readyFeature()
        #expect(session.removal(ofStory: "2")?.summary == "Also removes requirement 2.1 and task 2.")
        runner.add([change((.architecture, "- Gifts: sends gift cards.\n", ""), (.tasks, "- [ ] 2. Gift mail\n  - Priority: P2\n  - Covers: 2.1\n", ""))])
        await session.removeStory("2")
        #expect(runner.requests[5].prompt.contains("Story 2 “Gift cards” was removed from REQUIREMENTS.md, with criterion 2.1. Remove task 2."))
        #expect(runner.requests[5].prompt.hasPrefix("Since your last turn Mel edited these files itself."))   // already cut by Mel
        #expect(!runner.requests[5].prompt.contains("### REQUIREMENTS.md"))
        #expect(session.stories.map(\.id) == ["1"])
        #expect(session.documents[.tasks]?.contains("Gift") == false)
        #expect(session.documents[.architecture]?.contains("Gifts") == false)
        #expect(session.lastChange?.line == "Removed “Gift cards”")
        #expect(session.decisions.first?.title == "Removed: Gift cards")
        #expect(session.spec.removedStories?.map(\.title) == ["Gift cards"])
        #expect(session.spec.isReady)

        runner.add([change((.requirements, "<!-- MVP line -->\n", "<!-- MVP line -->\n\n## 2. Gift cards\n\nP2\n\nAs a member, I want to buy a gift card.\n\n- 2.1 WHEN a member pays, THE APP SHALL email the gift card.\n"))])
        await session.restoreStory("2")
        #expect(runner.requests[6].prompt.contains("Put story 2 “Gift cards” back into REQUIREMENTS.md"))
        #expect(runner.requests[6].prompt.contains("- 2.1 WHEN a member pays, THE APP SHALL email the gift card."))
        #expect(session.stories.map(\.id) == ["1", "2"])
        #expect(session.spec.removedStories?.isEmpty == true)
        #expect(session.decisions.first?.title == "Restored: Gift cards")
    }

    /// R7: an error shows where it came from, and one place's error doesn't clear another's.
    @Test func errorsStayInTheirPlace() async throws {
        let (session, runner) = try await readyFeature()
        runner.add([[.failed(.timeout)]])
        #expect(!(await session.tell("Add reminders.")))
        let tellError = try #require(session.problems[.tell])
        await session.run(session.tasks[0])   // the project isn't a git repository
        #expect(session.problems[.task(1)]?.contains("git repository") == true)
        #expect(session.problems[.tell] == tellError)
        #expect(session.problems[.plan] == nil)
    }

    /// A check whose tool isn't installed stops Run before the agent starts: no tokens, the task stays ready.
    @Test func aMissingCheckToolStopsRunBeforeTheAgent() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let store = session.tasks[0]
        let requests = runner.requests.count
        var asked: [String] = []
        app?.hasTool = { tool, _ in await MainActor.run { asked.append(tool) }; return false }
        await session.run(store)
        #expect(asked == ["swift"])
        #expect(session.problems[.task(1)]?.contains("needs swift") == true)
        #expect(runner.requests.count == requests)
        #expect(session.status(of: store) == .ready)
    }

    @Test func failedRemovalPutsTheStoryBack() async throws {
        let (session, runner) = try await readyFeature()
        runner.add([change((.tasks, "no such task", ""))])
        await session.removeStory("2")
        #expect(session.documents[.requirements] == requirements)
        #expect(session.spec.unplacedChange == nil)
        #expect(session.problems[.plan]?.contains("Gift cards") == true)
        #expect(try await onDisk(session, "REQUIREMENTS.md") == requirements)
    }

    // MARK: - Edits by hand

    @Test func editWaitsForUpdateKeepOrUndo() async throws {
        let (session, runner) = try await readyFeature()
        let edited = requirements.replacingOccurrences(of: "reserve a spot.", with: "reserve up to two spots.")
        session.save(edited, for: .requirements)
        #expect(session.spec.builtOnEdit == [.architecture, .tasks])
        #expect(!session.spec.isReady)
        try await Task.sleep(for: .milliseconds(700))
        #expect(runner.requests.count == 5)   // no impact run on the board

        runner.add([change((.architecture, "reserves spots", "reserves up to two spots"))])
        await session.updateAfterEdit(why: "Members bring a friend.")
        let prompt = runner.requests[5].prompt
        #expect(prompt.contains("The user edited REQUIREMENTS.md by hand. Lines removed:\n- 1.1 WHEN a member taps Book, THE APP SHALL reserve a spot.\nLines added:\n- 1.1 WHEN a member taps Book, THE APP SHALL reserve up to two spots."))
        #expect(prompt.contains("leave REQUIREMENTS.md as it is. Why: Members bring a friend."))
        #expect(session.documents[.architecture]?.contains("up to two spots") == true)
        #expect(session.spec.builtOnEdit.isEmpty)
        #expect(session.spec.isReady)
        #expect(session.decisions.first?.reason == "Members bring a friend.")
        #expect(session.snapshots[.requirements] == edited)

        session.save(requirements, for: .requirements)
        await session.undoBoardEdit()
        #expect(session.documents[.requirements] == edited)
        session.save(requirements, for: .requirements)
        await session.keepEdit(why: "")
        #expect(session.documents[.requirements] == requirements)
        #expect(session.spec.isReady)
        #expect(runner.requests.count == 6)
    }

    // MARK: - Build (V2-36)

    @Test func buildChecksOnThisMacAndFinishes() async throws {
        let (session, _) = try await readyFeature()
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        #expect(session.spec.taskCount == 2)
        #expect(session.steps.map(\.kind) == [.alone, .alone])
        let (store, gifts) = (session.tasks[0], session.tasks[1])
        #expect(session.status(of: gifts) == .waiting("Starts after step 1 is done."))

        session.spec.started(store.number)
        #expect(session.spec.build == .building)
        #expect(session.status(of: store) == .running)

        var checked: [(String, URL)] = []
        var passes = false
        app?.runCheck = { command, folder in
            await MainActor.run { checked.append((command, folder)) }
            return Check.Result(passed: await MainActor.run { passes }, output: "BookingTests FAILED")
        }
        await session.check(store)
        #expect(checked.first?.0 == "swift test")
        #expect(checked.first?.1 == session.spec.project)
        #expect(session.status(of: store) == .failed("BookingTests FAILED"))

        session.spec.started(store.number)
        #expect(session.status(of: store) == .running)
        passes = true
        await session.check(store)
        #expect(session.status(of: gifts) == .ready)

        // Gift mail has no Verify: done by hand, and the last task moves the spec to Done.
        await session.markDone(gifts)
        #expect(session.spec.build == .done)
        session.reopen(gifts)
        #expect(session.spec.build == .building)
        await session.flush()
        let saved = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: session.spec.folder.appending(path: ".mel/state.json")))
        #expect(saved.runs?[1]?.state == .done)
    }

    private func git(_ repo: URL, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-c", "user.name=Mel Tests", "-c", "user.email=tests@example.com"] + arguments
        process.currentDirectoryURL = repo
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
    }

    /// V2-17 to V2-20: Run refuses over uncommitted changes until they're put aside, runs on the spec's
    /// branch with only the task's access and the user's own model, and keeps the report, its decisions and tokens.
    @Test func aTaskRunsInMelWithItsReport() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let store = session.tasks[0]
        try "mine\n".write(to: repo.appending(path: "notes.txt"), atomically: true, encoding: .utf8)

        let report = #"Done.\n{"works":["Members can book a class."],"decisions":[{"title":"Random IDs","why":"No clashes offline.","instead":"Server numbers."}],"notDone":[],"refused":[]}"#
        runner.add([[.session("build-1"), .step("write Booking/Store.swift"), .denied(["Bash: mkdir tmp"]), .usage(tokens: 9_000), .done(result: report)]])
        await session.run(store)
        #expect(session.blockedRun == SpecSession.BlockedRun(task: 1, files: ["notes.txt"]))
        #expect(session.status(of: store) == .ready)

        await session.clearBlockedRun(commit: false)
        #expect(Git.branch(at: repo) == "mel/" + session.spec.folder.lastPathComponent)
        let request = try #require(runner.requests.last)
        #expect(request.build == BuildAccess(folders: [], commands: ["sh " + session.tasks[0].checkScript(slug: session.slug)]))
        #expect(request.model == .sonnet)
        #expect(request.effort == .medium)
        #expect(request.prompt.contains(#"{"works""#))
        let run = try #require(session.spec.runs?[1])
        #expect(run.session == "build-1")
        #expect(run.tokens == 9_000)
        #expect(run.report?.works == ["Members can book a class."])
        #expect(run.report?.refused == ["Bash: mkdir tmp"])
        #expect(session.decisions.first?.title == "Random IDs")
        #expect(session.decisions.first?.source == "Task 1, while building")
        // The fake agent made no commit: the check waits for it, as for a pasted prompt.
        #expect(session.uncommitted == [1])
        #expect(session.status(of: store) == .running)
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "feat: store\n\n" + store.trailer(slug: session.spec.folder.lastPathComponent))
        app?.runCheck = { _, _ in Check.Result(passed: true, output: "") }
        await session.check(store)
        if case .done(let done) = session.status(of: store) { #expect(done.report != nil) } else { Issue.record("task 1 should be done") }
    }

    /// V2-36, V2-37: the run's `Status:` lines are the live sentence; its report keeps each work's criterion
    /// and each choice's options.
    @Test func aRunShowsItsStatusLineAndReportsCriteriaAndOptions() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let store = session.tasks[0]
        let report = #"{"works":[{"text":"Members can book a class.","id":"1.1"}],"decisions":[{"title":"Booking IDs","why":"No clashes offline.","options":["Random","From the server"]}],"notDone":[],"refused":[]}"#
        runner.add([[.session("build-1"), .text("Status: Reading the plan — what a booking needs.\n"), .step("read REQUIREMENTS.md"),
                     .text("Status: Writing the store — bookings stay after a restart.\n"), .step("write Booking/Store.swift"), .done(result: report)]])
        await session.run(store)
        #expect(session.buildStatus == BuildStatus(title: "Writing the store", line: "Bookings stay after a restart."))
        let saved = try #require(session.spec.runs?[1]?.report)
        #expect(saved.id(of: 0) == "1.1")
        #expect(saved.decisions.first?.choices == ["Random", "From the server"])
        #expect(session.decisions.first?.title == "Booking IDs")
    }

    /// V2-18: a run that stops on a question waits for the answer, which goes into DECISIONS.md and
    /// resumes the same session with it; the report then ends the task as usual.
    @Test func aRunAsksAndGoesOnWithTheAnswer() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let store = session.tasks[0]
        let question = #"{"question":{"title":"Hold a spot how long?","why":"Members see it.","options":[{"label":"2 hours","means":"Time to see the notice.","suggested":true},{"label":"At once"}]}}"#
        runner.add([[.session("build-1"), .done(result: question)]])
        await session.run(store)
        guard case .asking(let asked) = session.status(of: store) else { Issue.record("should ask"); return }
        #expect(asked.options.first?.suggested == true)
        #expect(session.spec.sidebarNote == "Task 1 asks a question")
        #expect(notifications.contains("Task 1 asks a question"))

        runner.add([[.done(result: #"{"works":["Spots are held for 2 hours."],"decisions":[],"notDone":[],"refused":[]}"#)]])
        await session.answer(store, with: "2 hours")
        let request = try #require(runner.requests.last)
        #expect(request.resumeSessionID == "build-1")
        #expect(request.prompt.contains("My answer: 2 hours"))
        #expect(session.decisions.first?.title == "Hold a spot how long?")
        #expect(session.decisions.first?.reason == "2 hours")
        #expect(session.spec.runs?[1]?.question == nil)
        #expect(session.spec.runs?[1]?.report?.works == ["Spots are held for 2 hours."])
    }

    /// OQ #40: an ask waits for the user; spec files are refused unasked; Always allow saves the rule for the next run.
    @Test func aRunAsksTheUserBeforeANewCommand() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let root = repo.resolvingSymlinksInPath().path(percentEncoded: false).trimmingCharacters(in: ["/"])
        let answers = Mutex<[Bool]>([])
        runner.onRun { request in
            guard let ask = request.ask else { return }
            Task {
                let spec = await ask(PermissionAsk(id: "a", tool: "Write", detail: "/" + root + "/specs/x/TASKS.md", rule: "Write(//" + root + "/specs/x/TASKS.md)"))
                let install = await ask(PermissionAsk(id: "b", tool: "Bash", detail: "pnpm install", rule: "Bash(pnpm install)"))
                answers.withLock { $0 = [spec, install] }
            }
        }
        runner.add([[.session("build-1")]])
        let running = Task { await session.run(session.tasks[0]) }
        for _ in 0..<100 where session.asks.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(session.asks.map(\.detail) == ["pnpm install"])
        #expect(notifications.contains("Task 1 wants to run a command"))
        session.answer(ask: "b", allow: .project)
        for _ in 0..<100 where answers.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(answers.withLock { $0 } == [false, true])
        #expect(session.asks.isEmpty)
        // Saved in the background.
        for _ in 0..<100 where await ProjectStore.readAllowed(project: repo).isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await ProjectStore.readAllowed(project: repo) == ["Bash(pnpm install *)"])
        await session.stop()
        await running.value

        // A variant of the allowed command goes through without asking.
        let variant = Mutex<Bool?>(nil)
        runner.onRun { request in
            guard let ask = request.ask else { return }
            Task { variant.withLock { $0 = false }; let ok = await ask(PermissionAsk(id: "c", tool: "Bash", detail: "cd web && pnpm install --frozen-lockfile", rule: "Bash(cd web && pnpm install --frozen-lockfile)")); variant.withLock { $0 = ok } }
        }
        runner.add([[.session("build-2")]])
        let again = Task { await session.run(session.tasks[0]) }
        for _ in 0..<100 where !runner.hasOpenRun || variant.withLock({ $0 }) != true { try await Task.sleep(for: .milliseconds(20)) }
        #expect(variant.withLock { $0 } == true)
        #expect(session.asks.isEmpty)
        #expect(runner.requests.last?.build?.rules == ["Bash(pnpm install *)"])
        await session.stop()
        await again.value

        // "Tasks may run anything without asking": nothing asks, spec files stay refused.
        app?.setAllowsAll(true, in: repo)
        let free = Mutex<[Bool]>([])
        runner.onRun { request in
            guard let ask = request.ask else { return }
            Task {
                let rm = await ask(PermissionAsk(id: "d", tool: "Bash", detail: "rm -rf build && git push", rule: "Bash(rm -rf build && git push)"))
                let spec = await ask(PermissionAsk(id: "e", tool: "Edit", detail: "/" + root + "/specs/x/TASKS.md", rule: "Edit(//" + root + "/specs/x/TASKS.md)"))
                free.withLock { $0 = [rm, spec] }
            }
        }
        runner.add([[.session("build-3")]])
        let third = Task { await session.run(session.tasks[0]) }
        for _ in 0..<100 where free.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(free.withLock { $0 } == [true, false])
        #expect(session.asks.isEmpty)
        await session.stop()
        await third.value
    }

    // MARK: Tests before building (OQ #55)

    private let testedTasks = "# Tasks\n\n## 1 · Booking\n\n- [ ] 1. Booking store\n  - Priority: P1\n  - Covers: 1.1\n  - Done when:\n    - 1a. WHEN a member books, THEN a spot is held. (test)\n    - 1b. The list reads at a glance. (try)\n  - Verify: `swift test`\n- [ ] 2. Gift mail\n  - Priority: P2\n  - Covers: 2.1\n"
    private let noWorks = #"{"works":[],"decisions":[],"notDone":[],"refused":[]}"#

    private func testedBuild(_ tasks: String? = nil) async throws -> (SpecSession, ScriptedRunner, URL) {
        let (session, runner) = try makeSession([[.done(result: noQuestions)], file(requirements, session: "s1"), file(architecture), file(tasks ?? testedTasks), [.done(result: agree)]])
        await session.start()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        return (session, runner, repo)
    }

    nonisolated private static func write(_ repo: URL, _ path: String, _ text: String) {
        let url = repo.appending(path: path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// The tests run keeps only test files and Mel commits them; the build run is told about them and may not change them.
    @Test func testsAreWrittenAndLockedBeforeTheTaskIsBuilt() async throws {
        let (session, runner, repo) = try await testedBuild()
        let trailer = session.tasks[0].trailer(slug: session.slug)
        app?.runCheck = { _, _ in Check.Result(passed: true, output: "✔ 1a holds a spot\nℹ tests 1") }
        runner.onRun { request in
            if request.prompt.contains("Write its tests first") {
                Self.write(repo, "Tests/BookingTests/BookingTests.swift", "@Test(\"1a holds a spot\") func holds() {}\n")
                Self.write(repo, "Package.swift", "// the tests run had no business here\n")
            } else {
                Self.commit(repo, "Store.swift", "store\n", "feat: store\n\n" + trailer)
            }
        }
        runner.add([[.done(result: "Tests/BookingTests/BookingTests.swift")], [.session("build-1"), .done(result: noWorks)]])
        await session.run(session.tasks[0])

        #expect(runner.requests.count == 7)
        let tests = runner.requests[5]
        #expect(tests.prompt.contains("- 1a. WHEN a member books, THEN a spot is held."))
        #expect(!tests.prompt.contains("1b."))
        #expect(tests.model == .sonnet && tests.resumeSessionID == nil)
        // The tests run may call the check, to see its tests load, and no earlier task's tests (none here).
        #expect(tests.build == BuildAccess(folders: [], commands: ["sh " + session.tasks[0].checkScript(slug: session.slug)]))
        #expect(session.spec.tests?[1] == ["Tests/BookingTests/BookingTests.swift"])
        #expect(!FileManager.default.fileExists(atPath: repo.appending(path: "Package.swift").path(percentEncoded: false)))
        let build = runner.requests[6]
        #expect(build.prompt.contains("Another agent wrote this task's tests from the items above: Tests/BookingTests/BookingTests.swift."))
        #expect(build.build?.locked == ["Tests/BookingTests/BookingTests.swift"])
        #expect({ if case .done = session.status(of: session.tasks[0]) { true } else { false } }())
    }

    /// One shared test file (a real run's `tests/test.sh`): a later task's tests run may add cases to it, never
    /// change one of an earlier task's.
    @Test func aLaterTaskAddsTestsToAnEarlierTestFile() async throws {
        let shared = testedTasks.replacingOccurrences(of: "- [ ] 2. Gift mail\n  - Priority: P2\n  - Covers: 2.1\n",
                                                      with: "- [ ] 2. Gift mail\n  - Priority: P2\n  - Covers: 2.1\n  - Done when:\n    - 2a. WHEN a gift is sent, THEN it is mailed. (test)\n  - Verify: `swift test`\n")
        let (session, runner, repo) = try await testedBuild(shared)
        app?.runCheck = { _, _ in Check.Result(passed: true, output: "ℹ tests 1") }
        let (first, second) = (session.tasks[0].trailer(slug: session.slug), session.tasks[1].trailer(slug: session.slug))
        let file = "tests/test.sh"
        let attempts = Mutex(0)
        runner.onRun { request in
            if request.prompt.contains("Task 1 of 2") && request.prompt.contains("Write its tests first") {
                Self.write(repo, file, "test_1a_holds_a_spot\n")
            } else if request.prompt.contains("Write its tests first") {
                let n = attempts.withLock { $0 += 1; return $0 }
                Self.write(repo, file, n == 1 ? "test_1a_changed\ntest_2a_mails_a_gift\n" : "test_1a_holds_a_spot\ntest_2a_mails_a_gift\n")
            } else {
                Self.commit(repo, "Store.swift", request.prompt.contains("Task 1 of 2") ? "store\n" : "store and mail\n",
                            "feat: work\n\n" + (request.prompt.contains("Task 1 of 2") ? first : second))
            }
        }
        runner.add([[.done(result: file)], [.session("build-1"), .done(result: noWorks)], [.done(result: file)], [.done(result: file)], [.session("build-2"), .done(result: noWorks)]])
        await session.run(session.tasks[0])
        #expect(session.spec.tests?[1] == [file])

        await session.run(session.tasks[1])
        #expect(session.problems[.task(2)]?.contains("changed earlier tasks’ tests in tests/test.sh") == true)
        #expect(try String(contentsOf: repo.appending(path: file), encoding: .utf8) == "test_1a_holds_a_spot\n")

        session.problems[.task(2)] = nil
        await session.run(session.tasks[1])
        #expect(session.spec.tests?[2] == [file])
        #expect({ if case .done = session.status(of: session.tasks[1]) { true } else { false } }())
    }

    @Test func aBuildThatChangesItsTestsFails() async throws {
        let (session, runner, repo) = try await testedBuild()
        let trailer = session.tasks[0].trailer(slug: session.slug)
        app?.runCheck = { _, _ in Check.Result(passed: true, output: "ℹ tests 1") }
        runner.onRun { request in
            if request.prompt.contains("Write its tests first") {
                Self.write(repo, "Tests/BookingTests.swift", "// 1a\n")
            } else {
                Self.commit(repo, "Tests/BookingTests.swift", "// 1a, made to pass\n", "feat: store\n\n" + trailer)
            }
        }
        runner.add([[.done(result: "")], [.session("build-1"), .done(result: noWorks)]])
        await session.run(session.tasks[0])
        guard case .failed(let output) = session.status(of: session.tasks[0]) else { Issue.record("should fail"); return }
        #expect(output.contains("must not change: Tests/BookingTests.swift"))
    }

    @Test func testsThatMissAnItemLeaveNothingAndTheTaskReady() async throws {
        let (session, runner, repo) = try await testedBuild()
        runner.onRun { _ in Self.write(repo, "Tests/BookingTests.swift", "// no ids here\n") }
        runner.add([[.done(result: "")]])
        await session.run(session.tasks[0])
        #expect(runner.requests.count == 6)   // no build run
        #expect(session.status(of: session.tasks[0]) == .ready)
        #expect(session.problems[.task(1)] == "No test names 1a. Run again to write the tests again.")
        #expect(session.spec.tests == nil)
        #expect(!FileManager.default.fileExists(atPath: repo.appending(path: "Tests/BookingTests.swift").path(percentEncoded: false)))
    }

    @Test func aCheckThatRanNoTestsFails() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let trailer = session.tasks[0].trailer(slug: session.slug)
        app?.runCheck = { _, _ in Check.Result(passed: true, output: "No tests found, exiting with code 0") }
        runner.onRun { _ in Self.commit(repo, "Store.swift", "store\n", "feat: store\n\n" + trailer) }
        runner.add([[.session("build-1"), .done(result: noWorks)]])
        await session.run(session.tasks[0])
        guard case .failed(let output) = session.status(of: session.tasks[0]) else { Issue.record("should fail"); return }
        #expect(output.hasPrefix("The check ran no tests"))
    }

    /// The last task of a phase runs every done task's check again.
    @Test func theEndOfAPhaseRunsTheEarlierChecksAgain() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let first = session.tasks[0].trailer(slug: session.slug), second = session.tasks[1].trailer(slug: session.slug)
        let broken = Mutex(false)
        app?.runCheck = { _, _ in broken.withLock { $0 } ? Check.Result(passed: false, output: "✖ 1.1 holds a spot") : Check.Result(passed: true, output: "ℹ tests 3") }
        runner.onRun { request in Self.commit(repo, request.prompt.contains("Task 1 of") ? "Store.swift" : "Mail.swift", "x\n", "feat: x\n\n" + (request.prompt.contains("Task 1 of") ? first : second)) }
        runner.add([[.session("build-1"), .done(result: noWorks)], [.session("build-2"), .done(result: noWorks)]])
        await session.run(session.tasks[0])
        #expect({ if case .done = session.status(of: session.tasks[0]) { true } else { false } }())
        broken.withLock { $0 = true }
        await session.run(session.tasks[1])
        guard case .failed(let output) = session.status(of: session.tasks[1]) else { Issue.record("task 2 should fail"); return }
        #expect(output.hasPrefix("Task 1's check fails now: `swift test`."))
    }

    /// V2-21: Stop leaves the task stopped; Run again resumes its session; Undo stashes and it is ready again.
    @Test func aStoppedRunResumesOrIsUndone() async throws {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let store = session.tasks[0]
        runner.add([[.session("build-1"), .step("write Booking/Store.swift")]])
        let running = Task { await session.run(store) }
        for _ in 0..<100 where !runner.hasOpenRun { try await Task.sleep(for: .milliseconds(20)) }
        #expect(session.runningTask == 1)
        await session.stop()
        await running.value
        #expect(session.status(of: store) == .stopped)
        #expect(session.problems.isEmpty)

        runner.add([[.failed(.user)]])
        await session.run(store)
        #expect(runner.requests.last?.resumeSessionID == "build-1")
        #expect(session.status(of: store) == .stopped)

        try "half\n".write(to: repo.appending(path: "Store.swift"), atomically: true, encoding: .utf8)
        await session.undoStopped(store)
        #expect(session.status(of: store) == .ready)
        #expect(!FileManager.default.fileExists(atPath: repo.appending(path: "Store.swift").path(percentEncoded: false)))
    }

    /// What a build run's agent leaves behind: `text` in `file`, committed as task `number`.
    nonisolated private static func commit(_ repo: URL, _ file: String, _ text: String, _ message: String) {
        try? text.write(to: repo.appending(path: file), atomically: true, encoding: .utf8)
        for arguments in [["add", file], ["commit", "--quiet", "--no-edit", "-m", message]] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-c", "user.name=Mel Tests", "-c", "user.email=tests@example.com"] + arguments
            process.currentDirectoryURL = repo
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
    }

    /// A ready feature on `main`, building, with every check passing; its tasks commit `shared.txt`.
    private func buildingInMel() async throws -> (SpecSession, ScriptedRunner, URL) {
        let (session, runner) = try await readyFeature()
        let repo = session.spec.project
        try git(repo, "init", "--quiet", "-b", "main")
        try git(repo, "commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        app?.runCheck = { _, _ in Check.Result(passed: true, output: "") }
        let slug = session.spec.folder.lastPathComponent
        runner.onRun { request in
            guard let number = ["1", "2"].first(where: { request.prompt.contains("Mel-Task: \(slug)/\($0)") }) else { return }
            Self.commit(repo, "shared.txt", "task \(number)\n", "feat: task \(number)\n\nMel-Task: \(slug)/\(number)")
        }
        return (session, runner, repo)
    }

    private let works = #"{"works":["It works."],"decisions":[],"notDone":[],"refused":[]}"#

    /// V2-17 Run the rest: stops at a question, goes on after the answer; V2-22: Merge into main
    /// fast-forwards main, deletes the spec branch and costs no run.
    @Test func theRestRunsInOrderThenMergesIntoMain() async throws {
        let (session, runner, repo) = try await buildingInMel()
        let question = #"{"question":{"title":"Hold a spot how long?","why":"Members see it.","options":[{"label":"2 hours","suggested":true}]}}"#
        runner.add([[.done(result: question)]])
        await session.runRest()
        #expect(session.status(of: session.tasks[1]) != .running)
        guard case .asking = session.status(of: session.tasks[0]) else { Issue.record("task 1 should ask"); return }
        #expect(!session.runsRest)
        #expect(session.spec.base == "main")

        runner.add([[.done(result: works)]])
        await session.answer(session.tasks[0], with: "2 hours")
        runner.add([[.done(result: works)]])
        let before = runner.requests.count
        await session.runRest()
        #expect(runner.requests.count == before + 1)
        #expect(session.spec.build == .done)
        #expect(session.nextTask == nil)

        await session.mergeIntoMain()
        #expect(runner.requests.count == before + 1)
        #expect(session.spec.mergedInto == "main")
        #expect(Git.branch(at: repo) == "main")
        #expect(!(await Git.hasBranch(session.branch, in: repo)))
        #expect(try String(contentsOf: repo.appending(path: "shared.txt"), encoding: .utf8) == "task 2\n")
    }

    /// V2-23: main moved and conflicts. Nothing is merged; a resolve run that doesn't commit puts both
    /// branches back; one that commits ends with its report, and Merge into main then goes through.
    @Test func aMergeConflictIsResolvedByClaudeCode() async throws {
        let (session, runner, repo) = try await buildingInMel()
        runner.add([[.done(result: works)], [.done(result: works)]])
        await session.runRest()
        #expect(session.spec.build == .done)
        try git(repo, "checkout", "--quiet", "main")
        Self.commit(repo, "shared.txt", "main\n", "feat: main moved")
        try git(repo, "checkout", "--quiet", session.branch)

        await session.mergeIntoMain()
        #expect(session.mergeConflict?.files == ["shared.txt"])
        #expect(session.spec.mergedInto == nil)
        #expect(Git.branch(at: repo) == session.branch)

        runner.onRun(nil)
        runner.add([[.done(result: works)]])
        await session.resolveConflict()
        #expect(!Git.isMerging(in: repo))
        #expect(session.problems[.merge]?.contains("didn’t finish") == true)
        #expect(session.mergeConflict != nil)

        runner.onRun { _ in Self.commit(repo, "shared.txt", "main and task 2\n", "Merge main") }
        runner.add([[.done(result: #"{"works":["Both changes are in."],"decisions":[{"title":"Kept both lines","why":"Both matter.","instead":""}],"notDone":[],"refused":[]}"#)]])
        await session.resolveConflict()
        let request = try #require(runner.requests.last)
        #expect(request.build == BuildAccess(folders: ["shared.txt"], commands: []))
        #expect(request.prompt.contains("- shared.txt"))
        #expect(session.mergeConflict == nil)
        #expect(session.resolveReport?.works == ["Both changes are in."])
        #expect(session.decisions.first?.source == "Merging main, while building")

        await session.mergeIntoMain()
        #expect(session.spec.mergedInto == "main")
        #expect(try String(contentsOf: repo.appending(path: "shared.txt"), encoding: .utf8) == "main and task 2\n")
    }

    @Test func aTaskIsDoneOnlyOnceGitHasItsCommit() async throws {
        let (session, _) = try await readyFeature()
        let repo = session.spec.project
        func git(_ arguments: String...) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-c", "user.name=Mel Tests", "-c", "user.email=tests@example.com"] + arguments
            process.currentDirectoryURL = repo
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
        }
        try git("init", "--quiet")
        try git("commit", "--quiet", "--allow-empty", "-m", "Start")
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        let store = session.tasks[0]
        session.spec.started(store.number)
        session.spec.based(store.number, on: try #require(await Git.head(at: repo)))
        #expect(store.runPrompt(slug: session.spec.folder.lastPathComponent, of: 2).contains(store.trailer(slug: session.spec.folder.lastPathComponent)))

        var checks = 0
        app?.runCheck = { _, _ in
            await MainActor.run { checks += 1 }
            return Check.Result(passed: true, output: "")
        }
        await session.check(store)
        await session.markDone(store)
        #expect(checks == 0)
        #expect(session.uncommitted == [1])
        #expect(session.status(of: store) == .running)

        try git("commit", "--quiet", "--allow-empty", "-m", "feat: local store\n\n" + store.trailer(slug: session.spec.folder.lastPathComponent))
        await session.check(store)
        #expect(checks == 1)
        #expect(session.uncommitted.isEmpty)
        if case .done = session.status(of: store) {} else { Issue.record("task 1 should be done") }
    }

    @Test func planGoesBackToTheBoardAndStartBuildingReturns() async throws {
        let (session, _) = try await readyFeature()
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        session.spec.started(1)
        session.reopenPlan()
        #expect(session.spec.stage == .board)
        #expect(session.spec.isReady)
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        #expect(session.spec.stage == .done)
        #expect(session.spec.runs?[1]?.state == .running)   // runs stay
    }

    // MARK: - Stops

    @Test func stoppedDraftResumesInItsSessionAndFinishedFilesStay() async throws {
        let (session, runner) = try makeSession([
            [.done(result: noQuestions)],
            file(requirements, session: "s1"),
            [.session("s2"), .text("# Architecture\n\n## Modules\n\n- Booking: reserves spots.\n\n## Data\n\nBook"), .failed(.usageLimit(resetsAt: nil))],
            [.text("## Data\n\nBookings.\n"), .done(result: "")],
            file(tasks), [.done(result: agree)],
        ])
        await session.start()
        #expect(session.spec.halted == Halt(reason: .usageLimit(resetsAt: nil), file: .architecture))
        #expect(session.spec.fileState(.architecture) == .needsYou)
        #expect(session.spec.fileState(.requirements) == .ready)
        #expect(notifications == ["Yoga Studio stopped"])
        #expect(runner.requests.count == 3)

        await session.resumeBoard()
        #expect(runner.requests[3].resumeSessionID == "s2")
        #expect(runner.requests[3].prompt.contains("## Modules"))
        #expect(!runner.requests[3].prompt.contains("Book\n"))
        #expect(session.documents[.architecture] == "# Architecture\n\n## Modules\n\n- Booking: reserves spots.\n\n## Data\n\nBookings.\n")
        #expect(session.spec.isReady)
    }

    @Test func userStopHaltsAndUnreadableAnswersHalt() async throws {
        let (session, runner) = try makeSession([[.done(result: noQuestions)], [.text(requirements), .text("\n" + trailer), .done(result: "")], [], [.done(result: "Done!")], change()])
        await session.start()
        let answering = Task { await session.answerCard("requirements-waitlist", .option(1, note: nil)) }
        try await wait { runner.hasOpenRun }
        await session.stop()
        await answering.value
        #expect(session.spec.halted == Halt(reason: .user))
        #expect(session.spec.changeRequests.count == 1)   // the answer still waits

        await session.resumeBoard()
        #expect(session.spec.halted?.reason == .crashed("Claude Code's reply couldn't be read."))
        #expect(runner.requests.count == 4)   // no retry loop
        runner.add([file(architecture), file(tasks), [.done(result: agree)]])
        await session.resumeBoard()
        #expect(session.spec.changeRequests.isEmpty)
        #expect(session.spec.isReady)
    }

    @Test func quickFixIsOneFileAndNoCheck() async throws {
        let (session, runner) = try makeSession([[.done(result: noQuestions)], file("# Fix\n\n## What breaks\n\nIt crashes.\n")], size: .quickFix)
        await session.start()
        #expect(runner.requests.count == 2)
        #expect(session.spec.isReady)
        try await session.startBuilding(commitToGit: false, writeAgentsFile: false)
        #expect(session.spec.stage == .done)
    }

    // MARK: - Tokens, conflicts, attachments

    @Test func tokensAreSummedPerStep() async throws {
        let (session, runner) = try makeSession([
            [.usage(tokens: 900), .done(result: noQuestions)],
            [.text(requirements), .usage(tokens: 4_000), .done(result: "")],
            [.text(architecture), .usage(tokens: 3_000), .done(result: "")],
            [.text(tasks), .usage(tokens: 2_000), .done(result: "")],
            [.usage(tokens: 1_500), .done(result: agree)],
            change((.tasks, "Gift mail", "Gift card mail"), tokens: 800),
            [.usage(tokens: 1_000), .failed(.timeout)],
        ])
        await session.start()
        #expect(await session.tell("Call task 2 Gift card mail."))
        #expect(await session.tell("Add a waitlist.") == false)   // tokens of a run that failed still count
        #expect(runner.requests.count == 7)
        #expect(session.spec.tokens == [.questions: 900, .requirements: 4_000, .architecture: 3_000, .tasks: 2_000, .checks: 1_500, .changes: 1_800])
        #expect(session.spec.tokenTotal == 13_200)
        #expect(session.lastChange == nil)
        let state = try await onDisk(session, ".mel/state.json")
        #expect(state.contains(#""changes" : 1800"#))
    }

    @Test func externalEditWithUnsavedTextIsAConflict() async throws {
        let (session, _) = try await readyFeature()
        await session.flush()
        session.save("# Requirements\n\nMine\n", for: .requirements)
        try "# Requirements\n\nTheirs\n".write(to: session.spec.folder.appending(path: "REQUIREMENTS.md"), atomically: true, encoding: .utf8)
        try await wait { session.conflict != nil }
        #expect(session.conflict == .requirements)

        session.resolveConflict(keepMine: false)
        #expect(session.conflict == nil)
        #expect(session.documents[.requirements] == "# Requirements\n\nTheirs\n")
    }

    @Test func attachmentsAreListedInThePrompts() async throws {
        let (session, runner) = try makeSession([[.done(result: noQuestions)], file(requirements), file(architecture), file(tasks), [.done(result: agree)]])
        try await session.attachLog("crash at launch")
        await session.start()
        let name = try #require(session.spec.attachments.first?.fileName)
        for request in runner.requests.prefix(2) { #expect(request.prompt.contains("specs/yoga-studio/.mel/attachments/\(name)")) }
    }

    @Test func aSpecFromBeforeTheBoardOpensOnIt() async throws {
        // 0.4 left REQUIREMENTS.md in review with a round-2 question open.
        let (session, runner) = try makeSession([change((.requirements, "reserve a spot", "reserve a spot or offer the waitlist")), file(architecture), file(tasks), [.done(result: agree)]])
        let folder = session.spec.folder
        try requirements.write(to: folder.appending(path: "REQUIREMENTS.md"), atomically: true, encoding: .utf8)
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: ".mel/state.json"))) as? [String: Any])
        object["stage"] = ["review": ["_0": "requirements"]]
        object["docs"] = ["requirements": "review", "architecture": "locked", "tasks": "locked"]
        object["questions"] = [["id": "requirements-waitlist", "title": "Is there a waitlist?", "why": "", "shapes": "requirements", "round": 2, "options": [["label": "Yes", "note": "", "suggested": true]]] as [String: Any]]
        try JSONSerialization.data(withJSONObject: object).write(to: folder.appending(path: ".mel/state.json"))

        let old = SpecSession(spec: try SpecStore.loadState(in: folder), app: try #require(app))
        #expect(old.spec.stage == .board)
        #expect(old.spec.openCards.map(\.text) == ["Is there a waitlist?"])
        _ = session
        app?.specs.removeAll()   // only the reloaded session runs
        app?.specs.append(old.spec)
        await old.answerCard("requirements-waitlist", .option(0, note: nil))
        #expect(runner.requests.count == 4)
        #expect(old.documents[.requirements]?.contains("offer the waitlist") == true)
        #expect(old.spec.isReady)
    }
}
