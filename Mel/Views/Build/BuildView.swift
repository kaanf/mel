import SwiftUI
import MelSpec

/// Build (design/v2 V2-36-Build-Calm): Mel builds the first version part by part. Progress counts the
/// criteria that work; the steps are a timeline whose open step lists its parts, and only the part being
/// built, paused, stopped or failed is large. Technical facts sit under the toolbar's info button.
/// Plan in the steps control goes back to the board (V2-10). Mel's column slides in only when it has something for the user
/// (a question, an Allow, a failed check, the merge); while a part simply builds the center takes the
/// width and Tell Mel sits in the header.
struct BuildView: View {
    let session: SpecSession
    @Environment(\.openSettings) private var openSettings
    @AppStorage("settingsTab") private var settingsTab = SettingsView.Pane.agents
    @AppStorage("showTokens") var showsTokens = true
    /// Done parts whose report is open, and parts whose run details are open.
    @State var shownReports: Set<Int> = []
    @State var shownDetails: Set<Int> = []
    /// Reports whose "not allowed" list is open.
    @State var shownRefused: Set<Int> = []
    /// "Show the files" on "You have changes Mel didn't make".
    @State var showsBlockedFiles = false
    /// The "Something else…" answer to a part's question.
    @State private var otherAnswer = ""
    @State private var answersOther = false
    /// "Tell Mel about this": the task the next request comes from.
    @State var telling: SpecTask?
    /// The Tell Mel panel (V2-24 to V2-27) and whether it shows the last change's review.
    @State var isTelling: Bool
    @State private var reviewsTell = false
    /// Send tasks (V2-35).
    @State private var showsSend = false
    @State private var showsInfo = false
    /// A report chip picked instead of Mel's choice (V2-37), shown over Tell Mel until Send.
    @State var pendingChoice: PendingChoice?
    /// V2-38: the parts under the showcase, and the project spec's changes (V2-34) in its place.
    @State var showsParts = false
    @State var reviewsProjectSpec = false
    /// V3-3: decisions unticked, staying with the feature.
    @State var featureOnly: Set<String> = []
    /// The running card's width, for its two columns.
    @State var runningWidth: CGFloat = 0

    init(session: SpecSession, telling: SpecTask? = nil, report: Int? = nil) {
        self.session = session
        _shownReports = State(initialValue: report.map { [$0] } ?? [])
        _telling = State(initialValue: telling)
        _isTelling = State(initialValue: telling != nil)
    }

    var spec: Spec { session.spec }
    var tasks: [SpecTask] { session.tasks }
    var allDone: Bool { !tasks.isEmpty && spec.doneCount(tasks) == tasks.count }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.x20) {
                    if let error = session.problems[.push] { pushBanner(error).transition(.drop) }
                    if allDone, session.projectFeature != nil, session.isMerged {
                        // V3-3: a merged feature updates the project spec, then the showcase stays below.
                        if spec.projectSpec == nil {
                            featureDoneTitle
                            featureDoneCard.transition(.drop)
                        } else {
                            featureDoneLine.transition(.drop)
                            showcase
                        }
                    } else if allDone {
                        if reviewsProjectSpec, spec.projectSpec == nil, !session.projectSpecChanges.isEmpty {
                            projectSpecCard.transition(.drop)
                        } else {
                            if spec.projectSpec == .updated, session.projectSpecBefore != nil { projectSpecResult.transition(.drop) }
                            showcase
                        }
                    } else {
                        if let blocked = session.blockedRun { blockedBanner(blocked).transition(.drop) }
                        hero
                        timeline
                    }
                    // What belongs to no card on Build (a file Mel couldn't write while idle).
                    if let error = session.problems[.plan] { problem(error) }
                }
                .frame(maxWidth: Theme.Size.buildWidth, alignment: .leading)
                .padding(EdgeInsets(top: Theme.Space.x8, leading: Theme.Space.x24, bottom: Theme.Space.x24, trailing: Theme.Space.x24))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // The header takes the hidden title bar's place, level with the traffic lights.
        .ignoresSafeArea(.container, edges: .top)
        .inspector(isPresented: Binding(get: { showsAside }, set: { _ in })) {
            VStack(spacing: 0) {
                asideHeader
                aside
                if let pendingChoice {
                    choiceCard(pendingChoice)
                        .padding(EdgeInsets(top: Theme.Space.x12, leading: Theme.Space.x20, bottom: 0, trailing: Theme.Space.x20))
                        .transition(.drop)
                }
                TellBar(session: session, building: true, open: { isTelling = true }, review: {
                    reviewsTell = true
                    isTelling = true
                })
                .padding(EdgeInsets(top: Theme.Space.x12, leading: Theme.Space.x20, bottom: Theme.Space.x18, trailing: Theme.Space.x20))
                .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.separatorLight).frame(height: 0.5) }
            }
            .ignoresSafeArea(.container, edges: .top)
            .foregroundStyle(Theme.Colors.label)
            .background(Theme.Colors.fillSubtle)
            .inspectorColumnWidth(Theme.Size.buildAside)
        }
        .foregroundStyle(Theme.Colors.label)
        .background(Theme.Colors.background)
        .animation(.board, value: showsAside)
        .animation(.board, value: spec.runs)
        .animation(.board, value: session.checking)
        .animation(.board, value: session.lastChange)
        .sheet(isPresented: $showsSend) { SendTasksSheet(session: session) { showsSend = false } }
        #if DEBUG
        .onAppear { if DebugScreen.current == .sendTasks { showsSend = true } }
        #endif
        .sheet(isPresented: $isTelling) {
            TellPanel(session: session, building: true, task: $telling, reviewing: $reviewsTell) { isTelling = false }
        }
        .onChange(of: spec.unplacedChange != nil) { _, unplaced in if unplaced { isTelling = true } }
        .animation(.board, value: session.isRunning)
        .animation(.board, value: spec.unplacedChange)
        .animation(.board, value: session.blockedRun)
        .animation(.board, value: session.runningTask)
        .animation(.board, value: session.asks)
        .animation(.board, value: pendingChoice)
        .animation(.board, value: showsParts)
        .animation(.board, value: reviewsProjectSpec)
        .animation(.board, value: spec.pullRequest)
        .animation(.board, value: session.pullStatus)
        .animation(.board, value: session.problems)
        .animation(.board, value: session.mergeConflict)
        .animation(.board, value: spec.mergedInto)
        .animation(.board, value: spec.projectSpec)
        .task(id: allDone) { if allDone { await session.refreshProjectSpecChanges() } }
        .navigationTitle("Build: \(spec.name)")
        // GH-4: GitHub's checks while they run, and a Merge when checks pass until GitHub merges.
        .task(id: spec.pullRequest) {
            await session.refreshPullRequest()
            while !Task.isCancelled, let pull = spec.pullRequest, !pull.merged, pull.autoMerge || session.pullStatus?.pending.isEmpty == false {
                try? await Task.sleep(for: .seconds(15))
                await session.refreshPullRequest()
            }
        }
    }

    // MARK: Toolbar

    /// The spec's name and size, Idea › Plan › Build, Tell Mel (while Mel's column is closed), Send tasks,
    /// one primary button and the info button.
    private var header: some View {
        HStack(spacing: Theme.Space.x12) {
            SpecTitle(name: spec.name, size: spec.size.boardLabel).layoutPriority(1)
            Spacer(minLength: 0)
            // Plan reopens the board (V2-10); Start Building there comes back.
            StepsControl(current: .build, actions: [.plan: { session.reopenPlan() }])
                .help("Plan goes back to the plan. Start Building brings you here again.")
                .layoutPriority(2)
            Spacer(minLength: 0)
            if !showsAside {
                Button { isTelling = true } label: {
                    HStack(spacing: Theme.Space.x6) {
                        MelMark(size: Theme.Size.markSmall)
                        Text("Tell Mel").textStyle(Theme.Text.callout)
                        KeyHint("⌘K")
                    }
                    .foregroundStyle(Theme.Colors.label)
                    .padding(EdgeInsets(top: 0, leading: Theme.Space.x8, bottom: 0, trailing: Theme.Space.x6))
                    .frame(height: Theme.Size.buildPill)
                    .background(Theme.Colors.chipFill, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut("k", modifiers: .command)
                .help("Tell Mel what a task turned up")
                .transition(.opacity)
            }
            Button { showsSend = true } label: {
                Image(systemName: "square.and.arrow.up").font(.system(size: 12, weight: .medium))
                    .frame(width: Theme.Size.buildPill, height: Theme.Size.buildPill)
                    .background(Theme.Colors.chipFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send tasks")
            .help("Send tasks… One issue per task in GitHub Issues or Linear")
            if !allDone {
                let building = session.runningTask != nil || asking != nil
                let off = building || session.isRunning || session.runsRest || session.nextTask == nil
                Button { Task { await session.runRest() } } label: {
                    Text(building ? "Building…" : "Build the rest")
                        .textStyle(Theme.Text.calloutBold)
                        .foregroundStyle(off ? Theme.Colors.secondaryLabel : Theme.Colors.onAccent)
                        .padding(.horizontal, Theme.Space.x14)
                        .frame(height: Theme.Size.buildPill)
                        .fixedSize()
                        .background(off ? Theme.Colors.chipFill : Theme.Colors.accent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(off)
                .help("Builds the open parts one after another and stops when Mel needs you")
            }
            Button { showsInfo.toggle() } label: {
                DesignIcon(glyph: .alert, size: Theme.Size.partIcon - 4)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .frame(width: Theme.Size.buildPill, height: Theme.Size.buildPill)
                    .background(Theme.Colors.chipFill, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Build details")
            .popover(isPresented: $showsInfo, arrowEdge: .bottom) { info }
        }
        .padding(EdgeInsets(top: 0, leading: Theme.Space.x24, bottom: 0, trailing: Theme.Space.x16))
        .frame(height: Theme.Size.columnHeader)
        // Where the title bar was: the whole row moves the window.
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }

    /// The branch, the tokens and what Claude Code may do: one layer down, never removed.
    private var info: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x10) {
            infoRow("Branch") { Text(session.branch).textStyle(Theme.Text.codeCaption).textSelection(.enabled) }
            if showsTokens {
                infoRow("Tokens building") { Text(TokenStep.text(spec.runs?.values.reduce(0) { $0 + ($1.tokens ?? 0) } ?? 0)).textStyle(Theme.Text.callout).monospacedDigit() }
                infoRow("Tokens in all") { Text(TokenStep.text(spec.tokenTotal)).textStyle(Theme.Text.callout).monospacedDigit() }
            }
            Rectangle().fill(Theme.Colors.separatorLight).frame(height: 0.5)
            Text("What Claude Code may do here").textStyle(Theme.Text.calloutBold)
            Text("Change files in each part’s folders, run its check and save it to the branch. Anything else waits for your Allow.")
                .textStyle(Theme.Text.calloutLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
            Button("Change in Settings") {
                showsInfo = false
                settingsTab = .specs
                openSettings()
            }
            .buttonStyle(DesignLinkStyle())
        }
        .padding(Theme.Space.x14)
        .frame(width: Theme.Size.buildInfo, alignment: .leading)
    }

    private func infoRow(_ label: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: Theme.Space.x8) {
            Text(label).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel)
            Spacer(minLength: 0)
            value()
        }
    }

    /// Over Mel's column.
    private var asideHeader: some View {
        Color.clear
            .frame(height: Theme.Size.columnHeader)
            // Where the title bar was: the whole row moves the window.
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
    }

    // MARK: Mel's column

    private var aside: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.x6) {
                Text(melTitle).textStyle(Theme.Text.boardTitle).accessibilityAddTraits(.isHeader)
                HStack(spacing: Theme.Space.x8) {
                    StatusDot(style: pillDot).pulsing(session.runningTask != nil && session.asks.isEmpty)
                    Text(pill).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.bodyLabel).lineLimit(2)
                }
                .accessibilityElement(children: .combine)
            }
            .padding(EdgeInsets(top: 0, leading: Theme.Space.x20, bottom: Theme.Space.x10, trailing: Theme.Space.x20))
            // Scrolls when a question card and Up next don't fit.
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.x14) {
                    if let pull = spec.pullRequest { onGitHub(pull) }
                    if let ask = session.asks.first {
                        permissionCard(ask)
                    } else if let (task, question) = asking {
                        questionCard(task, question)
                    }
                    if session.blockedRun != nil { whyMelWaits }
                    if allDone {
                        beforeMerge
                        laterCard
                    }
                    if !allDone, session.asks.isEmpty, asking == nil, session.blockedRun == nil {
                        // While a part builds, what comes after it; otherwise only a part that can start now.
                        if let next = upNext, session.runningTask != nil || session.status(of: next) == .ready { upNextCard(next) }
                        howMelBuilds
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: Theme.Space.x4, leading: Theme.Space.x20, bottom: Theme.Space.x16, trailing: Theme.Space.x20))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    var asking: (SpecTask, BuildQuestion)? {
        for task in tasks { if case .asking(let question) = session.status(of: task) { return (task, question) } }
        return nil
    }

    private var failedTask: SpecTask? { tasks.first { if case .failed = session.status(of: $0) { true } else { false } } }
    private var stoppedTask: SpecTask? { tasks.first { session.status(of: $0) == .stopped } }
    /// Mel's column: shown only when it holds something the center doesn't. Up next and the running
    /// line repeat the timeline, so a part that just builds leaves the center the whole width.
    private var showsAside: Bool {
        needsYou || allDone || spec.pullRequest != nil || pendingChoice != nil || session.lastChange != nil
    }

    private var needsYou: Bool { !session.asks.isEmpty || asking != nil || session.blockedRun != nil || session.mergeConflict != nil || failedTask != nil }

    private var melTitle: String {
        if needsYou { return "Mel needs you · \(max(1, session.asks.count))" }
        if session.runningTask != nil { return "Mel is building" }
        if stoppedTask != nil { return "Stopped" }
        if let pull = spec.pullRequest { return pull.merged ? "Merged" : "Built" }
        if allDone { return "Built" }
        return "Ready for the next part"
    }

    private var pillDot: StatusDot.Style {
        if failedTask != nil || stoppedTask != nil { return .filled(Theme.Colors.stopped) }
        if session.isRunning || needsYou { return .filled(Theme.Colors.accent) }
        return .filled(Theme.Colors.success)
    }

    private var pill: String {
        if !session.asks.isEmpty { return "Claude Code waits for your Allow" }
        if let number = session.runningTask { return session.checking.contains(number) ? "Checking it on your Mac" : runLine(number) }
        if let (task, _) = asking { return "Paused on a question · \(task.title.capitalizedFirst)" }
        if session.blockedRun != nil { return "Save or put aside your changes first" }
        if let task = failedTask { return "\(task.title.capitalizedFirst): a check failed" }
        if let task = stoppedTask { return "\(task.title.capitalizedFirst) stopped · nothing saved yet" }
        if session.isRunning { return "Mel is changing the files" }
        if let pull = spec.pullRequest {
            if pull.merged { return "Merged into main on GitHub" }
            if session.pullStatus?.failed.isEmpty == false { return "A GitHub check failed · nothing merged" }
            if session.pullStatus?.pending.isEmpty == false { return "GitHub’s checks are running" }
            return "Ready to merge"
        }
        if let conflict = session.mergeConflict { return "Merge stopped: \(conflict.files.count) \(conflict.files.count == 1 ? "file overlaps" : "files overlap")" }
        if let base = spec.mergedInto { return "Merged into \(base)" }
        if allDone { return "Every part is checked and saved" }
        return spec.runs?.isEmpty == false ? "Checked and saved · ready for the next part" : "Ready to build"
    }

    /// The running part's last step, in plain words.
    private func runLine(_ number: Int) -> String {
        guard let task = tasks.first(where: { $0.number == number }) else { return "Building" }
        return session.buildStatus?.title ?? session.activity.last.map { plain($0.text, verify: task.verify) } ?? "Starting Claude Code"
    }

    /// The part after the one building, or the next to build.
    private var upNext: SpecTask? {
        let order = session.steps.flatMap(\.tasks)
        return order.first { task in
            task.number != session.runningTask && {
                switch session.status(of: task) { case .ready, .waiting: true; default: false }
            }()
        }
    }

    private func upNextCard(_ task: SpecTask) -> some View {
        let idle = session.runningTask == nil && !session.isRunning
        let ready = idle && session.status(of: task) == .ready
        let step = session.steps.firstIndex { $0.tasks.contains(task) }
        return VStack(alignment: .leading, spacing: Theme.Space.x10) {
            if let step, ready {
                let parts = session.steps[step].tasks
                Text("Up next in step \(step + 1) · \((parts.firstIndex(of: task) ?? 0) + 1) of \(parts.count)")
                    .textStyle(Theme.Text.captionBold)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
            } else {
                Text("Up next").textStyle(Theme.Text.bodyBold)
            }
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                Text(task.title.capitalizedFirst).textStyle(ready ? Theme.Text.sectionTitle : Theme.Text.body)
                Text(ready ? criteriaLine(task) : session.runsRest ? "Starts on its own after this part, with Build the rest." : "Build it when this part is done.")
                    .textStyle(Theme.Text.calloutLoose)
                    .foregroundStyle(ready ? Theme.Colors.bodyLabel : Theme.Colors.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if ready {
                FlowLayout(spacing: Theme.Space.x8) {
                    Button("Build it") { Task { await session.run(task) } }
                        .buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.buildPill, padding: Theme.Space.x14))
                    Button("Build the rest") { Task { await session.runRest() } }
                        .buttonStyle(BoardPillStyle(height: Theme.Size.buildPill))
                        .disabled(session.runsRest)
                }
                Text("Build the rest goes on part by part and stops when Mel needs you.")
                    .textStyle(Theme.Text.captionLoose)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(ready ? Theme.Space.x16 : Theme.Space.x14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .asideCard, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
    }

    /// What a part will make work, from the criteria it covers; its title when it covers none.
    func criteriaLine(_ task: SpecTask) -> String {
        let texts = task.covers.compactMap { session.criteria[$0] }
        return texts.isEmpty ? task.title.capitalizedFirst + "." : texts.count == 1 ? texts[0] : "\(texts[0]) and \(texts.count - 1) more."
    }

    private var howMelBuilds: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x10) {
            Text("How Mel builds").textStyle(Theme.Text.calloutBold).foregroundStyle(Theme.Colors.secondaryLabel).accessibilityAddTraits(.isHeader)
            Text("One part at a time. A part is saved only when its check passes.")
            Text("Mel asks only about what users would see or what is hard to undo. Everything else it decides and shows you after.")
        }
        .textStyle(Theme.Text.calloutLoose)
        .foregroundStyle(Theme.Colors.bodyLabel)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var whyMelWaits: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
            Text("Why Mel waits").textStyle(Theme.Text.bodyBold)
            Text("Each part is saved on its own, so you can undo one without losing the others. Your changes mixed into a part would be undone with it.")
                .textStyle(Theme.Text.calloutLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Space.x16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(Theme.Colors.background, .asideCard, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
    }

    /// V2-18: the question, in Mel's column, with what each answer means for users.
    private func questionCard(_ task: SpecTask, _ question: BuildQuestion) -> some View {
        let send = { (answer: String) in
            otherAnswer = ""
            answersOther = false
            Task { await session.answer(task, with: answer) }
        }
        return VStack(alignment: .leading, spacing: Theme.Space.x12) {
            Text(task.title.capitalizedFirst).textStyle(Theme.Text.captionBold).foregroundStyle(Theme.Colors.secondaryLabel)
            Text(question.title).textStyle(Theme.Text.askTitle).fixedSize(horizontal: false, vertical: true)
            if !question.why.isEmpty {
                Text(question.why).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: Theme.Space.x6) {
                ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                    Button { send(option.label) } label: {
                        HStack(alignment: .top, spacing: Theme.Space.x10) {
                            Text("\(index + 1)")
                                .textStyle(Theme.Text.caption)
                                .foregroundStyle(Theme.Colors.bodyLabel)
                                .frame(width: Theme.Size.optionKey, height: Theme.Size.optionKey)
                                .background(Theme.Colors.chipFill, in: RoundedRectangle(cornerRadius: Theme.Radius.code))
                            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                                Text(option.label).textStyle(Theme.Text.bodyBold).foregroundStyle(Theme.Colors.label)
                                if !option.means.isEmpty {
                                    Text(option.means).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if option.suggested {
                                Text("Likely · ↩").textStyle(Theme.Text.captionBold).foregroundStyle(Theme.Colors.likely)
                            }
                        }
                        .padding(.vertical, Theme.Space.x10)
                        .padding(.horizontal, Theme.Space.x12)
                        .surface(Theme.Colors.background, .outlineList, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
                }
            }
            if answersOther {
                TextField("Your answer", text: $otherAnswer, axis: .vertical)
                    .textFieldStyle(.plain)
                    .textStyle(Theme.Text.body)
                    .lineLimit(1...4)
                    .padding(Theme.Space.x8)
                    .surface(Theme.Colors.background, .outlineList, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
                    .onSubmit { if !otherAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { send(otherAnswer) } }
                Button("Answer") { send(otherAnswer) }
                    .buttonStyle(BoardPillStyle(kind: .accent))
                    .disabled(otherAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button("Something else…") { answersOther = true }.buttonStyle(DesignLinkStyle())
            }
            Text("Your answer goes into DECISIONS.md and the spec, then this part goes on.").textStyle(Theme.Text.captionLoose).foregroundStyle(Theme.Colors.secondaryLabel)
        }
        .disabled(session.isRunning)
        .padding(Theme.Space.x16)
        .surface(Theme.Colors.background, .askCard, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
    }

    /// OQ #40, V2-39: the running part wants what its rules don't allow, and Claude Code waits. Click only:
    /// Return never allows a command.
    private func permissionCard(_ ask: PermissionAsk) -> some View {
        let task = session.runningTask.flatMap { number in tasks.first { $0.number == number } }
        let project = spec.project.path(percentEncoded: false)
        return VStack(alignment: .leading, spacing: Theme.Space.x10) {
            if let task {
                Text(task.title.capitalizedFirst).textStyle(Theme.Text.captionBold).foregroundStyle(Theme.Colors.secondaryLabel)
            }
            Text(ask.isCommand ? "Run this command?" : "Change this file?").textStyle(Theme.Text.askTitle)
            Text(ask.isCommand ? ask.detail : ask.detail.replacingOccurrences(of: project.hasSuffix("/") ? project : project + "/", with: ""))
                .textStyle(Theme.Text.codeCaptionList)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Theme.Space.x8)
                .padding(.horizontal, Theme.Space.x10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            Text(ask.isCommand ? "In \(spec.project.lastPathComponent). The part’s rules don’t cover it, so Claude Code waits for you."
                 : "It’s outside the folders this part changes, so Claude Code waits for you.")
                .textStyle(Theme.Text.calloutLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Space.x8) {
                Button("Allow Once") { session.answer(ask: ask.id, allow: .once) }.buttonStyle(BoardPillStyle(kind: .accent, height: Theme.Size.buildPill, padding: Theme.Space.x14))
                Button("Deny") { session.answer(ask: ask.id, allow: nil) }.buttonStyle(BoardPillStyle(height: Theme.Size.buildPill, padding: Theme.Space.x14))
            }
            Button("Allow for this part") { session.answer(ask: ask.id, allow: .task) }.buttonStyle(DesignLinkStyle())
            Button("Always allow in this project") { session.answer(ask: ask.id, allow: .project) }.buttonStyle(DesignLinkStyle())
            Text("Deny and the part goes on without it; its report says what it needed.").textStyle(Theme.Text.captionLoose).foregroundStyle(Theme.Colors.secondaryLabel)
        }
        .padding(Theme.Space.x16)
        .surface(Theme.Colors.background, .askCard, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
    }
}

#Preview("Start") {
    NavigationStack { BuildView(session: PreviewData.doneSession) }
        .frame(width: 1100, height: 900)
}

#Preview("Midway") {
    NavigationStack { BuildView(session: PreviewData.buildingSession) }
        .frame(width: 1100, height: 900)
}

#Preview("Telling Mel") {
    NavigationStack { BuildView(session: PreviewData.buildingSession, telling: PreviewData.buildingSession.tasks[2]) }
        .frame(width: 1100, height: 900)
}

#Preview("Mel changing files") {
    NavigationStack { BuildView(session: PreviewData.buildTellingSession) }
        .frame(width: 1100, height: 900)
}

#Preview("Change applied") {
    NavigationStack { BuildView(session: PreviewData.buildChangedSession) }
        .frame(width: 1100, height: 900)
}

#Preview("Change unplaced") {
    NavigationStack { BuildView(session: PreviewData.buildUnplacedSession) }
        .frame(width: 1100, height: 900)
}

#Preview("Done") {
    NavigationStack { BuildView(session: PreviewData.builtSession) }
        .frame(width: 1100, height: 900)
}

#Preview("Check failed on a task run in Mel") {
    NavigationStack { BuildView(session: PreviewData.buildFailedInMelSession) }
        .frame(width: 1100, height: 900)
}

#Preview("V2-22 Built in Mel, merge into main") {
    NavigationStack { BuildView(session: PreviewData.builtInMelSession) }
        .frame(width: 1100, height: 900)
}

#Preview("V2-34 Update how the app works today") {
    NavigationStack { BuildView(session: PreviewData.projectSpecSession) }
        .frame(width: 1100, height: 900)
}

#Preview("V3-3 Feature built, update the project spec") {
    let state = PreviewData.featureDoneState(nil)
    NavigationStack { BuildView(session: state.session(for: state.specs[0].id)) }
        .environment(state)
        .frame(width: 1100, height: 900)
}

#Preview("V3-3 Project spec updated") {
    let state = PreviewData.featureDoneState(.updated)
    NavigationStack { BuildView(session: state.session(for: state.specs[0].id)) }
        .environment(state)
        .frame(width: 1100, height: 900)
}

#Preview("V3-3 Not now") {
    let state = PreviewData.featureDoneState(.later)
    NavigationStack { BuildView(session: state.session(for: state.specs[0].id)) }
        .environment(state)
        .frame(width: 1100, height: 900)
}

#Preview("V2-23 Merge conflicts") {
    NavigationStack { BuildView(session: PreviewData.mergeConflictSession) }
        .frame(width: 1100, height: 900)
}

#Preview("V2-23 Conflict resolved") {
    NavigationStack { BuildView(session: PreviewData.conflictResolvedSession) }
        .frame(width: 1100, height: 900)
}

#Preview("V2-22 Merged into main") {
    NavigationStack { BuildView(session: PreviewData.mergedLocallySession) }
        .frame(width: 1100, height: 900)
}

#Preview("Pull request, checks running") {
    NavigationStack { BuildView(session: PreviewData.pullRequestChecking) }
        .environment(PreviewData.appState(remotes: PreviewData.remotes))
        .frame(width: 1100, height: 900)
}

#Preview("Pull request, ready") {
    NavigationStack { BuildView(session: PreviewData.pullRequestReady) }
        .frame(width: 1100, height: 900)
}

#Preview("Pull request, a check failed") {
    NavigationStack { BuildView(session: PreviewData.pullRequestFailed) }
        .frame(width: 1100, height: 900)
}

#Preview("Merged") {
    NavigationStack { BuildView(session: PreviewData.pullRequestMerged) }
        .frame(width: 1100, height: 900)
}

#Preview("Push failed") {
    NavigationStack { BuildView(session: PreviewData.pullRequestSession([], pushError: "Couldn’t push to GitHub: Could not resolve host: github.com")) }
        .frame(width: 1100, height: 900)
}

#Preview("Quick fix") {
    NavigationStack { BuildView(session: PreviewData.quickFixDoneSession) }
        .frame(width: 1100, height: 700)
}

#Preview("Task running in Mel") {
    NavigationStack { BuildView(session: PreviewData.buildRunSession) }
        .frame(width: 1036, height: 800)
}

#Preview("V2-43 Writing the tests") {
    NavigationStack { BuildView(session: PreviewData.buildTestingSession) }
        .frame(width: 1036, height: 800)
}

#Preview("V2-43 Building against locked tests") {
    NavigationStack { BuildView(session: PreviewData.buildTestedRunSession) }
        .frame(width: 1036, height: 800)
}

#Preview("V2-44 Your turn to try") {
    NavigationStack { BuildView(session: PreviewData.buildTestedReportSession, report: 1) }
        .frame(width: 1036, height: 800)
}

#Preview("V2-44 You checked it") {
    NavigationStack { BuildView(session: PreviewData.buildTriedReportSession, report: 1) }
        .frame(width: 1036, height: 800)
}

#Preview("Task report") {
    NavigationStack { BuildView(session: PreviewData.buildReportSession, report: 1) }
        .frame(width: 1036, height: 800)
}

#Preview("Task stopped") {
    NavigationStack { BuildView(session: PreviewData.buildStoppedSession) }
        .frame(width: 1036, height: 800)
}

#Preview("Task error on its card") {
    NavigationStack { BuildView(session: PreviewData.buildTaskErrorSession) }
        .frame(width: 1036, height: 800)
}

#Preview("Run ended without a commit") {
    NavigationStack { BuildView(session: PreviewData.buildNoCommitSession) }
        .frame(width: 1036, height: 800)
}

#Preview("Changes not committed") {
    NavigationStack { BuildView(session: PreviewData.buildBlockedSession) }
        .frame(width: 1036, height: 800)
}

#Preview("Task waits for an OK") {
    NavigationStack { BuildView(session: PreviewData.buildAskSession) }
        .frame(width: 1036, height: 800)
}

#Preview("Task asks a question") {
    NavigationStack { BuildView(session: PreviewData.buildQuestionSession) }
        .frame(width: 1036, height: 800)
}
