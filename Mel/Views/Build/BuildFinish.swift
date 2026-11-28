import SwiftUI
import MelSpec

/// Build's ends (V2-22, V2-23, V2-34, GH-4, GH-5) and a part's report (V2-19), until 11.3 and 11.4 redraw
/// them as V2-37 and V2-38.
extension BuildView {
    // MARK: Built

    @ViewBuilder
    var builtBanner: some View {
        if let pull = spec.pullRequest { pullBanner(pull) } else if let conflict = session.mergeConflict { conflictBanner(conflict) } else { localBanner }
    }

    var laterStories: [Story] { session.stories.filter { !$0.isFirst } }

    @ViewBuilder
    var planLater: some View {
        let later = laterStories
        if !later.isEmpty {
            Button("Plan the \(later.count) later \(later.count == 1 ? "story" : "stories")") { session.reopenPlan() }
                .buttonStyle(BoardPillStyle(kind: spec.pullRequest?.merged == true ? .accent : .white))
        }
    }

    /// GH-4 / GH-5: the spec's pull request: Merge, Merge when checks pass, a failed check, merged.
    @ViewBuilder
    func pullBanner(_ pull: PullRequest) -> some View {
        let status = session.pullStatus
        if let failed = status?.failed.first, !pull.merged {
            VStack(alignment: .leading, spacing: Theme.Space.x8) {
                Text("GitHub’s check “\(failed.name)” failed on #\(pull.number)").textStyle(Theme.Text.bodyBold).foregroundStyle(Theme.Colors.bannerTitle)
                Text("Its tasks passed their checks on this Mac, so it may depend on GitHub’s runner. Nothing was merged. Fix it with Tell Mel or in your terminal on \(session.branch); Mel pushes what you commit after the next Check it.")
                    .textStyle(Theme.Text.calloutLoose)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.Space.x8) {
                    Button("View on GitHub", action: session.openPullRequest).buttonStyle(BoardPillStyle(kind: .accent))
                    Button("Push again") { Task { await session.publish() } }.buttonStyle(BoardPillStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Space.x12)
            .padding(.horizontal, Theme.Space.x14)
            .surface(Theme.Colors.bannerFill, .banner, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        } else {
            let pending = status?.pending.isEmpty == false
            VStack(alignment: .leading, spacing: Theme.Space.x8) {
                HStack(spacing: Theme.Space.x8) {
                    if pull.merged { DesignIcon(glyph: .check, size: Theme.Size.doneCheck, weight: 2.2).foregroundStyle(Theme.Colors.success) }
                    Text(pull.merged ? "Merged into main on GitHub" : "The first version is built").textStyle(Theme.Text.boardTitle)
                }
                Text(pull.merged
                     ? "#\(pull.number) was squashed into one commit on main. Mel deleted \(session.branch) and switched this Mac to an up-to-date main."
                     : "All \(tasks.count) tasks are on \(session.branch). Mel opened pull request #\(pull.number) with what works now and the decisions made while building.")
                    .textStyle(Theme.Text.calloutLoose)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.Space.x8) {
                    if !pull.merged {
                        Button(pull.autoMerge ? "Merges when checks pass" : pending ? "Merge when checks pass" : "Merge pull request") {
                            Task { await session.mergePullRequest(auto: pending) }
                        }
                        .buttonStyle(BoardPillStyle(kind: .accent))
                        .disabled(pull.autoMerge || session.isMerging)
                    }
                    planLater
                    Button("View on GitHub", action: session.openPullRequest).buttonStyle(BoardPillStyle())
                    if spec.projectSpec == .later {
                        Button("Update how the app works today…") { session.projectSpecLater(false) }.buttonStyle(DesignLinkStyle())
                    }
                    if session.isMerging { ProgressView().controlSize(.small) }
                }
                if !pull.merged, let status {
                    Text(pending ? "GitHub is still running \(status.pending.count) of \(status.checks.count) checks. Mel merges as soon as they pass, even if you close this window."
                         : status.checks.isEmpty ? "Merge squashes the \(tasks.count) task commits into one on main." : "GitHub’s \(status.checks.count) checks passed. Merge squashes the \(tasks.count) task commits into one on main.")
                        .textStyle(Theme.Text.caption)
                        .foregroundStyle(Theme.Colors.secondaryLabel)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Space.x14)
            .padding(.horizontal, Theme.Space.x16)
            .surface(Theme.Colors.resultFill, .result, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .contain)
        }
    }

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

    /// V2-22 without GitHub: Merge into main once the tasks ran in Mel on the spec branch.
    var localBanner: some View {
        let later = laterStories
        let byHand = spec.runs?.values.contains { $0.byHand } == true
        let inMel = spec.base != nil
        let merged = spec.mergedInto
        let decisions = tasks.reduce(0) { $0 + (spec.runs?[$1.number]?.report?.decisions.count ?? 0) }
        return VStack(alignment: .leading, spacing: Theme.Space.x8) {
            HStack(spacing: Theme.Space.x8) {
                if merged != nil { DesignIcon(glyph: .check, size: Theme.Size.doneCheck, weight: 2.2).foregroundStyle(Theme.Colors.success) }
                Text(merged.map { "Merged into \($0)" } ?? "The first version is built").textStyle(Theme.Text.boardTitle)
            }
            Text(builtText(byHand: byHand, inMel: inMel, merged: merged, decisions: decisions, later: later))
                .textStyle(Theme.Text.calloutLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
            if let report = session.resolveReport, merged == nil {
                VStack(alignment: .leading, spacing: Theme.Space.x4) {
                    Text("Claude Code merged \(session.baseBranch) into \(session.branch)").textStyle(Theme.Text.calloutBold)
                    ForEach(report.works + report.notDone, id: \.self) { line in
                        Text(line).textStyle(Theme.Text.captionLoose).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let error = session.problems[.merge] { problem(error) }
            HStack(spacing: Theme.Space.x8) {
                if inMel, merged == nil {
                    Button("Merge into \(session.baseBranch)") { Task { await session.mergeIntoMain() } }
                        .buttonStyle(BoardPillStyle(kind: .accent))
                        .disabled(session.isMerging || session.isRunning)
                }
                if !later.isEmpty {
                    Button("Plan the \(later.count) later \(later.count == 1 ? "story" : "stories")") { session.reopenPlan() }
                        .buttonStyle(BoardPillStyle(kind: inMel && merged == nil ? .white : .accent))
                }
                if spec.projectSpec == .later {
                    Button("Update how the app works today…") { session.projectSpecLater(false) }
                        .buttonStyle(DesignLinkStyle())
                        .padding(.horizontal, Theme.Space.x4)
                        .frame(height: Theme.Size.button)
                }
                if !inMel {
                    Button("Start over", action: session.startOver)
                        .buttonStyle(DesignLinkStyle())
                        .padding(.horizontal, Theme.Space.x4)
                        .frame(height: Theme.Size.button)
                }
                if session.isMerging { ProgressView().controlSize(.small) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.x14)
        .padding(.horizontal, Theme.Space.x16)
        .surface(Theme.Colors.resultFill, .result, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
    }

    func builtText(byHand: Bool, inMel: Bool, merged: String?, decisions: Int, later: [Story]) -> String {
        if let merged {
            return "The \(tasks.count) tasks’ commits are on \(merged). Mel deleted \(session.branch)."
        }
        let laterText = later.isEmpty ? "" : " \(later.count) \(later.count == 1 ? "story is" : "stories are") still in Later: \(later.map(\.title).joined(separator: ", "))."
        guard inMel else {
            return (byHand ? "All \(tasks.count) tasks are done." : "All \(tasks.count) tasks passed their checks.") + " The spec moved to Done." + laterText
        }
        let decided = decisions == 0 ? "" : " \(decisions) \(decisions == 1 ? "decision was" : "decisions were") made while building; they’re in each task’s report and in DECISIONS.md."
        return (byHand ? "All \(tasks.count) tasks are done" : "All \(tasks.count) tasks passed their checks") + " and are committed on \(session.branch)." + decided + laterText
    }

    /// V2-23: merging would conflict. Nothing was merged; Claude Code resolves it on the spec branch,
    /// with a report, or the user does in Terminal.
    func conflictBanner(_ conflict: SpecSession.MergeConflict) -> some View {
        let count = conflict.files.count
        return VStack(alignment: .leading, spacing: Theme.Space.x8) {
            Text("\(session.baseBranch) changed while you built: \(count) \(count == 1 ? "file conflicts" : "files conflict")")
                .textStyle(Theme.Text.calloutBold)
                .foregroundStyle(Theme.Colors.bannerTitle)
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                ForEach(conflict.files, id: \.self) { file in
                    Text(file).textStyle(Theme.Text.codeCaptionList).foregroundStyle(Theme.Colors.bodyLabel).lineLimit(1).truncationMode(.middle)
                }
            }
            Text("Nothing was merged. \(session.baseBranch) and the spec branch are as they were.")
                .textStyle(Theme.Text.calloutLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
            if session.isResolving {
                HStack(spacing: Theme.Space.x8) {
                    ProgressView().controlSize(.small)
                    Text(session.activity.last?.text ?? "Claude Code is resolving it…").textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.bodyLabel).lineLimit(1)
                    Spacer(minLength: 0)
                    Button("Stop") { Task { await session.stop() } }.buttonStyle(BoardPillStyle())
                }
            } else {
                FlowLayout(spacing: Theme.Space.x8) {
                    Button { Task { await session.resolveConflict() } } label: {
                        HStack(spacing: Theme.Space.x6) {
                            Text("Let Claude Code resolve it")
                            Text("about \(TokenStep.text(conflict.tokens)) tokens").fontWeight(.regular).opacity(0.85)
                        }
                    }
                    .buttonStyle(BoardPillStyle(kind: .accent))
                    .disabled(session.isRunning)
                    Button("Open in Terminal", action: session.openMergeInTerminal).buttonStyle(BoardPillStyle())
                    Button("Cancel", action: session.cancelMerge)
                        .buttonStyle(DesignLinkStyle())
                        .padding(.horizontal, Theme.Space.x4)
                        .frame(height: Theme.Size.button)
                }
            }
            if let error = session.problems[.merge] { problem(error) }
            Text("Claude Code’s fix comes with a report like a task’s, and you merge after it.")
                .textStyle(Theme.Text.caption)
                .foregroundStyle(Theme.Colors.secondaryLabel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.x12)
        .padding(.horizontal, Theme.Space.x14)
        .surface(Theme.Colors.bannerFill, .banner, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
    }

    /// V2-19: what a task run in Mel says it did, for someone who doesn't code.
    func reportView(_ report: BuildReport, task: SpecTask, tokens: Int?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            if !report.works.isEmpty {
                reportGroup("What works now") {
                    ForEach(report.works, id: \.self) { Text($0).textStyle(Theme.Text.bodyLoose).fixedSize(horizontal: false, vertical: true) }
                }
            }
            if !report.decisions.isEmpty {
                reportGroup("Decided while building · \(report.decisions.count)") {
                    ForEach(report.decisions, id: \.self) { decision in
                        VStack(alignment: .leading, spacing: Theme.Space.x4) {
                            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
                                Text(decision.title).textStyle(Theme.Text.bodyBold).frame(maxWidth: .infinity, alignment: .leading)
                                Button("Change…") {
                                    telling = task
                                    isTelling = true
                                }
                                .buttonStyle(DesignLinkStyle())
                                .help("Tell Mel what you want instead; the request says it came from task \(task.number)")
                            }
                            if !decision.why.isEmpty { Text(decision.why).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true) }
                            if !decision.instead.isEmpty { Text("Instead: \(decision.instead)").textStyle(Theme.Text.captionLoose).foregroundStyle(Theme.Colors.secondaryLabel).fixedSize(horizontal: false, vertical: true) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, Theme.Space.x10)
                        .padding(.horizontal, Theme.Space.x12)
                        .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
                    }
                    Text("Saved in DECISIONS.md with the decisions from planning.").textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
                }
            }
            if !report.notDone.isEmpty {
                reportGroup("Not done") {
                    ForEach(report.notDone, id: \.self) { Text($0).textStyle(Theme.Text.calloutLoose).fixedSize(horizontal: false, vertical: true) }
                }
            }
            // Mostly the agent's own extra tries; closed unless asked for (real run 2026-11-27).
            if !report.refused.isEmpty {
                let open = shownRefused.contains(task.number)
                Button(open ? "Hide what wasn’t allowed" : "\(report.refused.count) \(report.refused.count == 1 ? "thing" : "things") weren’t allowed") { toggle(&shownRefused, task.number) }
                    .buttonStyle(DesignLinkStyle())
                if open {
                    ForEach(report.refused, id: \.self) { Text($0).textStyle(Theme.Text.captionLoose).foregroundStyle(Theme.Colors.secondaryLabel).fixedSize(horizontal: false, vertical: true) }
                }
            }
            if let tokens {
                Text("Built with \(TokenStep.text(tokens)) tokens.").textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
            }
        }
    }

    func reportGroup(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x6) {
            Text(title).textStyle(Theme.Text.calloutBold).foregroundStyle(Theme.Colors.bodyLabel).accessibilityAddTraits(.isHeader)
            content()
        }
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
