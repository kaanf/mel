import SwiftUI
import MelSpec

/// V2-38: every part done. What the app can do now, grouped by the project spec's areas, the choices
/// Mel made, then one card to put it into the app: Merge into main, a merge that overlaps (V2-23), or
/// with a GitHub repo the pull request (GH-4, GH-5). Mel's column asks to update the project spec first.
extension BuildView {
    var showcase: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x24) {
            showcaseHead
            let groups = showcaseAreas
            if !groups.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.x12, alignment: .top), count: min(2, groups.count)),
                          alignment: .leading, spacing: Theme.Space.x12) {
                    ForEach(groups, id: \.title) { areaCard($0.title, ids: $0.ids) }
                }
            }
            madeChoices
            Button(showsParts ? "Hide the parts" : "See the \(tasks.count) \(tasks.count == 1 ? "part" : "parts")") { showsParts.toggle() }
                .buttonStyle(DesignLinkStyle())
            if showsParts { timeline.transition(.drop) }
            endCard
        }
        .padding(.top, Theme.Space.x8)
    }

    private var showcaseHead: some View {
        let count = Set(session.specCriteria.map(\.id)).count
        return VStack(alignment: .leading, spacing: Theme.Space.x6) {
            HStack(spacing: Theme.Space.x6) {
                DesignIcon(glyph: .check, size: Theme.Size.badgeCheck, weight: 2.4)
                Text("All \(tasks.count) \(tasks.count == 1 ? "part" : "parts") done")
            }
            .textStyle(Theme.Text.captionBold)
            .foregroundStyle(Theme.Colors.successLabel)
            .padding(.horizontal, Theme.Space.x10)
            .frame(height: Theme.Size.choiceTag)
            .background(Theme.Colors.successBadgeFill, in: Capsule())
            Text(merged ? "Your first version is in \(spec.mergedInto ?? "main")" : "Your first version is ready").textStyle(Theme.Text.largeTitle).accessibilityAddTraits(.isHeader)
            Text(count > 0 ? "\(spec.name) can now do \(count) \(count == 1 ? "thing" : "things"). Every check in the plan passed." : "Every part is checked and saved.")
                .textStyle(Theme.Text.introTight)
                .foregroundStyle(Theme.Colors.bodyLabel)
        }
    }

    private var merged: Bool { spec.mergedInto != nil || spec.pullRequest?.merged == true }

    /// The criteria by area, each as the run's plain sentence when a report has one.
    private var showcaseAreas: [(title: String, ids: [String])] {
        session.projectSpecNow.areas(of: session.specCriteria, other: session.projectSpecNow.areas.isEmpty ? "What it can do" : "More")
    }

    private var workSentences: [String: String] {
        var sentences: [String: String] = [:]
        for run in (spec.runs ?? [:]).values {
            guard let report = run.report else { continue }
            for (index, work) in report.works.enumerated() { if let id = report.id(of: index), sentences[id] == nil { sentences[id] = work } }
        }
        return sentences
    }

    private func areaCard(_ title: String, ids: [String]) -> some View {
        let sentences = workSentences
        return VStack(alignment: .leading, spacing: Theme.Space.x10) {
            HStack(spacing: Theme.Space.x10) {
                Text(title).textStyle(Theme.Text.boardTitle).frame(maxWidth: .infinity, alignment: .leading)
                Text("\(ids.count) of \(ids.count) work")
                    .textStyle(Theme.Text.captionBold)
                    .foregroundStyle(Theme.Colors.successLabel)
                    .padding(.horizontal, Theme.Space.x9)
                    .frame(height: Theme.Size.choiceTag)
                    .background(Theme.Colors.passedFill, in: Capsule())
            }
            ForEach(ids, id: \.self) { id in
                HStack(alignment: .top, spacing: Theme.Space.x8) {
                    DesignIcon(glyph: .check, size: Theme.Size.capCheck, weight: 2).foregroundStyle(Theme.Colors.successLabel).padding(.top, Theme.Space.x3)
                    Text(sentences[id] ?? session.criteria[id] ?? id).textStyle(Theme.Text.bodyLoose).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Theme.Space.x16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    /// Every choice from the reports, the first three shown; the rest are in DECISIONS.md.
    @ViewBuilder
    private var madeChoices: some View {
        let decisions = tasks.flatMap { spec.runs?[$0.number]?.report?.decisions ?? [] }
        if !decisions.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.x8) {
                Text("Chosen for you · \(decisions.count)").textStyle(Theme.Text.calloutBold).foregroundStyle(Theme.Colors.secondaryLabel).accessibilityAddTraits(.isHeader)
                ForEach(decisions.prefix(3), id: \.self) { decision in
                    HStack(spacing: Theme.Space.x8) {
                        // A report from before options names the choice in its title: no chip to repeat it.
                        Text(decision.title).textStyle(Theme.Text.callout).foregroundStyle(decision.options == nil ? Theme.Colors.label : Theme.Colors.secondaryLabel).frame(maxWidth: .infinity, alignment: .leading)
                        if let options = decision.options {
                        Text(options[0])
                            .textStyle(Theme.Text.captionBold)
                            .foregroundStyle(Theme.Colors.chipSelectedText)
                            .padding(.horizontal, Theme.Space.x9)
                            .frame(height: Theme.Size.choiceTag)
                            .background(Theme.Colors.chipSelected, in: Capsule())
                        }
                    }
                    .padding(.vertical, Theme.Space.x8)
                    .padding(.horizontal, Theme.Space.x10)
                    .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
                    .accessibilityElement(children: .combine)
                }
                Button(decisions.count > 3 ? "See all \(decisions.count) in DECISIONS.md" : "Open DECISIONS.md") { session.openInEditor("DECISIONS.md") }
                    .buttonStyle(DesignLinkStyle())
            }
        }
    }

    // MARK: Put it into the app

    @ViewBuilder
    private var endCard: some View {
        if let pull = spec.pullRequest {
            pullCard(pull)
        } else if let conflict = session.mergeConflict {
            conflictCard(conflict)
        } else if let base = spec.mergedInto {
            doneCard("Merged into \(base)", "The parts are one history on \(base) now. Mel deleted \(session.branch).")
        } else if spec.base != nil {
            mergeCard
        } else {
            // Built before Mel ran the parts itself: nothing on a branch to merge.
            HStack(spacing: Theme.Space.x8) {
                Text("The spec moved to Done.").textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.bodyLabel)
                Button("Start over", action: session.startOver).buttonStyle(DesignLinkStyle())
            }
        }
    }

    private var mergeCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x10) {
            HStack(spacing: Theme.Space.x10) {
                VStack(alignment: .leading, spacing: Theme.Space.x2) {
                    Text("Put it into your app").textStyle(Theme.Text.storyTitle)
                    Text("It waits on \(session.branch) until you merge.").textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.secondaryLabel)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if session.isMerging { ProgressView().controlSize(.small) }
                Button("Merge into \(session.baseBranch)") { Task { await session.mergeIntoMain() } }
                    .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.mergeButton, padding: Theme.Space.x16, text: Theme.Text.bodyBold))
                    .disabled(session.isMerging || session.isRunning)
            }
            if let report = session.resolveReport {
                VStack(alignment: .leading, spacing: Theme.Space.x4) {
                    Text("Claude Code merged \(session.baseBranch) into \(session.branch)").textStyle(Theme.Text.calloutBold)
                    ForEach(report.works + report.notDone, id: \.self) { line in
                        Text(line).textStyle(Theme.Text.captionLoose).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let error = session.problems[.merge] { problem(error) }
        }
        .padding(.vertical, Theme.Space.x16)
        .padding(.horizontal, Theme.Space.x18)
        .surface(Theme.Colors.background, .mergeCard, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    private func doneCard(_ title: String, _ line: String, @ViewBuilder actions: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x10) {
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                Text(title).textStyle(Theme.Text.boardTitle)
                Text(line).textStyle(Theme.Text.body).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
            }
            actions()
        }
        .padding(.vertical, Theme.Space.x16)
        .padding(.horizontal, Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.resultFill, .result, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    private func alertCard(_ title: String, _ line: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                Text(title).textStyle(Theme.Text.boardTitle).foregroundStyle(Theme.Colors.buildAlertTitle)
                Text(line).textStyle(Theme.Text.body).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.buildAlertFill, .banner, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    private func whiteBox(_ text: String) -> some View {
        Text(text)
            .textStyle(Theme.Text.codeCaptionList)
            .foregroundStyle(Theme.Colors.bodyLabel)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Space.x10)
            .padding(.horizontal, Theme.Space.x12)
            .background(Theme.Colors.background, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
    }

    /// V2-23: merging would overlap. Nothing was merged; Claude Code resolves it on the spec branch, with
    /// a report, or the user does in Terminal.
    private func conflictCard(_ conflict: SpecSession.MergeConflict) -> some View {
        let count = conflict.files.count
        return alertCard("\(session.baseBranch) changed while you built: \(count) \(count == 1 ? "file overlaps" : "files overlap")",
                         "Nothing was merged. Your app and this version are both as they were.") {
            whiteBox(conflict.files.joined(separator: "\n"))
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
                        HStack(spacing: Theme.Space.x8) {
                            Text("Let Claude Code resolve it")
                            Text("about \(TokenStep.text(conflict.tokens)) tokens").fontWeight(.regular).opacity(0.9)
                        }
                    }
                    .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.mergeButton, padding: Theme.Space.x16, text: Theme.Text.bodyBold))
                    .disabled(session.isRunning)
                    Button("Open in Terminal", action: session.openMergeInTerminal)
                        .buttonStyle(BoardPillStyle(height: Theme.Size.mergeButton, padding: Theme.Space.x14, text: Theme.Text.body))
                    Button("Cancel", action: session.cancelMerge).buttonStyle(DesignLinkStyle(text: Theme.Text.body)).frame(height: Theme.Size.mergeButton)
                }
            }
            if let error = session.problems[.merge] { problem(error) }
            Text("Claude Code’s fix comes with a report like a part’s, and you merge after it.").textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel)
        }
    }

    /// GH-4, GH-5: the spec's pull request in place of Merge into main.
    @ViewBuilder
    private func pullCard(_ pull: PullRequest) -> some View {
        let status = session.pullStatus
        if pull.merged {
            doneCard("Merged into main on GitHub", "#\(pull.number) is one commit on main now. Mel deleted the branch and brought this Mac’s main up to date.") {
                HStack(spacing: Theme.Space.x8) {
                    if !laterStories.isEmpty {
                        Button("Plan what’s next") { session.reopenPlan() }
                            .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.mergeButton, padding: Theme.Space.x16, text: Theme.Text.bodyBold))
                    }
                    Button("View on GitHub", action: session.openPullRequest)
                        .buttonStyle(BoardPillStyle(height: Theme.Size.mergeButton, padding: Theme.Space.x14, text: Theme.Text.body))
                }
            }
        } else if let failed = status?.failed.first {
            alertCard("GitHub’s check “\(failed.name)” failed on #\(pull.number)",
                      "Its parts passed their checks on this Mac, so it may depend on GitHub’s runner. Nothing was merged.") {
                HStack(spacing: Theme.Space.x8) {
                    Button("View on GitHub", action: session.openPullRequest)
                        .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.mergeButton, padding: Theme.Space.x16, text: Theme.Text.bodyBold))
                    Button("Push again") { Task { await session.publish() } }
                        .buttonStyle(BoardPillStyle(height: Theme.Size.mergeButton, padding: Theme.Space.x14, text: Theme.Text.body))
                    // A flaky run or a bot's status can fail while the same check passed in another run;
                    // GitHub lets the owner merge then, so Mel does too.
                    Button("Merge anyway") { Task { await session.mergePullRequest(auto: false) } }
                        .buttonStyle(BoardPillStyle(height: Theme.Size.mergeButton, padding: Theme.Space.x14, text: Theme.Text.body))
                        .disabled(session.isMerging)
                    if session.isMerging { ProgressView().controlSize(.small) }
                }
                Text("Fix it with Tell Mel or in your terminal on \(session.branch); Mel pushes what it saves next.").textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel)
                if let error = session.problems[.merge] { problem(error) }
            }
        } else {
            let pending = status?.pending.isEmpty == false
            VStack(alignment: .leading, spacing: Theme.Space.x10) {
                VStack(alignment: .leading, spacing: Theme.Space.x2) {
                    HStack(spacing: Theme.Space.x4) {
                        Text("Pull request").textStyle(Theme.Text.storyTitle)
                        Button("#\(pull.number)", action: session.openPullRequest).buttonStyle(DesignLinkStyle(text: Theme.Text.storyTitle))
                        Text("is open on GitHub").textStyle(Theme.Text.storyTitle)
                    }
                    Text("Each part was pushed once its check passed. The pull request says what the app can do and the choices.")
                        .textStyle(Theme.Text.calloutLoose)
                        .foregroundStyle(Theme.Colors.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Theme.Space.x8) {
                    Button(pull.autoMerge ? "Merges when checks pass" : pending ? "Merge when checks pass" : "Merge pull request") {
                        Task { await session.mergePullRequest(auto: pending) }
                    }
                    .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.mergeButton, padding: Theme.Space.x16, text: Theme.Text.bodyBold))
                    .disabled(pull.autoMerge || session.isMerging)
                    Button("View on GitHub", action: session.openPullRequest)
                        .buttonStyle(BoardPillStyle(height: Theme.Size.mergeButton, padding: Theme.Space.x14, text: Theme.Text.body))
                    if session.isMerging { ProgressView().controlSize(.small) }
                }
                if let status {
                    Text(pending ? "GitHub is still running \(status.pending.count) of \(status.checks.count) checks. Mel merges as soon as they pass, even if you close this window."
                         : status.checks.isEmpty ? "Merge squashes the \(tasks.count) parts into one commit on main." : "GitHub’s \(status.checks.count) checks passed. Merge squashes the \(tasks.count) parts into one commit on main.")
                        .textStyle(Theme.Text.callout)
                        .foregroundStyle(Theme.Colors.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let error = session.problems[.merge] { problem(error) }
            }
            .padding(.vertical, Theme.Space.x16)
            .padding(.horizontal, Theme.Space.x18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(Theme.Colors.background, .mergeCard, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
            .accessibilityElement(children: .contain)
        }
    }

    // MARK: Mel's column

    var laterStories: [Story] { session.stories.filter { !$0.isFirst } }

    /// V2-38 → V2-34: write down how the app works now before merging.
    @ViewBuilder
    var beforeMerge: some View {
        let changes = session.projectSpecChanges
        if !merged, session.projectFeature == nil, spec.projectSpec != .updated, !changes.isEmpty {
            let added = changes.count { $0.kind == .added }, changed = changes.count - added
            VStack(alignment: .leading, spacing: Theme.Space.x12) {
                Text("Before you merge").textStyle(Theme.Text.sectionTitle)
                Text("Write down how the app works now, so the next idea starts from the truth.")
                    .textStyle(Theme.Text.calloutLoose)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.Space.x6) {
                    if changed > 0 { ruleChip("\(changed) \(changed == 1 ? "rule changes" : "rules change")", fill: Theme.Colors.changedFill, text: Theme.Colors.likely) }
                    if added > 0 { ruleChip("\(added) \(added == 1 ? "rule" : "rules") added", fill: Theme.Colors.successBadgeFill, text: Theme.Colors.successLabel) }
                }
                Button("Review the changes") {
                    if spec.projectSpec == .later { session.projectSpecLater(false) }
                    reviewsProjectSpec = true
                }
                .buttonStyle(BoardPillStyle(height: Theme.Size.buildPill))
            }
            .padding(Theme.Space.x16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(Theme.Colors.background, .asideCard, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
        }
    }

    private func ruleChip(_ label: String, fill: Color, text: Color) -> some View {
        Text(label)
            .textStyle(Theme.Text.caption)
            .foregroundStyle(text)
            .padding(.horizontal, Theme.Space.x9)
            .frame(height: Theme.Size.choiceTag)
            .background(fill, in: Capsule())
    }

    @ViewBuilder
    var laterCard: some View {
        let later = laterStories
        if !later.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.x6) {
                Text("Later").textStyle(Theme.Text.calloutBold).foregroundStyle(Theme.Colors.secondaryLabel).accessibilityAddTraits(.isHeader)
                Text(later.map(\.title).joined(separator: ", ") + (later.count == 1 ? " waits" : " wait") + " for the next plan.")
                    .textStyle(Theme.Text.calloutLoose)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Plan \(later.count == 1 ? "it" : "them")") { session.reopenPlan() }.buttonStyle(DesignLinkStyle())
            }
        }
    }
}
