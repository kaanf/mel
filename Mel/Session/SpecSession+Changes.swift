import Foundation
import MelAgent
import MelSpec
import MelStorage
import MelSystem

extension SpecSession {
    // MARK: Changes

    /// The line under Tell Mel after a change (V2-4), with what Undo needs.
    struct ChangeResult: Hashable {
        /// "Changed 2 places in REQUIREMENTS.md, 1 in TASKS.md".
        var line: String
        var tokens: Int
        /// The new text of each changed passage, highlighted in an open file.
        var passages: [DocKind: [String]]
        /// Build (V2-13): tasks the change added, and tasks whose text it changed.
        var newTasks: Set<Int> = []
        var updatedTasks: Set<Int> = []
        /// V2-26: what the user asked, each edit with the section it landed in, and the ones undone.
        var request = ""
        var edits: [Change.Edit] = []
        var sections: [String?] = []
        var reverted: Set<Int> = []
        var before: [DocKind: String] = [:]
        var decision: String?

        init(line: String, tokens: Int, passages: [DocKind: [String]]) {
            self.line = line
            self.tokens = tokens
            self.passages = passages
        }
    }

    enum ChangeEnd {
        case applied, unplaced, stopped(StopReason), unreadable, refused

        var isApplied: Bool { if case .applied = self { true } else { false } }
    }

    /// One change run over the written files: applies its edits, or records the files where they don't fit.
    func change(_ requests: [String], attachments: [Attachment] = [], answers: Bool, only: DocKind? = nil) async -> ChangeEnd {
        // Where (V2-24): one file sends only that file and asks for edits only there.
        let written = only.map { [$0] }.flatMap { $0.allSatisfy(spec.written.contains) ? $0 : nil } ?? spec.written
        guard !written.isEmpty else { return .refused }
        trimConversation()
        var values = await promptValues(drafting: written[0])
        values["reading"] = attachments.isEmpty
            ? "Everything you need is in this conversation. Do not read files or call tools."
            : "You may open the attachments below with Read. Everything else you need is in this conversation."
        values["requests"] = requests.map { "- " + $0 }.joined(separator: "\n")
        values["attachments"] = attachments.isEmpty ? "(none)" : attachments.map { "- specs/\(slug)/.mel/attachments/\($0.fileName)" }.joined(separator: "\n")
        values["current"] = filesText(written)
        values["kinds"] = written.map { "`\($0.rawValue)`" }.joined(separator: ", ")
        let spent = spec.tokens?[.changes] ?? 0
        activity = []
        lastChange = nil
        let end = await converse(Prompt.change.build(values, fillGaps: spec.fillGaps, whenThen: spec.whenThen ?? true, language: spec.language), step: .changes)
        switch end {
        case .done(let reply):
            // Edits that weren't put in place: the conversation's idea of these files is wrong now.
            guard let change = try? Change.decode(reply) else {
                spec.conversation?.forget(written)
                return .unreadable
            }
            let current = Dictionary(uniqueKeysWithValues: written.map { ($0, documents[$0] ?? "") })
            guard let texts = change.apply(to: current) else {
                spec.conversation?.forget(change.edits.map(\.file))
                spec.unplacedChange = UnplacedChange(request: requests.joined(separator: "\n"), change: change, files: change.unplaced(in: current), answers: answers)
                return .unplaced
            }
            install(texts, line: change.summary(order: written), passages: Dictionary(grouping: change.edits, by: \.file).mapValues { $0.map(\.new) }, spent: spent, edits: change.edits)
            return .applied
        case .stopped(.sessionNotFound):
            return await change(requests, attachments: attachments, answers: answers, only: only)
        case .stopped(let reason):
            return .stopped(reason)
        case .refused:
            return .refused
        }
    }

    /// Puts changed files in place (text, disk, snapshot), reruns Mel's own checks and sets the result line.
    private func install(_ texts: [DocKind: String], line: String, passages: [DocKind: [String]] = [:], spent: Int, edits: [Change.Edit] = []) {
        let oldTasks = Dictionary(tasks.map { ($0.number, $0) }) { first, _ in first }
        var before: [DocKind: String] = [:]
        for (kind, text) in texts {
            before[kind] = documents[kind]
            let final = text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
            documents[kind] = final
            write(final, for: kind)
            saveSnapshot(kind)
            spec.conversation?.saw([kind: final])
        }
        refreshChecks()
        if spec.stage == .done { spec.retasked(tasks) }
        var result = ChangeResult(line: line, tokens: (spec.tokens?[.changes] ?? 0) - spent, passages: passages)
        result.before = before
        result.request = telling ?? ""
        result.edits = edits
        result.sections = edits.map { Change.section(of: $0, in: documents[$0.file] ?? "") }
        result.newTasks = Set(tasks.filter { oldTasks[$0.number] == nil }.map(\.number))
        result.updatedTasks = Set(tasks.filter { task in oldTasks[task.number].map { $0 != task } ?? false }.map(\.number))
        lastChange = result
    }

    /// Mel's own checks by ID, free, after the files changed. Contradictions keep their cards.
    func refreshChecks() {
        guard var analysis = spec.analysis else { return }
        analysis.refresh(requirements: documents[.requirements] ?? "", experience: spec.size.files.contains(.experience) ? documents[.experience] ?? "" : nil, tasks: documents[.tasks] ?? "")
        spec.checked(analysis)
    }

    /// The answers given since the files were written, in one run.
    func applyAnswers() async -> Bool {
        switch await change(spec.changeRequests, answers: true) {
        case .applied:
            spec.changed()
            return true
        case .unplaced, .refused:
            return false
        case .stopped(let reason):
            spec.halt(reason, during: .change)
            if reason != .user { app?.notify("\(spec.name) stopped", Self.message(reason), nil) }
            return false
        case .unreadable:
            problems[.plan] = "Claude Code's reply couldn't be read."
            spec.halt(.crashed("Claude Code's reply couldn't be read."), during: .change)
            return false
        }
    }

    /// Tell Mel: one request against the written files, with the user's words as the decision's
    /// reason. On Build, `task` is where the request came from. False when the run didn't finish:
    /// the request stays in the box.
    @discardableResult
    func tell(_ text: String, files: [URL] = [], task: SpecTask? = nil, only: DocKind? = nil) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard spec.stage != .discovery, work == .idle, !text.isEmpty, !spec.written.isEmpty, spec.halted == nil, spec.unplacedChange == nil else { return false }
        let request = task.map { "Found while building task \($0.number) (\($0.title)): " + text } ?? text
        problems[.tell] = nil
        tellFound = []
        tellReply = ""
        let end = await doing(.changing(request: text, task: task?.number)) {
            var attachments: [Attachment] = []
            if let store {
                for file in files { if let attachment = try? await store.attach(copying: file) { attachments.append(attachment) } }
                spec.attachments += attachments
            }
            return await change([request], attachments: attachments, answers: false, only: only)
        }
        switch end {
        case .applied:
            lastChange?.decision = addDecision(title: Self.title(text), reason: request, source: "Tell Mel")
            await runBoard()
            return true
        case .unplaced:
            return true   // V2-7 takes over; Cancel hands the request back
        case .stopped(let reason):
            if reason != .user { problems[.tell] = Self.message(reason) }
            return false
        case .unreadable:
            problems[.tell] = "Claude Code's reply couldn't be read."
            return false
        case .refused:
            return false
        }
    }

    /// Undo on the result line: the changed files go back as they were.
    func undoChange() {
        guard let change = lastChange, work == .idle else { return }
        for (kind, text) in change.before {
            spec.conversation?.edited(kind, from: documents[kind] ?? "", to: text)
            documents[kind] = text
            write(text, for: kind)
            saveSnapshot(kind)
        }
        if let id = change.decision { removeDecision(id) }
        lastChange = nil
        refreshChecks()
        if spec.stage == .done { spec.retasked(tasks) }
    }

    func dismissChange() {
        lastChange = nil
    }

    /// V2-26 Undo this / Redo: the edit's file again from before the change, with every edit not undone.
    func toggleEdit(_ index: Int) {
        guard var change = lastChange, change.edits.indices.contains(index), work == .idle else { return }
        if change.reverted.contains(index) { change.reverted.remove(index) } else { change.reverted.insert(index) }
        let kind = change.edits[index].file
        let kept = Change(edits: change.edits.enumerated().filter { $0.element.file == kind && !change.reverted.contains($0.offset) }.map(\.element))
        guard let before = change.before[kind], let text = kept.apply(to: [kind: before])?[kind] ?? (kept.edits.isEmpty ? before : nil) else { return }
        let final = text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        spec.conversation?.edited(kind, from: documents[kind] ?? "", to: final)
        documents[kind] = final
        write(final, for: kind)
        saveSnapshot(kind)
        change.passages[kind] = kept.edits.map(\.new)
        lastChange = change
        refreshChecks()
        if spec.stage == .done { spec.retasked(tasks) }
    }

    /// Dictate (V2-24): macOS speech-to-text into the focused box.
    func dictate() { SystemActions.startDictation() }

    /// "Rewrite FILE" (V2-7): the agent writes the first unplaced file whole. It is the only whole
    /// rewrite, and always the user's choice. The edits that did fit go in once no file is left.
    func rewriteUnplaced() async {
        guard var unplaced = spec.unplacedChange, let kind = unplaced.files.first, work == .idle else { return }
        let before = documents[kind] ?? ""
        trimConversation()
        var values = await promptValues(drafting: kind)
        values["file"] = kind.fileName
        values["instruction"] = unplaced.request
        values["current"] = filesText([kind])
        values["approved"] = filesText(spec.written.filter { $0 != kind })
        let spent = spec.tokens?[.changes] ?? 0
        let prompt = Prompt.rewrite.build(values, fillGaps: spec.fillGaps, whenThen: spec.whenThen ?? true, language: spec.language)
        let end = await doing(.rewriting(kind)) { await stream(kind, prompt: prompt, step: .changes) }
        if case .stopped(.sessionNotFound) = end {
            write(before, for: kind)
            return await rewriteUnplaced()
        }
        guard case .done(let result) = end else {
            // Nothing changes on a stop: the file goes back and the offer stays.
            write(before, for: kind)
            if case .stopped(let reason) = end, reason != .user { problems[.tell] = Self.message(reason) }
            return
        }
        var texts = [kind: DraftText.file(fromReply: reply.isEmpty ? result : reply, kind: kind)]
        unplaced.files.removeFirst()
        unplaced.change = unplaced.change.without([kind])
        if unplaced.files.isEmpty {
            let current = Dictionary(uniqueKeysWithValues: spec.written.map { ($0, documents[$0] ?? "") })
            texts.merge(unplaced.change.apply(to: current) ?? [:]) { rewritten, _ in rewritten }
            spec.unplacedChange = nil
            if unplaced.answers { spec.changed() }
        } else {
            spec.unplacedChange = unplaced
        }
        install(texts, line: "Rewrote \(kind.fileName)", spent: spent)
        lastChange?.decision = addDecision(title: "Rewrote \(kind.fileName)", reason: unplaced.request, source: "You chose a full rewrite")
        await runBoard()
    }

    /// Cancel on the same offer: nothing changed. Returns a typed request for the Tell Mel box.
    @discardableResult
    func cancelUnplaced() async -> String {
        guard let unplaced = spec.unplacedChange, work == .idle else { return "" }
        spec.unplacedChange = nil
        if unplaced.answers { spec.changed() }
        await runBoard()
        return unplaced.answers ? "" : unplaced.request
    }

    // MARK: - Attachments

    func attach(_ files: [URL]) async throws {
        guard let store else { return }
        for file in files { spec.attachments.append(try await store.attach(copying: file)) }
    }

    func attachLog(_ text: String) async throws {
        guard let store else { return }
        spec.attachments.append(try await store.attachLog(text))
    }

    func removeAttachment(_ attachment: Attachment) async throws {
        try await store?.remove(attachment)
        spec.attachments.removeAll { $0 == attachment }
    }
}
