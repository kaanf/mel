import Foundation
import MelAgent
import MelSpec
import MelStorage
import MelSystem

extension SpecSession {
    // MARK: - Edits and conflicts

    /// An edit in the app. Written after 500 ms without further edits, unless the file changed
    /// on disk meanwhile: then it's a conflict, never an overwrite.
    func save(_ text: String, for kind: DocKind) {
        guard documents[kind] != text else { return }
        documents[kind] = text
        markEdited(kind)
        pendingSaves[kind]?.cancel()
        pendingSaves[kind] = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let store else { return }
            pendingSaves[kind] = nil
            await io?.value
            if let disk = await store.read(kind), disk != saved[kind] {
                conflictText = disk
                conflict = kind
                return
            }
            write(text, for: kind)
        }
    }

    /// Keep Mine writes the editor text; Use File takes the text on disk.
    func resolveConflict(keepMine: Bool) {
        guard let kind = conflict else { return }
        conflict = nil
        if keepMine {
            saveNow(documents[kind] ?? "", for: kind)
        } else {
            pendingSaves.removeValue(forKey: kind)?.cancel()
            documents[kind] = conflictText
            saved[kind] = conflictText
            markEdited(kind)
        }
    }

    private func saveNow(_ text: String, for kind: DocKind) {
        pendingSaves.removeValue(forKey: kind)?.cancel()
        documents[kind] = text
        markEdited(kind)
        write(text, for: kind)
    }

    func fileChanged(_ kind: DocKind, _ text: String) {
        switch work {
        case .drafting(kind), .rewriting(kind): return   // Mel is writing it
        default: break
        }
        switch FileWatcher.resolve(fileText: text, editorText: documents[kind] ?? "", savedText: saved[kind] ?? "") {
        case .reload(let text):
            documents[kind] = text
            saved[kind] = text
            markEdited(kind)
        case .conflict(let fileText):
            conflictText = fileText
            conflict = kind
        }
    }

    /// A written file the user changed becomes `edited`; the files built on it wait for Update or Keep.
    private func markEdited(_ kind: DocKind) {
        spec.editedOnBoard(kind)
    }

    // MARK: Edits by hand

    /// The edit banner's Update: one change run brings the files built on the edit in line.
    func updateAfterEdit(why: String) async {
        let edited = spec.size.files.filter { spec.docs[$0] == .edited }
        guard !edited.isEmpty, work == .idle else { return }
        let requests = edited.map { kind in
            "The user edited \(kind.fileName) by hand. \(Self.diff(before: snapshots[kind] ?? "", after: documents[kind] ?? ""))\nChange the other files to match; leave \(kind.fileName) as it is." + (why.isEmpty ? "" : " Why: \(why)")
        }
        switch await doing(.changing(request: nil, task: nil), { await change(requests, answers: false) }) {
        case .applied:
            await keepEdit(why: why)
        case .stopped(let reason):
            if reason != .user { problems[.plan] = Self.message(reason) }
        case .unreadable:
            problems[.plan] = "Claude Code's reply couldn't be read."
        case .unplaced, .refused:
            break   // an unplaced Update shows V2-7; the banner stays for Keep or Undo
        }
    }

    /// "Keep them as they are" (and Done when nothing was built on the edit).
    func keepEdit(why: String) async {
        let edited = spec.size.files.filter { spec.docs[$0] == .edited }
        guard !edited.isEmpty else { return }
        edited.forEach(saveSnapshot)
        spec.settleEdit()
        if !why.isEmpty { addDecision(title: "Edited \(edited.map(\.fileName).joined(separator: ", "))", reason: why, source: "You") }
        await runBoard()
    }

    /// Undo on the banner: the edited files go back to what Mel last wrote.
    func undoBoardEdit() async {
        for kind in spec.size.files where spec.docs[kind] == .edited {
            guard let text = snapshots[kind] else { continue }
            pendingSaves.removeValue(forKey: kind)?.cancel()
            documents[kind] = text
            write(text, for: kind)
        }
        spec.settleEdit()
        await runBoard()
    }

    /// The lines an edit removed and added.
    private static func diff(before: String, after: String) -> String {
        let old = before.split(whereSeparator: \.isNewline).map(String.init)
        let new = after.split(whereSeparator: \.isNewline).map(String.init)
        var removed: [String] = [], added: [String] = []
        for change in new.difference(from: old) {
            switch change {
            case .remove(_, let line, _): removed.append(line)
            case .insert(_, let line, _): added.append(line)
            }
        }
        return (removed.isEmpty ? "" : "Lines removed:\n\(removed.joined(separator: "\n"))\n") + (added.isEmpty ? "" : "Lines added:\n\(added.joined(separator: "\n"))")
    }

    // MARK: - Decisions

    @discardableResult
    func addDecision(title: String, reason: String, source: String, replaces: String? = nil, affects: [String] = []) -> String {
        let id = Decision.nextID(after: decisions)
        decisions.insert(Decision(id: id, title: title, reason: reason, source: source, date: .now, replaces: replaces, affects: affects), at: 0)
        saveDecisions()
        return id
    }

    /// Takes back the decision an undone change logged.
    func removeDecision(_ id: String) {
        decisions.removeAll { $0.id == id }
        saveDecisions()
    }

    private func saveDecisions() {
        guard let store else { return }
        let (decisions, place) = (decisions, place)
        io = Task { [io] in
            await io?.value
            do { try await store.writeDecisions(decisions) } catch { problems[place] = error.localizedDescription }
        }
    }

    /// The first sentence, at most 60 characters.
    static func title(_ text: String) -> String {
        let sentence = text.split(separator: "\n").first.map { $0.split(separator: ". ").first.map(String.init) ?? String($0) } ?? text
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines.union(["."]))
        return trimmed.count > 60 ? String(trimmed.prefix(59)) + "…" : trimmed
    }

    /// Question IDs must stay unique; the agent may reuse a slug.
    static func unique(_ questions: [Question], after existing: [Question]) -> [Question] {
        var taken = Set(existing.map(\.id))
        return questions.map { q in
            let q = taken.contains(q.id) ? q.with(id: "\(q.id)-\(taken.count)") : q
            taken.insert(q.id)
            return q
        }
    }

    // MARK: - Disk

    var projectFolder: URL { spec.project }

    func saveSnapshot(_ kind: DocKind) {
        let text = documents[kind] ?? ""
        snapshots[kind] = text
        guard let store else { return }
        let place = place
        io = Task { [io] in
            await io?.value
            do { try await store.saveSnapshot(text, for: kind) } catch { problems[place] = error.localizedDescription }
        }
    }

    func write(_ text: String, for kind: DocKind) {
        guard let store else { return }
        saved[kind] = text
        watcher?.noteWritten(text, for: kind)
        let place = place
        io = Task { [io] in
            await io?.value
            do { try await store.write(text, for: kind) } catch { problems[place] = error.localizedDescription }
            // The project spec's files are what every other spec of the project reads.
            if spec.size == .project, let app { await app.reloadContext(of: Project(folder: spec.project)) }
        }
    }

    func persist() {
        app?.update(spec)
        guard let store else { return }
        let spec = spec
        io = Task { [io] in
            await io?.value
            await store.saveState(spec)
        }
    }

    /// Waits for pending writes and saves the state now. For tests and quitting.
    func flush() async {
        await io?.value
        try? await store?.flushState()
    }

    // MARK: - Prompt text

    func intakePrompt() async -> String {
        var values = await promptValues(drafting: spec.size.files[0])
        values["size"] = switch spec.size {
        case .product: "Product"
        case .project: "New project: the project spec (what it is, how it is built and looks, and its features in build order)"
        default: spec.size.boardLabel
        }
        values["topics"] = spec.size.topics.map { "- \($0)" }.joined(separator: "\n")
        values["count"] = String(spec.size.intakeQuestions)
        values["kinds"] = spec.size.kindsText
        return Prompt.intake.build(values, language: spec.language)
    }

    /// The values every prompt shares. In a running conversation the project context and the idea
    /// are already in it.
    /// V2-31: the cards for criteria that change a project spec rule.
    func todayQuestions(_ text: String, kind: DocKind) async -> [Question] {
        guard kind == .requirements || kind == .spec, let today = await ProjectStore.readProjectSpec(project: projectFolder) else { return [] }
        let criteria = MarkdownParser.blocks(text).compactMap { block -> (id: String, text: String)? in
            if case .criterion(let id, let text) = block { (id, text) } else { nil }
        }
        return Spec.todayQuestions(criteria: criteria, file: kind, today: today)
    }

    /// The project spec (`specs/current/`) is read for each prompt; small files.
    func promptValues(drafting kind: DocKind) async -> [String: String] {
        let today = await ProjectStore.readProjectSpec(project: projectFolder)
        let context = app?.contexts[Project(folder: spec.project).id]
        let project = projectFeature.flatMap { context?.promptText(feature: $0) } ?? context?.promptText
        let attachments = spec.attachments.map { "- specs/\(slug)/.mel/attachments/\($0.fileName)" }
        let held = spec.conversation == nil ? nil : "(earlier in this conversation)"
        return ["name": spec.name, "idea": held ?? spec.idea, "files": spec.size.filesText,
                "project": held ?? (spec.size == .project ? "(none: these files are the project spec)" : project ?? "(no project spec yet)"),
                "attachments": attachments.isEmpty ? "(none)" : attachments.joined(separator: "\n"),
                "answers": spec.answersText, "decide": spec.decideText, "steps": kind.stepsText,
                "today": today.flatMap { $0.areas.isEmpty ? nil : $0.promptText(about: spec.idea + "\n" + spec.answersText) }
                    ?? "(No rules yet: specs/current/ is empty or missing.)"]
    }

    /// The files of `kinds` for a conversation prompt: the text of those it hasn't seen as they are
    /// now, and the names of the rest.
    func filesText(_ kinds: [DocKind]) -> String {
        let unseen = spec.conversation?.unseen(kinds, in: documents) ?? kinds
        for kind in unseen { sending[kind] = documents[kind] ?? "" }
        // A file sent whole needs none of Mel's edits to it.
        spec.conversation?.pending?.removeAll { unseen.contains($0.file) }
        let held = kinds.filter { !unseen.contains($0) }
        guard !held.isEmpty else { return text(of: unseen) }
        let note = "Unchanged since you last saw them in this conversation, with the edits since applied: \(held.map(\.fileName).joined(separator: ", "))."
        return unseen.isEmpty ? note : text(of: unseen) + "\n\n" + note
    }

    func text(of kinds: [DocKind]) -> String {
        let text = kinds.map { "### \($0.fileName)\n\n\(documents[$0] ?? "")" }.joined(separator: "\n\n")
        return text.isEmpty ? "(none yet)" : text
    }
}
