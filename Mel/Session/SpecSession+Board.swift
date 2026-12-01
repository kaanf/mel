import Foundation
import MelAgent
import MelSpec
import MelStorage
import MelSystem

extension SpecSession {
    // MARK: - Intake

    /// One run returns every intake question at once. With none to ask, the board starts writing.
    func start() async {
        guard spec.stage == .discovery, !spec.questions.contains(where: { $0.round == .intake }) else { return }
        problems[.plan] = nil
        guard work == .idle else { return }
        let prompt = await intakePrompt()
        let end = await doing(.intake) { await quickRun(prompt, step: .questions, effort: .low, tools: true) }
        guard spec.stage == .discovery else { return }
        switch end {
        case .done(let reply):
            guard let intake = try? Intake.decode(reply, size: spec.size) else {
                problems[.plan] = "Claude Code's reply couldn't be read."
                return
            }
            if let name = intake.name, spec.name == Spec.untitledName { await rename(to: name) }
            spec.coverage = intake.coverage
            spec.questions = Self.unique(intake.questions, after: [])
            if currentQuestion == nil { await beginBoard() }
        case .stopped(.user), .refused:
            break
        case .stopped(let reason):
            problems[.plan] = Self.message(reason)
            app?.notify("\(spec.name) stopped", Self.message(reason), nil)
        }
    }

    /// A topic is covered once the user answers its question.
    private func cover(_ question: Question) {
        guard question.answer != nil, question.answer != .agentDecides else { return }
        for i in spec.coverage.indices where spec.coverage[i].question == question.id { spec.coverage[i].state = .covered }
    }

    /// Rename… in the sidebar: the name Mel shows. The folder keeps its slug, so paths in prompts,
    /// AGENTS.md and Git stay valid.
    func setName(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != spec.name else { return }
        spec.name = name
    }

    /// Intake named an untitled spec: before any file is written, its folder takes the name.
    private func rename(to name: String) async {
        await flush()
        watcher = nil
        if let folder = try? await app?.rename(spec.id, to: name) {
            store = SpecStore(folder: folder)
            spec.folder = folder
        }
        spec.name = name
        watch()
    }

    func watch() {
        watcher = FileWatcher(folder: spec.folder) { [weak self] kind, text in
            Task { @MainActor in self?.fileChanged(kind, text) }
        }
    }

    // MARK: - Board (V2.md §0)

    /// Answers the intake question on screen; after the last one the board starts writing.
    func answerIntake(_ answer: Answer) async {
        guard let card = spec.intakeCard else { return }
        await closeAsk()
        spec.answer(card: card.id, answer)
        if let question = spec.questions.first(where: { $0.id == card.id }) { cover(question) }
        if spec.intakeCard == nil { await beginBoard() }
    }

    /// "Skip, write the plan now": the questions left become guesses.
    func skipIntake() async {
        guard spec.stage == .discovery else { return }
        await closeAsk()
        await stop()
        problems[.plan] = nil
        await beginBoard()
    }

    private func beginBoard() async {
        guard spec.stage == .discovery else { return }
        for (n, q) in spec.questions.enumerated() where q.answer != nil && q.answer != .agentDecides {
            addDecision(title: q.title, reason: q.answerText ?? "", source: "Intake Q\(n + 1)")
        }
        spec.startBoard()
        await runBoard()
    }

    /// Answers a card or changes an answer (also an intake answer, once files exist).
    func answerCard(_ id: String, _ answer: Answer) async {
        spec.answer(card: id, answer)
        let card = spec.cards.first { $0.id == id } ?? spec.questions.first { $0.id == id }.map(Card.init)
        if answer != .agentDecides, let card, let text = card.answerText {
            addDecision(title: card.text, reason: text, source: card.disagrees ? "You settled a conflict" : "Your answer")
        }
        await runBoard()
    }

    /// Change on an answered card.
    func reopenCard(_ id: String) {
        spec.reopen(card: id)
    }

    /// "Write it now": open cards become guesses and the next file starts.
    func writeNow() async {
        spec.writeNow()
        await runBoard()
    }

    /// Runs whatever the board can do without the user. Safe to call at any time.
    func continueBoard() async {
        await runBoard()
    }

    /// `job` as `work` while `body` runs; idle again after.
    func doing<T>(_ job: Work, _ body: () async -> T) async -> T {
        work = job
        defer { work = .idle }
        return await body()
    }

    func runBoard() async {
        var ran = false
        while work == .idle, let step = spec.nextStep {
            let went: Bool
            switch step {
            case .draft(let kind): went = await doing(.drafting(kind)) { await draftOnBoard(kind) }
            case .change: went = await doing(.changing(request: nil, task: nil)) { await applyAnswers() }
            case .check: went = await doing(.checkingPlan) { await check() }
            }
            guard went else { return }
            ran = true
        }
        guard ran else { return }
        if spec.isReady {
            app?.notify("\(spec.name) is ready", spec.size == .project ? "The project spec and the feature list are written." : "The plan is written. Open Mel to start building.", nil)
        } else if !spec.openCards.isEmpty {
            let count = spec.openCards.count
            app?.notify("Mel needs you", "\(count) \(count == 1 ? "question" : "questions") about \(spec.name).", nil)
        }
    }

    /// Streams `kind` into its file and returns how the run ended; `reply` holds the text.
    func stream(_ kind: DocKind, prompt: String, step: TokenStep, from partial: String = "") async -> RunEnd {
        reply = partial
        liveText = partial
        activity = []
        let end = await converse(prompt, step: step)
        liveText = ""
        return end
    }

    /// Writes `kind`, or continues it from its last complete section after a stop.
    private func draftOnBoard(_ kind: DocKind, fresh: Bool = false) async -> Bool {
        trimConversation()
        // A cut-off file continues in the conversation that was writing it.
        let partial = !fresh && spec.docs[kind] == .stopped && spec.conversation != nil ? DraftText.truncatedToLastCompleteSection(documents[kind] ?? "") : ""
        spec.begin(.draft(kind))
        if !partial.isEmpty {
            documents[kind] = partial
            write(partial, for: kind)
        }
        var values = await promptValues(drafting: kind)
        if partial.isEmpty { values["approved"] = filesText(spec.size.files.prefix { $0 != kind }.filter(spec.written.contains)) }
        let prompt = partial.isEmpty
            ? Prompt(drafting: kind, size: spec.size, projectFeature: projectFeature != nil).build(values, fillGaps: spec.fillGaps, whenThen: spec.whenThen ?? true, language: spec.language)
            : Prompt.continue.build(["file": kind.fileName, "partial": partial], whenThen: spec.whenThen ?? true, language: spec.language)
        switch await stream(kind, prompt: prompt, step: TokenStep(file: kind), from: partial) {
        case .stopped(.sessionNotFound):
            return await draftOnBoard(kind, fresh: true)
        case .done(let result):
            let full = reply.isEmpty ? result : reply
            let final = DraftText.file(fromReply: full, kind: kind).trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
            documents[kind] = final
            write(final, for: kind)
            saveSnapshot(kind)
            spec.conversation?.saw([kind: final])
            let today = await todayQuestions(final, kind: kind)
            let asked = DraftText.questions(in: full, kind: kind).map { $0.with(id: "\(kind.rawValue)-\($0.id)") } + OpenQuestion.parse(final, kind: kind).map(Question.init)
                + today
            spec.drafted(kind, asked: Self.unique(asked, after: spec.questions.filter { $0.answer != nil || $0.shapes != kind }))
            return true
        case .stopped(let reason):
            let text = DraftText.file(fromReply: reply, kind: kind)
            documents[kind] = text
            write(text, for: kind)
            spec.halt(reason, during: .draft(kind))
            if reason != .user { app?.notify("\(spec.name) stopped", Self.message(reason), nil) }
            return false
        case .refused:
            spec.halt(.user, during: .draft(kind))
            return false
        }
    }

    // MARK: Plan

    /// First version ↔ Later: Mel edits the story's tag itself, at once and with no run.
    func moveStory(_ id: String, toLater: Bool) {
        guard work == .idle, let text = documents[.requirements], let moved = Story.move(id, toLater: toLater, in: text), moved != text else { return }
        documents[.requirements] = moved
        write(moved, for: .requirements)
        spec.conversation?.edited(.requirements, from: text, to: moved)
        saveSnapshot(.requirements)
        refreshChecks()
    }

    /// V3-1: Move, Remove and Add feature edit FEATURES.md in Swift, at once and with no run; only once the
    /// project spec is ready, so no answer is waiting to patch the list.
    func editFeatures(_ edit: (inout FeatureList) -> Void) {
        guard spec.size == .project, spec.isReady, work == .idle, let text = documents[.features] else { return }
        var list = FeatureList.parse(text)
        edit(&list)
        replaceProjectFile(.features, with: list.markdown)
    }

    /// A project spec file changed by Swift on a user action (V3-1 edits, a feature's Done): written, told to the
    /// conversation and taken as the reviewed text.
    func replaceProjectFile(_ kind: DocKind, with text: String) {
        let before = documents[kind] ?? ""
        guard text != before else { return }
        documents[kind] = text
        write(text, for: kind)
        spec.conversation?.edited(kind, from: before, to: text)
        saveSnapshot(kind)
    }

    /// What Remove… on a story card would take with it.
    func removal(ofStory id: String) -> StoryRemoval? {
        StoryRemoval(story: id, requirements: documents[.requirements] ?? "", experience: spec.size.files.contains(.experience) ? documents[.experience] : nil, tasks: documents[.tasks] ?? "")
    }

    /// Remove: Mel cuts the story from REQUIREMENTS.md; one change run takes out what was built on it.
    func removeStory(_ id: String) async {
        guard spec.stage == .board, work == .idle, spec.halted == nil, spec.unplacedChange == nil, let removal = removal(ofStory: id) else { return }
        let before = documents[.requirements] ?? ""
        let requests = spec.written.compactMap { removal.instruction(for: $0) }
        documents[.requirements] = removal.requirements
        write(removal.requirements, for: .requirements)
        spec.conversation?.edited(.requirements, from: before, to: removal.requirements)
        lastChange = nil
        if !requests.isEmpty, case let end = await doing(.changing(request: nil, task: nil), { await change(requests, answers: false) }), !end.isApplied {
            // All or nothing: the story goes back.
            spec.unplacedChange = nil
            documents[.requirements] = before
            write(before, for: .requirements)
            spec.conversation?.edited(.requirements, from: removal.requirements, to: before)
            problems[.plan] = "Mel couldn't remove what was built on “\(removal.title)”. Nothing was changed."
            return
        }
        saveSnapshot(.requirements)
        var result = lastChange ?? ChangeResult(line: "", tokens: 0, passages: [:])
        result.line = "Removed “\(removal.title)”"
        result.before[.requirements] = before
        result.decision = addDecision(title: "Removed: \(removal.title)", reason: removal.summary.isEmpty ? "Nothing else was built on it." : removal.summary, source: "You")
        lastChange = result
        spec.removedStories = (spec.removedStories ?? []) + [RemovedStory(id: id, title: removal.title, section: removal.section)]
        refreshChecks()
        await runBoard()
    }

    /// Restore in DECISIONS.md: one change run puts the story back with what it needs.
    func restoreStory(_ id: String) async {
        guard spec.stage == .board, work == .idle, spec.halted == nil, spec.unplacedChange == nil, let removed = spec.removedStories?.first(where: { $0.id == id }) else { return }
        let request = "Put story \(removed.id) “\(removed.title)” back into REQUIREMENTS.md as it was below, in its place by number, and add back what the other files need for it:\n\n\(removed.section)"
        switch await doing(.changing(request: nil, task: nil), { await change([request], answers: false) }) {
        case .applied, .unplaced:
            spec.removedStories?.removeAll { $0.id == id }
            lastChange?.decision = addDecision(title: "Restored: \(removed.title)", reason: "", source: "You")
        case .stopped(let reason):
            if reason != .user { problems[.plan] = Self.message(reason) }
        case .unreadable:
            problems[.plan] = "Claude Code's reply couldn't be read."
        case .refused:
            break
        }
        await runBoard()
    }

    // MARK: Stops, checks, ready

    /// The stopped banner's Resume. After a usage limit with a known reset it waits for it and notifies.
    func resumeBoard() async {
        guard let halt = spec.halted, work == .idle else { return }
        if case .usageLimit(let resetsAt?) = halt.reason, resetsAt > .now {
            app?.notify("\(spec.name) can continue", "Your Claude usage limit has reset. Open Mel and press Resume.", resetsAt)
            try? await Task.sleep(for: .seconds(resetsAt.timeIntervalSinceNow))
            guard spec.halted == halt else { return }
        }
        spec.resume()
        problems[.plan] = nil
        await runBoard()
    }

    /// Why the board stopped, in the user's words.
    var haltText: String? { spec.halted.map { Self.message($0.reason) } }

    /// Open in Editor, in the app chosen in Settings › Specs.
    func openInEditor(_ file: String) {
        SystemActions.open(spec.folder.appending(path: file), with: app?.editor)
    }

    func showInFinder(_ kind: DocKind) {
        guard let store else { return }
        SystemActions.showInFinder(store.url(kind))
    }

    /// "Finish it myself": the cut-off file counts as written; the board goes on after the user's edit.
    func finishBoardByHand() {
        spec.finishByHand()
    }

    /// "Check again": looks for contradictions once more, on request (OQ #33).
    func checkAgain() async {
        guard spec.stage == .board, work == .idle, spec.halted == nil, spec.size.hasAnalyze, spec.written == spec.size.files else { return }
        _ = await doing(.checkingPlan) { await check() }
        await runBoard()
    }

    /// After the last file: Mel's coverage by ID, plus one run that only looks for contradictions.
    private func check() async -> Bool {
        let earlier = spec.analysis?.issues.filter { $0.kind == .contradiction && $0.answer == nil }.map { "- \($0.id) (\($0.location)): \($0.text)" } ?? []
        spec.begin(.check)
        problems[.plan] = nil
        let values = ["name": spec.name, "approved": text(of: spec.written), "kinds": spec.size.kindsText,
                      "earlier": earlier.isEmpty ? "(none: this is the first check)" : earlier.joined(separator: "\n")]
        switch await quickRun(Prompt.analyze.build(values, language: spec.language), step: .checks, effort: .medium, tools: false) {
        case .done(let reply):
            if let contradictions = try? AnalyzeResult.contradictions(in: reply) {
                var result = AnalyzeResult.coverage(requirements: documents[.requirements] ?? "", experience: spec.size.files.contains(.experience) ? documents[.experience] ?? "" : nil, tasks: documents[.tasks] ?? "")
                result.add(contradictions)
                spec.checked(result)
            } else {
                spec.checkFailed()
                problems[.plan] = "Claude Code's reply couldn't be read."
            }
            return true
        case .stopped(let reason):
            spec.halt(reason, during: .check)
            if reason != .user { app?.notify("\(spec.name) stopped", Self.message(reason), nil) }
            return false
        case .refused:
            spec.halt(.user, during: .check)
            return false
        }
    }

    /// "Start Building": writes the task prompts and, as Settings › Specs says, AGENTS.md and the commit.
    func startBuilding(commitToGit: Bool, writeAgentsFile: Bool) async throws {
        guard spec.isReady else { return }
        problems[.plan] = nil
        do {
            try await finish(commitToGit: commitToGit, writeAgentsFile: writeAgentsFile)
        } catch {
            // Shown in the inbox; without it a failed spec commit looks like nothing happened.
            problems[.plan] = "Couldn't start building: \(error.localizedDescription)"
            throw error
        }
        spec.startBuilding()
        spec.taskCount = tasks.count
        app?.setFeatureState(.building, of: spec)
        await pushBase()
    }
}
