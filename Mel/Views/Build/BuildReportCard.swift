import SwiftUI
import MelSpec

/// V2-37: what a part made work, the choices Mel made for it, what isn't done yet, and one saved line.
/// Commit facts sit under Details. A chip other than the chosen one fills the choice card over Tell Mel.
extension BuildView {
    /// The part whose report is the large card: the last one done while Mel waits for the next.
    var justReported: Int? {
        // One large card at a time: a part paused, stopped or failed is that card.
        guard session.runningTask == nil, session.asks.isEmpty, !allDone, session.blockedRun == nil,
              !tasks.contains(where: { switch session.status(of: $0) { case .asking, .stopped, .failed: true; default: false } }) else { return nil }
        return tasks.filter { spec.runs?[$0.number]?.state == .done && spec.runs?[$0.number]?.report != nil }
            .max { (spec.runs?[$0.number]?.at ?? .distantPast) < (spec.runs?[$1.number]?.at ?? .distantPast) }?.number
    }

    func reportCard(_ task: SpecTask, run: TaskRun, report: BuildReport, just: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x18) {
            HStack(alignment: .top, spacing: Theme.Space.x12) {
                VStack(alignment: .leading, spacing: Theme.Space.x2) {
                    Text(just ? "Just finished" : "Report").textStyle(Theme.Text.captionBold).foregroundStyle(Theme.Colors.successLabel)
                    Text(task.title.capitalizedFirst).textStyle(Theme.Text.reportTitle).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let at = run.at {
                    Text(at.formatted(date: .omitted, time: .shortened)).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel)
                }
            }
            if !report.works.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.x8) {
                    reportHeading("Works now · " + (run.byHand ? "no check in the plan" : "its check passed"))
                    ForEach(Array(report.works.enumerated()), id: \.offset) { index, work in
                        workCard(work, id: report.id(of: index), checked: !run.byHand)
                    }
                }
            }
            if !report.decisions.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.x10) {
                    reportHeading("Chosen for you · \(report.decisions.count)")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.x12, alignment: .top), GridItem(.flexible(), spacing: Theme.Space.x12, alignment: .top)],
                              alignment: .leading, spacing: Theme.Space.x12) {
                        ForEach(report.decisions, id: \.self) { choiceBox($0, task: task) }
                    }
                }
            }
            ForEach(report.notDone, id: \.self) { line in
                HStack(alignment: .top, spacing: Theme.Space.x10) {
                    Image(systemName: "clock").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.Colors.secondaryLabel).padding(.top, Theme.Space.x2)
                    Text("Not yet: " + line).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, Theme.Space.x10)
                .padding(.horizontal, Theme.Space.x12)
                .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
            }
            VStack(alignment: .leading, spacing: Theme.Space.x10) {
                HStack(spacing: Theme.Space.x8) {
                    DesignIcon(glyph: .checkCircle, size: Theme.Size.removeIcon).foregroundStyle(Theme.Colors.successLabel)
                    Text((run.byHand ? "Saved to the project" : "Its check passed · saved to the project") + (run.pushed == true ? " · pushed" : ""))
                        .textStyle(Theme.Text.callout)
                        .foregroundStyle(Theme.Colors.bodyLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Reopen") { session.reopen(task) }.buttonStyle(DesignLinkStyle())
                    Button(shownDetails.contains(task.number) ? "Hide details" : "Details") { toggle(&shownDetails, task.number) }.buttonStyle(DesignLinkStyle())
                }
                if shownDetails.contains(task.number) { reportDetails(task, run: run, report: report).transition(.drop) }
            }
            .padding(.top, Theme.Space.x12)
            .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.separatorLight).frame(height: 0.5) }
        }
        .padding(Theme.Space.x20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .partCard, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Report: \(task.title)")
    }

    private func reportHeading(_ text: String) -> some View {
        Text(text).textStyle(Theme.Text.calloutBold).foregroundStyle(Theme.Colors.secondaryLabel).accessibilityAddTraits(.isHeader)
    }

    /// A criterion that works now: the run's sentence, the plan's rule with its id, Passed.
    private func workCard(_ text: String, id: String?, checked: Bool) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.x12) {
            DesignIcon(glyph: .check, size: Theme.Size.workIcon / 2, weight: 1.8)
                .foregroundStyle(Theme.Colors.successLabel)
                .frame(width: Theme.Size.workIcon, height: Theme.Size.workIcon)
                .background(Theme.Colors.passedFill, in: RoundedRectangle(cornerRadius: Theme.Radius.workIcon))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.x3) {
                Text(text).textStyle(Theme.Text.storyTitle).fixedSize(horizontal: false, vertical: true)
                if let id {
                    Text((session.criteria[id].map { $0 + " · " } ?? "") + id)
                        .textStyle(Theme.Text.captionLoose)
                        .foregroundStyle(Theme.Colors.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(checked ? "Passed" : "Built")
                .textStyle(Theme.Text.captionBold)
                .foregroundStyle(Theme.Colors.successLabel)
                .padding(.horizontal, Theme.Space.x8)
                .frame(height: Theme.Size.stepBadge)
                .background(Theme.Colors.passedFill, in: Capsule())
        }
        .padding(.vertical, Theme.Space.x12)
        .padding(.horizontal, Theme.Space.x14)
        .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }

    /// One choice Mel made: its options as chips, the chosen one filled.
    private func choiceBox(_ decision: BuildReport.Decision, task: SpecTask) -> some View {
        let choices = decision.choices
        return VStack(alignment: .leading, spacing: Theme.Space.x8) {
            Text(decision.title).textStyle(Theme.Text.bodyBold).fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: Theme.Space.x6) {
                ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                    let chosen = index == 0
                    let pending = pendingChoice == PendingChoice(task: task, decision: decision, choice: choice)
                    Button {
                        pendingChoice = chosen || pending ? nil : PendingChoice(task: task, decision: decision, choice: choice)
                    } label: {
                        Text(chosen ? "✓ " + choice : choice)
                            .textStyle(chosen ? Theme.Text.calloutBold : Theme.Text.callout)
                            .foregroundStyle(chosen ? Theme.Colors.chipSelectedText : pending ? Theme.Colors.likely : Theme.Colors.bodyLabel)
                            .padding(.horizontal, Theme.Space.x12)
                            .frame(height: Theme.Size.choiceChip)
                            .surface(chosen ? Theme.Colors.chipSelected : pending ? Theme.Colors.accentSelectedFill : Theme.Colors.background,
                                     chosen ? .init() : pending ? .choicePending : .choiceOther, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .help(chosen ? "What Mel chose" : "Change to this: Mel changes the spec, then builds only this part again")
                }
            }
            if !decision.why.isEmpty {
                Text(decision.why).textStyle(Theme.Text.captionLoose).foregroundStyle(Theme.Colors.secondaryLabel).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Space.x12)
        .padding(.horizontal, Theme.Space.x14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .otherChoice, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    private func reportDetails(_ task: SpecTask, run: TaskRun, report: BuildReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x10) {
            HStack(alignment: .top, spacing: Theme.Space.x16) {
                detail("Check", task.verify.isEmpty ? "None in the plan" : task.verify, mono: !task.verify.isEmpty)
                detail("Saved on", session.branch, mono: true)
            }
            HStack(alignment: .top, spacing: Theme.Space.x16) {
                detail("Tokens", run.tokens.map { TokenStep.text($0) } ?? "–", mono: false)
                detail("Not allowed", report.refused.isEmpty ? "Nothing" : report.refused.joined(separator: "\n"), mono: !report.refused.isEmpty)
            }
        }
        .padding(.vertical, Theme.Space.x12)
        .padding(.horizontal, Theme.Space.x14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
    }

    private func detail(_ label: String, _ value: String, mono: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x2) {
            Text(label).textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
            Text(value).textStyle(mono ? Theme.Text.codeCaptionLoose : Theme.Text.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Over Tell Mel in Mel's column: the other choice, sent as a change for this part only.
    func choiceCard(_ pending: PendingChoice) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x6) {
            Text(pending.task.title.capitalizedFirst)
                .textStyle(Theme.Text.caption)
                .foregroundStyle(Theme.Colors.likely)
                .padding(.horizontal, Theme.Space.x8)
                .frame(height: Theme.Size.choiceTag)
                .background(Theme.Colors.changedFill, in: RoundedRectangle(cornerRadius: Theme.Radius.code))
            Text("\(pending.decision.title): \(pending.choice) instead of \(pending.decision.choices.first ?? "")")
                .textStyle(Theme.Text.body)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Space.x8) {
                Text("Mel changes the spec, then builds only this part again.")
                    .textStyle(Theme.Text.captionLoose)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Cancel") { pendingChoice = nil }.buttonStyle(DesignLinkStyle())
                Button("Send") {
                    pendingChoice = nil
                    Task { await session.rechoose(pending.task, decision: pending.decision, choice: pending.choice) }
                }
                .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.choiceSend))
                .disabled(session.isRunning)
            }
        }
        .padding(.vertical, Theme.Space.x10)
        .padding(.horizontal, Theme.Space.x12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .choiceCard, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }
}

/// A report chip the user picked instead of Mel's choice, waiting for Send.
struct PendingChoice: Equatable {
    var task: SpecTask
    var decision: BuildReport.Decision
    var choice: String
}
