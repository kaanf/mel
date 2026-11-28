import SwiftUI
import MelSpec

/// Build's shared pieces: errors, the push banner, the project spec review (V2-34), GitHub in Mel's column.
extension BuildView {
    // MARK: Built

    /// A push or the pull request failed (offline, rejected); the tasks stay Done.
    /// An error in the card or panel it belongs to.
    func problem(_ error: String) -> some View {
        Text(error).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.cautionText).fixedSize(horizontal: false, vertical: true)
    }

    func pushBanner(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
            Text(error).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.bannerTitle).fixedSize(horizontal: false, vertical: true)
            Button("Push again") { Task { await session.publish() } }.buttonStyle(BoardPillStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.x12)
        .padding(.horizontal, Theme.Space.x14)
        .surface(Theme.Colors.bannerFill, .banner, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    // MARK: Project spec (V2-34)

    /// "Update how the app works today": this spec's deltas by project spec file, merged by id in Swift.
    var projectSpecCard: some View {
        let changes = session.projectSpecChanges
        let files = changes.map(\.file).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return VStack(alignment: .leading, spacing: Theme.Space.x16) {
            VStack(alignment: .leading, spacing: Theme.Space.x4) {
                Text("Update how the app works today").textStyle(Theme.Text.headline).accessibilityAddTraits(.isHeader)
                Text("specs/current/ describes the app as it is. Every new spec is checked against it, so it should know what this spec changed.")
                    .textStyle(Theme.Text.bodyLoose)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(files, id: \.self) { file in projectSpecFile(file, rows: changes.filter { $0.file == file }) }
            if let error = session.problems[.projectSpec] { problem(error) }
            FlowLayout(spacing: Theme.Space.x10) {
                Button("Update the project spec") { Task { await session.updateProjectSpec() } }
                    .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.panelButton, padding: Theme.Space.x16, text: Theme.Text.bodyBold))
                    .disabled(session.isRunning)
                Button("Not now") { session.projectSpecLater() }
                    .buttonStyle(BoardPillStyle(height: Theme.Size.panelButton, padding: Theme.Space.x14, text: Theme.Text.body))
                Text("Merged by requirement id on this Mac: no agent run, no tokens.")
                    .textStyle(Theme.Text.captionLoose)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .frame(height: Theme.Size.panelButton)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func projectSpecFile(_ file: String, rows: [ProjectSpec.Change]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.x8) {
                Text(file).textStyle(Theme.Text.codeBold)
                if rows.contains(where: \.newFile) {
                    Text("New file").textStyle(Theme.Text.captionBold).foregroundStyle(Theme.Colors.addedSign)
                        .padding(.horizontal, Theme.Space.x6).frame(height: 18)
                        .background(Theme.Colors.openChipFill, in: Capsule())
                }
                Spacer(minLength: 0)
                Text("\(rows.count) \(rows.count == 1 ? "change" : "changes")").textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
            }
            .padding(.horizontal, Theme.Space.x12)
            .frame(height: 40)
            .background(Theme.Colors.freeAnswerFill)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.Colors.separatorLight).frame(height: 0.5) }
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x10) {
                    deltaTag(row.kind).frame(width: 64)
                    Text(row.id).textStyle(Theme.Text.codeCaption).foregroundStyle(Theme.Colors.secondaryLabel).frame(width: 44, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        if let before = row.before {
                            Text(before).textStyle(Theme.Text.bodyLoose).foregroundStyle(Theme.Colors.removedLine)
                                .strikethrough(true, color: Theme.Colors.removedLine.opacity(0.4)).fixedSize(horizontal: false, vertical: true)
                        }
                        Text(row.text).textStyle(Theme.Text.bodyLoose)
                            .strikethrough(row.kind == .removed, color: Theme.Colors.removedLine.opacity(0.4))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, Theme.Space.x10)
                .padding(.horizontal, Theme.Space.x12)
                .overlay(alignment: .top) { if i > 0 { Rectangle().fill(Theme.Colors.separatorTable).frame(height: 0.5) } }
            }
        }
        .surface(Theme.Colors.background, .reviewFile, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(file)
    }

    func deltaTag(_ kind: ProjectSpec.Change.Kind) -> some View {
        let (word, fill, ink): (String, Color, Color) = switch kind {
        case .added: ("Adds", Theme.Colors.successBadgeFill, Theme.Colors.addedSign)
        case .changed: ("Changes", Theme.Colors.changeTagFill, Theme.Colors.changeTagText)
        case .removed: ("Removes", Theme.Colors.disagreePill, Theme.Colors.disagreeText)
        }
        return Text(word).textStyle(Theme.Text.captionBold).foregroundStyle(ink)
            .padding(.horizontal, 7).frame(height: Theme.Size.questionPill)
            .background(fill, in: Capsule())
    }

    /// After the update: what changed, with Undo.
    var projectSpecResult: some View {
        let changes = session.projectSpecChanges
        let added = changes.count { $0.kind == .added }, changed = changes.count { $0.kind != .added }
        let files = Set(changes.map(\.file)).count
        return VStack(alignment: .leading, spacing: Theme.Space.x8) {
            HStack(spacing: Theme.Space.x10) {
                DoneMark(size: 18)
                Text("Updated how the app works today: \(added) added, \(changed) changed in \(files) \(files == 1 ? "file" : "files").")
                    .textStyle(Theme.Text.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Undo") { Task { await session.undoProjectSpecUpdate() } }
                    .buttonStyle(DesignLinkStyle())
                    .padding(.horizontal, Theme.Space.x4)
            }
            if let error = session.problems[.projectSpec] { problem(error) }
        }
        .padding(.vertical, Theme.Space.x10)
        .padding(.horizontal, Theme.Space.x12)
        .surface(Theme.Colors.background, .tellResult, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    func toggle(_ set: inout Set<Int>, _ number: Int) {
        if set.contains(number) { set.remove(number) } else { set.insert(number) }
    }

    func tellLink(_ task: SpecTask) -> some View {
        Button("Tell Mel about this") {
            telling = task
            isTelling = true
        }
            .buttonStyle(DesignLinkStyle())
            .padding(.horizontal, Theme.Space.x4)
            .frame(height: Theme.Size.button)
            .help("Tell Mel what this task turned up; the request says it came from task \(task.number)")
    }

    /// GH-4: the pull request and GitHub's checks, over How building works.
    func onGitHub(_ pull: PullRequest) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x10) {
            Text("On GitHub").textStyle(Theme.Text.boardTitle).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: Theme.Space.x10) {
                HStack(spacing: Theme.Space.x8) {
                    Button("#\(pull.number) \(spec.name)", action: session.openPullRequest)
                        .buttonStyle(.plain)
                        .textStyle(Theme.Text.bodyBold)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help("Open the pull request on GitHub")
                    Text(pull.merged ? "Merged" : "Open")
                        .textStyle(Theme.Text.captionBold)
                        .foregroundStyle(pull.merged ? Theme.Colors.mergedChipText : Theme.Colors.openChipText)
                        .padding(.horizontal, Theme.Space.x8)
                        .frame(height: Theme.Size.prChip)
                        .background(pull.merged ? Theme.Colors.mergedChipFill : Theme.Colors.openChipFill, in: Capsule())
                }
                Text("\(session.branch) → main · \(tasks.count) \(tasks.count == 1 ? "commit" : "commits")")
                    .textStyle(Theme.Text.codeCaptionLoose)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                ForEach(session.pullStatus?.checks ?? [], id: \.name) { check in
                    HStack(spacing: Theme.Space.x8) {
                        StatusDot(style: check.outcome == .pending ? .ring(Theme.Colors.accent) : .filled(check.outcome == .passed ? Theme.Colors.success : Theme.Colors.failure))
                        Text(check.name).textStyle(Theme.Text.callout).frame(maxWidth: .infinity, alignment: .leading)
                        Text(check.outcome == .pending ? "running" : check.outcome == .passed ? "passed" : "failed")
                            .textStyle(Theme.Text.caption)
                            .foregroundStyle(Theme.Colors.secondaryLabel)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, Theme.Space.x12)
            .padding(.horizontal, Theme.Space.x14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(Theme.Colors.background, .storyCard, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            Text("Through your GitHub CLI. Pushing and merging use no tokens.").textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
        }
    }
}
