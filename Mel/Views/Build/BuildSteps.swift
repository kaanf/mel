import SwiftUI
import MelSpec

/// V2-36's center: what the app can do so far, the steps as a timeline, and the parts of the open step.
/// Only the part being built, paused, stopped or failed is a large card; the others are rows.
extension BuildView {
    // MARK: Progress

    /// "4 of 9 things work": the plan's criteria whose part is done. A plan without criteria counts parts.
    var hero: some View {
        let (all, working) = spec.criteria(of: tasks)
        let counted = !all.isEmpty
        let total = counted ? all.count : tasks.count
        let works = counted ? working.count : spec.doneCount(tasks)
        let noun = counted ? (total == 1 ? "thing works" : "things work") : (total == 1 ? "part done" : "parts done")
        return VStack(alignment: .leading, spacing: Theme.Space.x10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x10) { heroTitle(works, total, noun); heroSub(working) }
                VStack(alignment: .leading, spacing: Theme.Space.x2) { heroTitle(works, total, noun); heroSub(working) }
            }
            HStack(spacing: Theme.Space.x4) {
                if counted {
                    ForEach(all, id: \.self) { id in segment(working.contains(id) ? .done : partState(covering: id)) }
                } else {
                    ForEach(tasks) { task in segment(spec.runs?[task.number]?.state == .done ? .done : partState(task)) }
                }
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func heroTitle(_ works: Int, _ total: Int, _ noun: String) -> some View {
        Text("\(works) of \(total) \(noun)").textStyle(Theme.Text.buildHero).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func heroSub(_ working: Set<String>) -> some View {
        let text: String = {
            if allDone { return "Every check in the plan passed." }
            if let task = current {
                let more = task.covers.filter { !working.contains($0) }.count
                return more > 0 ? "\(task.title.capitalizedFirst) adds \(more) more when its check passes." : "Building \(task.title.capitalizedFirst)."
            }
            return session.nextTask.map { "Next: \($0.title.capitalizedFirst)." } ?? ""
        }()
        if !text.isEmpty { Text(text).textStyle(Theme.Text.body).foregroundStyle(Theme.Colors.secondaryLabel) }
    }

    /// The part being built or checked now.
    private var current: SpecTask? {
        let number = session.runningTask ?? session.checking.first
        return number.flatMap { n in tasks.first { $0.number == n } }
    }

    private enum Mark { case done, now, paused, stopped, next, waiting }

    /// A part's mark on the bar, dots and rows, done aside.
    private func partState(_ task: SpecTask) -> Mark {
        if task.number == current?.number { return session.asks.isEmpty ? .now : .paused }
        switch session.status(of: task) {
        case .done: return .done
        case .asking: return .paused
        case .stopped, .failed: return .stopped
        case .running: return .stopped
        case .ready: return .next
        case .waiting: return .waiting
        }
    }

    private func partState(covering id: String) -> Mark {
        let marks = tasks.filter { $0.covers.contains(id) }.map(partState)
        return marks.first { $0 != .next && $0 != .waiting && $0 != .done } ?? .waiting
    }

    private func segment(_ mark: Mark) -> some View {
        RoundedRectangle(cornerRadius: Theme.Size.segment / 2)
            .fill(color(of: mark, idle: Theme.Colors.separatorLight))
            .frame(height: Theme.Size.segment)
            .pulsing(mark == .now)
    }

    private func color(of mark: Mark, idle: Color) -> Color {
        switch mark {
        case .done: Theme.Colors.success
        case .now, .paused: Theme.Colors.accent
        case .stopped: Theme.Colors.stopped
        case .next, .waiting: idle
        }
    }

    // MARK: Steps

    private enum StepState { case done, now, locked }

    /// The steps as a timeline: done and locked steps one line, the open one a tray of its parts.
    var timeline: some View {
        let steps = session.steps
        let open = steps.firstIndex { !spec.isDone($0) }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                let state: StepState = index == open ? .now : open.map { index > $0 } == true ? .locked : .done
                stepItem(step, index: index, state: state, last: index == steps.count - 1)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Steps of the first version")
    }

    private func stepItem(_ step: BuildStep, index: Int, state: StepState, last: Bool) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.x14) {
            VStack(spacing: Theme.Space.x4) {
                node(index: index, state: state)
                RoundedRectangle(cornerRadius: Theme.Size.rail / 2)
                    .fill(last ? .clear : state == .done ? Theme.Colors.railDone : Theme.Colors.railLine)
                    .frame(width: Theme.Size.rail)
                    .frame(minHeight: Theme.Space.x12, maxHeight: .infinity)
                    .padding(.bottom, Theme.Space.x4)
            }
            .frame(width: Theme.Size.stepNode)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.x10) {
                HStack(spacing: Theme.Space.x10) {
                    VStack(alignment: .leading, spacing: Theme.Space.x1) {
                        Text("Step \(index + 1)" + (step.tasks.first?.phase.isEmpty == false ? " · \(step.tasks[0].phase)" : ""))
                            .textStyle(Theme.Text.boardTitle)
                            .foregroundStyle(state == .locked ? Theme.Colors.secondaryLabel : Theme.Colors.label)
                            .accessibilityAddTraits(.isHeader)
                        Text(stepMeta(step, index: index, state: state)).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: Theme.Space.x4) {
                        ForEach(step.tasks) { task in dot(partState(task)) }
                    }
                    .accessibilityHidden(true)
                }
                .frame(minHeight: Theme.Size.stepNode)
                // A step done by the part just reported stays open until the next part starts.
                if state == .now || justReported.map({ number in step.tasks.contains { $0.number == number } }) == true {
                    VStack(spacing: Theme.Space.x6) {
                        ForEach(step.tasks) { part($0) }
                    }
                    .padding(Theme.Space.x6)
                    .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.tray))
                } else {
                    Text(stepSummary(step, state: state))
                        .textStyle(Theme.Text.body)
                        .foregroundStyle(state == .done ? Theme.Colors.bodyLabel : Theme.Colors.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.bottom, Theme.Space.x22)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func node(index: Int, state: StepState) -> some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(Theme.Colors.success)
                DesignIcon(glyph: .check, size: Theme.Size.doneCheck, weight: 2.2).foregroundStyle(Theme.Colors.onAccent)
            case .now:
                Circle().fill(Theme.Colors.background)
                Circle().strokeBorder(Theme.Colors.accent, lineWidth: 2)
                Text("\(index + 1)").textStyle(Theme.Text.calloutHeavy).foregroundStyle(Theme.Colors.accent)
            case .locked:
                Circle().fill(Theme.Colors.background)
                Circle().strokeBorder(Theme.Colors.radioRing, lineWidth: 1.5)
                Text("\(index + 1)").textStyle(Theme.Text.calloutHeavy).foregroundStyle(Theme.Colors.secondaryLabel)
            }
        }
        .frame(width: Theme.Size.stepNode, height: Theme.Size.stepNode)
        .pulsing(state == .now && session.runningTask != nil && session.asks.isEmpty)
    }

    private func dot(_ mark: Mark) -> some View {
        Group {
            switch mark {
            case .next: Circle().strokeBorder(Theme.Colors.accent, lineWidth: 1.5)
            case .waiting: Circle().strokeBorder(Theme.Colors.radioRing, lineWidth: 1.5)
            default: Circle().fill(color(of: mark, idle: .clear))
            }
        }
        .frame(width: Theme.Size.statusDot, height: Theme.Size.statusDot)
        .pulsing(mark == .now)
    }

    private func stepMeta(_ step: BuildStep, index: Int, state: StepState) -> String {
        let count = step.tasks.count
        let parts = "\(count) \(count == 1 ? "part" : "parts")" + (step.kind == .inOrder ? ", one after the other" : "")
        switch state {
        case .done:
            let at = step.tasks.compactMap { spec.runs?[$0.number]?.at }.max()
            return parts + (at.map { " · done " + $0.formatted(date: .omitted, time: .shortened) } ?? "")
        case .now: return parts + " · \(spec.doneCount(step.tasks)) of \(count) done"
        case .locked: return parts + " · opens when step \(index) is done"
        }
    }

    /// A done step: what works now, from its reports. A locked one: its parts.
    private func stepSummary(_ step: BuildStep, state: StepState) -> String {
        let works = step.tasks.compactMap { spec.runs?[$0.number]?.report?.works.first }
        if state == .done, !works.isEmpty { return works.joined(separator: " ") }
        return step.tasks.map(\.title.capitalizedFirst).joined(separator: " · ")
    }

    // MARK: Parts

    @ViewBuilder
    private func part(_ task: SpecTask) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
            if task.number == current?.number {
                if session.asks.isEmpty { runningCard(task) } else { pausedCard(task, allow: true) }
            } else {
                switch session.status(of: task) {
                case .asking: pausedCard(task, allow: false)
                case .stopped: stoppedCard(task)
                case .failed(let output): failedCard(task, output: output)
                case .running:
                    if let report = spec.runs?[task.number]?.report { noCommitCard(task, report: report) } else { row(task, .unfinished) }
                case .done(let run):
                    if let report = run.report, task.number == justReported {
                        reportCard(task, run: run, report: report, just: true)
                    } else {
                        row(task, .done(run))
                        if let report = run.report, shownReports.contains(task.number) {
                            reportCard(task, run: run, report: report, just: false).transition(.drop)
                        }
                    }
                case .ready: row(task, .next)
                case .waiting(let reason): row(task, .waiting(reason))
                }
            }
            if let error = session.problems[.task(task.number)] { problem(error) }
        }
    }

    private enum RowKind {
        case done(TaskRun), next, waiting(String), unfinished
        var isWaiting: Bool { if case .waiting = self { true } else { false } }
    }

    private func row(_ task: SpecTask, _ kind: RowKind) -> some View {
        let (line, white, button): (String, Bool, String?) = switch kind {
        case .done(let run): (doneText(run), false, nil)
        case .next: (nextLine(task), true, "Build it")
        case .waiting(let reason): (reason, false, nil)
        case .unfinished: ("Not finished. Build it again starts it fresh.", true, "Build it again")
        }
        let blocked = session.isRunning || session.runningTask != nil || asking != nil || session.blockedRun != nil
        return HStack(spacing: Theme.Space.x12) {
            rowIcon(kind)
            VStack(alignment: .leading, spacing: Theme.Space.x1) {
                Text(task.title.capitalizedFirst)
                    .textStyle(Theme.Text.storyTitle)
                    .foregroundStyle(kind.isWaiting ? Theme.Colors.bodyLabel : Theme.Colors.label)
                    .fixedSize(horizontal: false, vertical: true)
                Text(line).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.secondaryLabel).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let button {
                Button { Task { await session.run(task) } } label: {
                    Text(button)
                        .textStyle(Theme.Text.calloutBold)
                        .foregroundStyle(blocked ? Theme.Colors.secondaryLabel : Theme.Colors.onAccent)
                        .padding(.horizontal, Theme.Space.x14)
                        .frame(height: Theme.Size.buildPill)
                        .background(blocked ? Theme.Colors.chipFill : Theme.Colors.accent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(blocked)
                .help("Claude Code builds it here on \(session.branch), then Mel runs its check")
            }
            if case .done(let run) = kind {
                if run.report != nil {
                    Button(shownReports.contains(task.number) ? "Hide report" : "See report") { toggle(&shownReports, task.number) }
                        .buttonStyle(DesignLinkStyle())
                }
                Button("Reopen") { session.reopen(task) }.buttonStyle(DesignLinkStyle())
            }
        }
        .padding(.vertical, Theme.Space.x8)
        .padding(.horizontal, Theme.Space.x12)
        .frame(minHeight: Theme.Size.partRow)
        .surface(white ? Theme.Colors.background : .clear, white ? .nextRow : .init(), in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
        .accessibilityElement(children: .contain)
    }

    private func rowIcon(_ kind: RowKind) -> some View {
        ZStack {
            switch kind {
            case .done:
                Circle().fill(Theme.Colors.success)
                DesignIcon(glyph: .check, size: Theme.Size.removeIcon, weight: 2.4).foregroundStyle(Theme.Colors.onAccent)
            case .next, .unfinished: Circle().strokeBorder(Theme.Colors.accent, lineWidth: 2)
            case .waiting: Circle().strokeBorder(Theme.Colors.radioRing, lineWidth: 1.5)
            }
        }
        .frame(width: Theme.Size.partIcon, height: Theme.Size.partIcon)
        .accessibilityHidden(true)
    }

    private func nextLine(_ task: SpecTask) -> String {
        if let number = session.runningTask, number != task.number { return "Next in this step. Mel builds one part at a time." }
        if let (other, _) = asking { return "Starts after \(other.title.capitalizedFirst), which waits for your answer." }
        if session.blockedRun != nil { return "Waiting for your changes above." }
        return criteriaLine(task)
    }

    private func doneText(_ run: TaskRun) -> String {
        let at = run.at.map { " " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
        let pushed = run.pushed == true ? " · pushed" : ""
        return (run.byHand ? "Done\(at) · the plan has no check for it" : "Done\(at) · check passed") + pushed
    }

    // MARK: The large cards

    /// The part building now: its 4 steps, what it does, and its checks (V2-36).
    private func runningCard(_ task: SpecTask) -> some View {
        let checking = session.checking.contains(task.number)
        let steps = session.activity
        let checks = ["sh " + task.checkScript(slug: spec.folder.lastPathComponent), task.verify].filter { !$0.isEmpty }
        let phase = checking ? .check : BuildPhase.current(steps.map(\.text), checks: checks)
        return VStack(alignment: .leading, spacing: Theme.Space.x16) {
            HStack(alignment: .top, spacing: Theme.Space.x12) {
                VStack(alignment: .leading, spacing: Theme.Space.x2) {
                    Text(checking ? "Checking on your Mac" : "Building now").textStyle(Theme.Text.captionBold).foregroundStyle(Theme.Colors.likely)
                    Text(task.title.capitalizedFirst).textStyle(Theme.Text.partTitle).fixedSize(horizontal: false, vertical: true)
                    Text(criteriaLine(task)).textStyle(Theme.Text.body).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let start = steps.first?.at {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(elapsed(from: start, to: context.date)).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel).monospacedDigit()
                    }
                }
            }
            // Side by side while both columns get their basis, as the drawing's flex-wrap.
            let wide = runningWidth >= Theme.Size.partMain + Theme.Size.partChecks + Theme.Space.x20
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Space.x20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.x20))
            // Each column gets its basis and half the rest. Caps, not fixed widths: a width taken from
            // `runningWidth` would raise the window's minimum as the window grows, until it no longer
            // fits the screen or full screen.
            let extra = (runningWidth - Theme.Size.partMain - Theme.Size.partChecks - Theme.Space.x20) / 2
            layout {
                runningMain(task, phase: phase, checking: checking, checks: checks)
                    .frame(minWidth: 0, maxWidth: wide ? Theme.Size.partMain + extra : nil)
                partChecks(task, phase: phase).frame(minWidth: 0, maxWidth: wide ? Theme.Size.partChecks + extra : nil)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { runningWidth = $0 }
        }
        .padding(Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .partCard, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(checking ? "Checking now" : "Building now")
    }

    private func runningMain(_ task: SpecTask, phase: BuildPhase, checking: Bool, checks: [String]) -> some View {
        let steps = session.activity
        let files = Set(steps.compactMap { line -> String? in
            for verb in ["write ", "edit "] where line.text.hasPrefix(verb) { return String(line.text.dropFirst(verb.count)) }
            return nil
        }).count
        // When each phase began: the first step that reached it.
        let began = { (p: BuildPhase) in steps.first { (BuildPhase.of(step: $0.text, checks: checks) ?? .read) >= p }?.at }
        // V2-43: a task with Done when test items gets its tests first, as a step before the four.
        let tested = !task.testItems.isEmpty
        let testing = session.testingTask == task.number
        // "Claude · 0:52": the step's column is narrow.
        let writer = session.testWriter.components(separatedBy: " ").first ?? session.testWriter
        let testsWhen = session.testSpans[task.number].map { writer + " · " + elapsed(from: $0.lowerBound, to: $0.upperBound) } ?? writer
        let bars: [(label: String, state: Int, when: String)] = (tested ? [("Tests", testing ? 1 : 0, testsWhen)] : [])
            + BuildPhase.allCases.map { p in
                let state = testing ? 2 : p < phase ? 0 : p == phase ? 1 : 2
                return (p.label, state, testing ? " " : phaseWhen(p, state: state, files: files, began: began, checking: checking))
            }
        return VStack(alignment: .leading, spacing: Theme.Space.x14) {
            HStack(alignment: .top, spacing: Theme.Space.x6) {
                ForEach(bars, id: \.label) { bar in
                    VStack(alignment: .leading, spacing: Theme.Space.x6) {
                        Capsule()
                            .fill(bar.state == 0 ? Theme.Colors.success : bar.state == 1 ? Theme.Colors.accent : Theme.Colors.separatorLight)
                            .frame(height: Theme.Size.phaseBar)
                            .pulsing(bar.state == 1)
                        Text(bar.label)
                            .textStyle(bar.state == 1 ? Theme.Text.calloutBold : Theme.Text.callout)
                            .foregroundStyle(bar.state == 2 ? Theme.Colors.secondaryLabel : Theme.Colors.label)
                        Text(bar.when)
                            .textStyle(Theme.Text.caption)
                            .foregroundStyle(Theme.Colors.secondaryLabel)
                            .lineLimit(1)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(testing ? "Writing the tests" : "Step \(phase.rawValue + 1) of 4: \(phase.label)")
            if tested, !testing, spec.tests?[task.number] != nil {
                let count = task.testItems.count
                HStack(spacing: Theme.Space.x8) {
                    DesignIcon(glyph: .lock, size: Theme.Size.lockIcon).foregroundStyle(Theme.Colors.bodyLabel).accessibilityHidden(true)
                    Text("\(session.testWriter) wrote \(count) \(count == 1 ? "test" : "tests") from what this part must do. They are locked: the part can’t change them to pass.")
                        .textStyle(Theme.Text.callout)
                        .foregroundStyle(Theme.Colors.bodyLabel)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, Theme.Space.x8)
                .padding(.horizontal, Theme.Space.x12)
                .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
                .accessibilityElement(children: .combine)
            }
            HStack(alignment: .top, spacing: Theme.Space.x10) {
                Circle().fill(Theme.Colors.accent).frame(width: Theme.Size.statusDot, height: Theme.Size.statusDot).padding(.top, Theme.Space.x5).pulsing()
                VStack(alignment: .leading, spacing: Theme.Space.x2) {
                    let status = checking || testing ? nil : session.buildStatus
                    Text(testing ? "Writing the tests" : status?.title ?? steps.last.map { plain($0.text, verify: task.verify) } ?? "Starting Claude Code").textStyle(Theme.Text.bodyBold).lineLimit(2)
                    Text(testing ? "\(session.testWriter) writes a test for each Done when item. They fail until the part is built." : status.map(\.line).flatMap { $0.isEmpty ? nil : $0 } ?? phaseSentence(phase, checking: checking)).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Theme.Space.x12)
            .padding(.horizontal, Theme.Space.x14)
            .background(Theme.Colors.accentTint, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
            HStack(spacing: Theme.Space.x8) {
                Text("You can leave this screen. Mel lets you know if it needs you.")
                    .textStyle(Theme.Text.callout)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(shownDetails.contains(task.number) ? "Hide details" : "Details") { toggle(&shownDetails, task.number) }
                    .buttonStyle(DesignLinkStyle())
                if !checking {
                    Button("Stop") { Task { await session.stop() } }
                        .buttonStyle(BoardPillStyle())
                        .help("Stops Claude Code. Its changes stay, not saved: keep them or undo them.")
                }
            }
            if shownDetails.contains(task.number) {
                Text((steps.map { plain($0.text, verify: task.verify) } + ["\(files) \(files == 1 ? "file" : "files")" + ((spec.runs?[task.number]?.tokens).map { " · \(TokenStep.text($0)) tokens" } ?? "")]).joined(separator: "\n"))
                    .textStyle(Theme.Text.codeCaptionList)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Theme.Space.x10)
                    .padding(.horizontal, Theme.Space.x12)
                    .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
                    .transition(.drop)
            }
        }
    }

    private func phaseWhen(_ p: BuildPhase, state: Int, files: Int, began: (BuildPhase) -> Date?, checking: Bool) -> String {
        if state == 0, let start = session.activity.first?.at, let next = BuildPhase(rawValue: p.rawValue + 1), let end = began(next) {
            return elapsed(from: start, to: end)
        }
        guard state == 1 else { return " " }
        switch p {
        case .write: return "\(files) \(files == 1 ? "file" : "files")"
        case .check: return checking ? "On your Mac" : "Its check"
        default: return " "
        }
    }

    private func phaseSentence(_ phase: BuildPhase, checking: Bool) -> String {
        switch phase {
        case .read: "Claude Code reads the parts of the plan this part needs."
        case .write: "It writes the code and its tests in this part’s folders."
        case .check: checking ? "Mel runs the part’s check on your Mac. No tokens." : "It runs the part’s check."
        case .save: "The check passed. It saves the part to the project."
        }
    }

    /// The criteria this part makes work, as its checks.
    @ViewBuilder
    private func partChecks(_ task: SpecTask, phase: BuildPhase) -> some View {
        let state: CheckMark = phase >= .check && session.testingTask != task.number ? .now : .waiting
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
            // V2-43: the Done when items by id; a try item waits for the user.
            Text(task.items.isEmpty ? "Checks for this part" : "Done when").textStyle(Theme.Text.calloutBold).foregroundStyle(Theme.Colors.bodyLabel)
            if !task.items.isEmpty {
                ForEach(task.testItems, id: \.id) { item in checkRow("\(item.id) · \(item.text)", state: state) }
                ForEach(task.tryItems, id: \.id) { item in checkRow("\(item.id) · \(item.text)", state: .yours) }
            } else {
                if task.covers.isEmpty {
                    checkRow(task.verify.isEmpty ? "The plan has no check for it" : "The part’s check passes", state: task.verify.isEmpty ? .waiting : state)
                }
                ForEach(task.covers, id: \.self) { id in checkRow(session.criteria[id] ?? id, state: state) }
            }
        }
        .padding(Theme.Space.x14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    private enum CheckMark { case now, waiting, yours }

    private func checkRow(_ text: String, state: CheckMark) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.x10) {
            Group {
                if state == .yours {
                    Circle().strokeBorder(Theme.Colors.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                } else {
                    Circle().strokeBorder(state == .now ? Theme.Colors.accent : Theme.Colors.radioRing, lineWidth: state == .now ? 2 : 1.5)
                }
            }
            .frame(width: Theme.Size.partIcon, height: Theme.Size.partIcon)
            .pulsing(state == .now)
            VStack(alignment: .leading, spacing: Theme.Space.x1) {
                Text(text).textStyle(Theme.Text.calloutLoose).foregroundStyle(state == .now ? Theme.Colors.label : state == .yours ? Theme.Colors.bodyLabel : Theme.Colors.secondaryLabel).fixedSize(horizontal: false, vertical: true)
                Text(state == .now ? "Checking now" : state == .yours ? "You try this one when the part is done" : "Waiting").textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// V2-18, V2-39: the part waits for an answer or an Allow in Mel's column.
    private func pausedCard(_ task: SpecTask, allow: Bool) -> some View {
        let checks = ["sh " + task.checkScript(slug: spec.folder.lastPathComponent), task.verify].filter { !$0.isEmpty }
        let phase = BuildPhase.current(session.activity.map(\.text), checks: checks)
        return VStack(alignment: .leading, spacing: Theme.Space.x12) {
            cardHead("Needs you", color: Theme.Colors.likely, task: task)
            HStack(alignment: .top, spacing: Theme.Space.x10) {
                Circle().fill(Theme.Colors.accent).frame(width: Theme.Size.statusDot, height: Theme.Size.statusDot).padding(.top, Theme.Space.x5)
                Text(allow ? "Claude Code wants something outside this part’s rules. Allow or deny it on the right and this part goes on."
                     : "Paused on a question that changes what users see. Answer it on the right and this part goes on where it stopped.")
                    .textStyle(Theme.Text.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Theme.Space.x12)
            .padding(.horizontal, Theme.Space.x14)
            .background(Theme.Colors.accentTint, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            Text(allow ? "\(phase.rawValue) of 4 steps done · Claude Code waits for you" : "\(phase.rawValue) of 4 steps done · nothing is lost while it waits")
                .textStyle(Theme.Text.callout)
                .foregroundStyle(Theme.Colors.secondaryLabel)
        }
        .padding(Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .partPaused, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    /// V2-21: stopped with its changes not saved: keep them or undo them.
    private func stoppedCard(_ task: SpecTask) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            cardHead("Stopped", color: Theme.Colors.stoppedText, task: task, line: "Its changes aren’t saved to the project yet.")
            HStack(alignment: .top, spacing: Theme.Space.x10) {
                choice("Keep them", "Build it again goes on from where it stopped.", chosen: true) { Task { await session.run(task) } }
                choice("Undo them", "The files go back to how they were before this part.", chosen: false) { Task { await session.undoStopped(task) } }
            }
            .fixedSize(horizontal: false, vertical: true)
            .disabled(session.isRunning)
        }
        .padding(Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .partStopped, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    private func choice(_ title: String, _ line: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Theme.Space.x4) {
                Text(title).textStyle(Theme.Text.bodyBold)
                Text(line).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Theme.Space.x12)
            .padding(.horizontal, Theme.Space.x14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .surface(Theme.Colors.fill, chosen ? .keepChoice : .otherChoice, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
        .buttonStyle(.plain)
    }

    /// V2-40: the check failed after the run; the same run goes on with its output.
    private func failedCard(_ task: SpecTask, output: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x14) {
            cardHead("A check failed", color: Theme.Colors.stoppedText, task: task, line: "Claude Code finished, but the part’s check didn’t pass on your Mac.")
            if !output.isEmpty { codeBox(output) }
            HStack(spacing: Theme.Space.x8) {
                Button("Let Claude Code fix it") { Task { await session.run(task) } }
                    .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.buildPill, padding: Theme.Space.x14))
                    .disabled(session.isRunning)
                tellLink(task)
            }
            Text("The fix goes on in the same run with this output, then the check runs again.")
                .textStyle(Theme.Text.captionLoose)
                .foregroundStyle(Theme.Colors.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            if session.uncommitted.contains(task.number) { uncommittedNote(task) }
        }
        .padding(Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .partStopped, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    /// A run that ended with its report but no commit: usually the plan didn't fit (a folder it needed
    /// isn't in `Changes`). The report's reason, not "No commit", is what the user needs.
    private func noCommitCard(_ task: SpecTask, report: BuildReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            cardHead("Not saved", color: Theme.Colors.stoppedText, task: task, line: "The run ended without saving the part to the project.")
            ForEach(report.notDone, id: \.self) { Text($0).textStyle(Theme.Text.body).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true) }
            ForEach(report.refused, id: \.self) { Text("Not allowed: " + $0).textStyle(Theme.Text.captionLoose).foregroundStyle(Theme.Colors.secondaryLabel).fixedSize(horizontal: false, vertical: true) }
            Text("If the plan didn’t fit, tell Mel what to change, then build it again.")
                .textStyle(Theme.Text.calloutLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Space.x8) {
                Button("Build it again") { Task { await session.run(task) } }
                    .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.buildPill, padding: Theme.Space.x14))
                    .disabled(session.isRunning || session.tellingTask == task.number)
                tellLink(task)
            }
            if session.uncommitted.contains(task.number) { uncommittedNote(task) }
        }
        .padding(Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .partStopped, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    private func cardHead(_ label: String, color: Color, task: SpecTask, line: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x2) {
            Text(label).textStyle(Theme.Text.captionBold).foregroundStyle(color)
            Text(task.title.capitalizedFirst).textStyle(Theme.Text.partTitle).fixedSize(horizontal: false, vertical: true)
            if let line { Text(line).textStyle(Theme.Text.body).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func codeBox(_ text: String) -> some View {
        Text(text)
            .textStyle(Theme.Text.codeCaptionList)
            .foregroundStyle(Theme.Colors.bodyLabel)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Space.x10)
            .padding(.horizontal, Theme.Space.x12)
            .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
    }

    private func uncommittedNote(_ task: SpecTask) -> some View {
        Text("No commit for this part yet: the run didn’t commit with “\(task.trailer(slug: spec.folder.lastPathComponent))”. Build it again.")
            .textStyle(Theme.Text.captionLoose)
            .foregroundStyle(Theme.Colors.cautionText)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Your changes first (V2-20)

    /// Mel won't start a part over changes it didn't make.
    func blockedBanner(_ blocked: SpecSession.BlockedRun) -> some View {
        let count = blocked.files.count
        let title = tasks.first { $0.number == blocked.task }?.title.capitalizedFirst ?? "the next part"
        return VStack(alignment: .leading, spacing: Theme.Space.x10) {
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                Text("You have changes Mel didn’t make").textStyle(Theme.Text.boardTitle).foregroundStyle(Theme.Colors.buildAlertTitle)
                Text("\(count) \(count == 1 ? "file" : "files") changed outside Mel and aren’t saved to the project. Mel saves each part on its own, so it won’t start \(title) on top of them.")
                    .textStyle(Theme.Text.body)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.Space.x8) {
                Button("Save them, then build") { Task { await session.clearBlockedRun(commit: true) } }
                    .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.buildPill, padding: Theme.Space.x14))
                Button("Put them aside, then build") { Task { await session.clearBlockedRun(commit: false) } }
                    .buttonStyle(BoardPillStyle(height: Theme.Size.buildPill, padding: Theme.Space.x14))
                    .help("A git stash you can get back with git stash pop")
                Button("Cancel", action: session.cancelBlockedRun).buttonStyle(DesignLinkStyle())
                Spacer(minLength: 0)
                Button(showsBlockedFiles ? "Hide the files" : "Show the \(count == 1 ? "file" : "\(count) files")") { showsBlockedFiles.toggle() }
                    .buttonStyle(DesignLinkStyle())
            }
            if showsBlockedFiles { codeBox(blocked.files.joined(separator: "\n")).transition(.drop) }
        }
        .padding(.vertical, Theme.Space.x16)
        .padding(.horizontal, Theme.Space.x18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.buildAlertFill, .banner, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .accessibilityElement(children: .contain)
    }

    // MARK: Helpers

    /// "write src/a.swift" → "Wrote src/a.swift"; the part's own check reads "Ran the check".
    func plain(_ step: String, verify: String) -> String {
        let (verb, rest) = step.firstIndex(of: " ").map { (String(step[..<$0]), String(step[step.index(after: $0)...])) } ?? (step, "")
        switch verb {
        case "read": return "Read \(rest)"
        case "write": return "Wrote \(rest)"
        case "edit": return "Changed \(rest)"
        case "list", "search": return "Looked through the code"
        case "run": return rest == verify || rest.hasPrefix("sh specs/") ? "Ran the check" : rest.hasPrefix("git commit") ? "Saved to the project" : rest.hasPrefix("git add") ? "Staged the changes" : "Ran \(rest)"
        default: return step.capitalizedFirst
        }
    }

    private func elapsed(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

extension View {
    /// V2-36's `mel-pulse`: opacity 1 → 0.35 → 1 over 1.6 s while `on`; still with Reduce Motion.
    func pulsing(_ on: Bool = true) -> some View { modifier(Pulse(on: on)) }
}

private struct Pulse: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if on, !reduceMotion {
            content.phaseAnimator([false, true]) { view, dim in view.opacity(dim ? 0.35 : 1) } animation: { _ in .easeInOut(duration: 0.8) }
        } else {
            content
        }
    }
}
