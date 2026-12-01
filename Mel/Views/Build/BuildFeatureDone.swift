import SwiftUI
import MelSpec

/// V3-3: a feature merged; Update the project spec in Swift (no run), one commit, with Undo.
extension BuildView {
    /// The decisions ticked as lasting: all but the ones unticked.
    var lastingDecisions: Set<String> { Set(session.decisions.map(\.id)).subtracting(featureOnly) }

    var featureDoneTitle: some View {
        HStack(alignment: .top, spacing: Theme.Space.x12) {
            DoneMark(size: 28)
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                Text(featurePlace).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel)
                Text("\(spec.name) is built").textStyle(Theme.Text.projectTitle).accessibilityAddTraits(.isHeader)
            }
        }
    }

    /// "Kingdom and Dynasty › Feature 4 of 8 · merged into main".
    private var featurePlace: String {
        let base = spec.mergedInto ?? session.baseBranch
        guard let i = session.projectFeature, let project = session.projectSession else { return "Merged into \(base)" }
        let count = FeatureList.parse(project.documents[.features] ?? "").features.count
        return "\(project.spec.name) › Feature \(i + 1) of \(count) · merged into \(base)"
    }

    var featureDoneCard: some View {
        let changes = session.projectSpecChanges
        let edits = session.architectureChanges.edits
        return VStack(alignment: .leading, spacing: Theme.Space.x14) {
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                Text("Update the project spec").textStyle(Theme.Text.sectionTitle).accessibilityAddTraits(.isHeader)
                Text("So the next feature starts from how the app is now. Mel does this itself: no agent run, one commit, Undo.")
                    .textStyle(Theme.Text.calloutLoose)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !changes.isEmpty {
                doneSection("How it works today", note: "specs/current/") {
                    ForEach(currentRows(changes), id: \.self) { row in
                        (Text(row.tag).foregroundStyle(row.added ? Theme.Colors.successLabel : Theme.Colors.featureDoneChange).fontWeight(.semibold)
                            + Text("  \(row.file)") + Text(row.note).foregroundStyle(Theme.Colors.secondaryLabel))
                            .textStyle(Theme.Text.calloutLoose)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !edits.isEmpty {
                doneSection("ARCHITECTURE.md", note: "\(edits.count) \(edits.count == 1 ? "change" : "changes") from this feature", spacing: Theme.Space.x6) {
                    ForEach(Array(edits.enumerated()), id: \.offset) { _, edit in
                        ForEach(Array(Patch.lines(of: edit).enumerated()), id: \.offset) { _, line in
                            Text(line.sign.map { "\($0) " + line.text } ?? line.text)
                                .textStyle(Theme.Text.codeCaptionLoose)
                                .foregroundStyle(line.sign == "+" ? Theme.Colors.successLabel : line.sign == "-" ? Theme.Colors.removedLine : Theme.Colors.secondaryLabel)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if !session.decisions.isEmpty { decisionsSection }
            VStack(alignment: .leading, spacing: Theme.Space.x6) {
                Text("FEATURES.md").textStyle(Theme.Text.bodyBold)
                Text(featuresLine).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.bodyLabel)
            }
            if let error = session.problems[.projectSpec] { problem(error) }
            FlowLayout(spacing: Theme.Space.x8) {
                if let next = nextFeature {
                    Button { Task { await session.updateAndPlanNext(keeping: lastingDecisions) } } label: {
                        HStack(spacing: Theme.Space.x8) {
                            Text("Update and plan \(next)")
                            Text("⌘↩").textStyle(Theme.Text.caption).opacity(0.85)
                        }
                    }
                    .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.panelButton, padding: Theme.Space.x16, text: Theme.Text.bodyBold))
                    .keyboardShortcut(.return, modifiers: .command)
                }
                Button("Update only") { Task { await session.updateProjectSpec(keeping: lastingDecisions) } }
                    .buttonStyle(BoardPillStyle(kind: nextFeature == nil ? .accent : .white, height: Theme.Size.panelButton, padding: Theme.Space.x14,
                                                text: nextFeature == nil ? Theme.Text.bodyBold : Theme.Text.body))
                Button("Not now") { session.projectSpecLater() }
                    .buttonStyle(.plain)
                    .textStyle(Theme.Text.body)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .padding(.horizontal, Theme.Space.x14)
                    .frame(height: Theme.Size.panelButton)
            }
            .disabled(session.isRunning)
            .padding(.top, Theme.Space.x4)
        }
        .padding(Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .nextCard, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Update the project spec")
    }

    private var decisionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x6) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
                Text("Decisions").textStyle(Theme.Text.bodyBold)
                Text("ticked ones become project decisions; the rest stay with this feature").textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
            }
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                ForEach(session.decisions.reversed()) { decision in
                    let isOn = !featureOnly.contains(decision.id)
                    Toggle(isOn: Binding(get: { isOn }, set: { on in if on { featureOnly.remove(decision.id) } else { featureOnly.insert(decision.id) } })) {
                        HStack(spacing: Theme.Space.x10) {
                            (Text(decision.id).fontWeight(.semibold) + Text(" \(decision.title)"))
                                .textStyle(Theme.Text.calloutLoose)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(isOn ? "lasting" : "this feature only").textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .padding(.horizontal, Theme.Space.x4)
                    .frame(minHeight: Theme.Size.decisionRow)
                }
            }
        }
    }

    private func doneSection(_ title: String, note: String, spacing: CGFloat = Theme.Space.x4, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x6) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
                Text(title).textStyle(Theme.Text.bodyBold)
                Text(note).textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
            }
            VStack(alignment: .leading, spacing: spacing, content: rows)
                .padding(.vertical, Theme.Space.x10)
                .padding(.horizontal, Theme.Space.x12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.featureDoneBox))
        }
    }

    private struct CurrentRow: Hashable { var tag: String; var added: Bool; var file: String; var note: String }

    /// One row per file and kind: "+ 3 rules production.md · new area", "1 change fief.md B-3.2 · …".
    private func currentRows(_ changes: [ProjectSpec.Change]) -> [CurrentRow] {
        let files = changes.map(\.file).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return files.flatMap { file -> [CurrentRow] in
            let rows = changes.filter { $0.file == file }
            let added = rows.filter { $0.kind == .added }, changed = rows.filter { $0.kind != .added }
            var out: [CurrentRow] = []
            if !added.isEmpty {
                out.append(CurrentRow(tag: "+ \(added.count) \(added.count == 1 ? "rule" : "rules")", added: true, file: file, note: rows.contains(where: \.newFile) ? " · new area" : ""))
            }
            if !changed.isEmpty {
                let note = changed.count == 1 ? " \(changed[0].id) · \(changed[0].text)" : ""
                out.append(CurrentRow(tag: "\(changed.count) \(changed.count == 1 ? "change" : "changes")", added: false, file: file, note: note))
            }
            return out
        }
    }

    private var featureList: FeatureList? {
        session.projectSession.map { FeatureList.parse($0.documents[.features] ?? "") }
    }

    /// The Planned feature after this one, by title.
    private var nextFeature: String? { featureList.flatMap { list in list.next.map { list.features[$0].title } } }

    private var featuresLine: String {
        let number = session.projectFeature.map { "\($0 + 1) · " } ?? ""
        return "\(number)\(spec.name) → Done." + (featureList.flatMap { list in list.next.map { " Next: \($0 + 1) · \(list.features[$0].title)." } } ?? "")
    }

    /// After the update: what changed, with Undo and the feature list.
    @ViewBuilder
    var featureDoneLine: some View {
        if spec.projectSpec == .updated, let done = session.featureDone {
            HStack(spacing: Theme.Space.x8) {
                DoneMark(size: 14)
                Text(updatedText(done)).textStyle(Theme.Text.body).foregroundStyle(Theme.Colors.bodyLabel).frame(maxWidth: .infinity, alignment: .leading)
                Button("Undo") { Task { await session.undoFeatureDone() } }
                    .buttonStyle(BoardPillStyle(text: Theme.Text.callout))
                Button("Features", action: session.showProjectSpec).buttonStyle(DesignLinkStyle())
            }
            .padding(.vertical, Theme.Space.x12)
            .padding(.horizontal, Theme.Space.x14)
            .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .contain)
        } else if spec.projectSpec == .later {
            HStack(spacing: Theme.Space.x8) {
                Text("The project spec isn’t updated yet. The next feature won’t see this one’s changes until it is.")
                    .textStyle(Theme.Text.calloutLoose)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                Button("Update the project spec") { session.projectSpecLater(false) }.buttonStyle(DesignLinkStyle())
            }
        }
        if let error = session.problems[.projectSpec], spec.projectSpec != nil { problem(error) }
    }

    private func updatedText(_ done: SpecSession.FeatureDone) -> String {
        let changes = session.projectSpecChanges
        let added = changes.count { $0.kind == .added }, changed = changes.count - added
        var parts: [String] = []
        if added > 0 { parts.append("\(added) \(added == 1 ? "rule" : "rules") added") }
        if changed > 0 { parts.append("\(changed) changed") }
        if done.architectureChanges > 0 {
            parts.append(done.unplaced ? "ARCHITECTURE.md waits for a rewrite on the project spec"
                                       : "\(done.architectureChanges) architecture \(done.architectureChanges == 1 ? "change" : "changes")")
        }
        parts.append("\(done.kept) \(done.kept == 1 ? "decision" : "decisions") kept")
        return "Project spec updated: " + parts.joined(separator: ", ") + ". Committed on \(spec.mergedInto ?? session.baseBranch)."
    }
}
