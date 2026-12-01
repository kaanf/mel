import SwiftUI
import MelSpec

/// V3-0 and V3-1 (design/v2/V3-1-Project-Features, scene "writing" is V3-0): a New project's board center.
/// The project spec's files as cards, then FEATURES.md as a list in build order that Move, Remove and Add
/// edit in Swift (no run).
struct ProjectBoard: View {
    let session: SpecSession
    let open: (BoardFile) -> Void

    @Environment(AppState.self) private var state
    @State private var draft = ""
    @State private var error: String?

    private var spec: Spec { session.spec }
    private var list: FeatureList? { spec.written.contains(.features) ? FeatureList.parse(session.documents[.features] ?? "") : nil }
    /// Move, Remove and Add wait until every file is written and answered.
    private var canEdit: Bool { spec.isReady && !session.isRunning }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x20) {
            VStack(alignment: .leading, spacing: Theme.Space.x4) {
                Text(spec.name).textStyle(Theme.Text.projectTitle).accessibilityAddTraits(.isHeader)
                Text(list == nil
                     ? "Your answers are in. Mel writes the project spec one file at a time; every feature will read it."
                     : "Written once from your idea. Each feature gets a small spec of its own when its turn comes, built and merged on its own.")
                    .textStyle(Theme.Text.bodyLoose)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
            }
            files
            if let list { features(list) } else { waiting }
        }
    }

    // MARK: Files

    private var files: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x10) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
                Text("Project spec").textStyle(Theme.Text.sectionTitle).accessibilityAddTraits(.isHeader)
                Text("specs/project/ · written once, read by every feature")
                    .textStyle(Theme.Text.callout)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.Size.projectFileCardMin), spacing: Theme.Space.x8)], spacing: Theme.Space.x8) {
                ForEach(list == nil ? spec.size.files : [.product, .architecture, .experience], id: \.self) { kind in
                    let state = spec.fileState(kind)
                    Button { open(.doc(kind)) } label: {
                        SpecFileCard(file: kind.fileName, pill: state.word, style: state.pill, spins: state == .writing, text: text(of: kind, state))
                    }
                    .buttonStyle(.plain)
                }
                if list != nil {
                    Button { open(.decisions) } label: {
                        SpecFileCard(file: "DECISIONS.md", pill: "\(session.decisions.count)", style: .ready, spins: false, text: "Lasting decisions every feature follows.")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// What a card says: a count once the file is written, what it will hold until then.
    private func text(of kind: DocKind, _ state: FileState) -> String {
        let written = state != .waiting && state != .writing
        let text = session.documents[kind] ?? ""
        switch kind {
        case .architecture where written:
            let context = ProjectContext(architecture: text)
            let (modules, rules) = (context.modules.count, context.rules.count)
            return "\(modules) \(modules == 1 ? "module" : "modules"), \(rules) \(rules == 1 ? "rule" : "rules")."
        case .experience where written:
            let screens = session.summary(.experience).screens
            return "\(screens) \(screens == 1 ? "screen" : "screens"), navigation and the look."
        case .product: return "Problem, users, goals and scope."
        case .architecture: return "Stack, modules, data, API and rules."
        case .experience: return "Navigation, the screens map and the look."
        default: return "The features in build order."
        }
    }

    // MARK: Features

    /// V3-0: FEATURES.md isn't written yet.
    private var waiting: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x10) {
            Text("Features").textStyle(Theme.Text.sectionTitle).accessibilityAddTraits(.isHeader)
            Text("FEATURES.md starts after ARCHITECTURE.md: how the work splits depends on how it is built. Then you get the list in build order, and Mel plans the first feature.")
                .textStyle(Theme.Text.bodyLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
            Text(spec.openCards.isEmpty ? "No questions waiting. You can leave; you get a notification when the list is ready." : "Answer the questions on the right; the next file starts after them.")
                .textStyle(Theme.Text.calloutLoose)
                .foregroundStyle(Theme.Colors.secondaryLabel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.x20)
        .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
    }

    private func features(_ list: FeatureList) -> some View {
        let mvp = list.mvpCount ?? list.features.count
        let done = list.features.prefix(mvp).filter { $0.state == .done }.count
        let next = list.next
        return VStack(alignment: .leading, spacing: Theme.Space.x10) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
                Text("Features").textStyle(Theme.Text.sectionTitle).accessibilityAddTraits(.isHeader)
                Text("FEATURES.md · in build order · each gets its own spec when its turn comes")
                    .textStyle(Theme.Text.callout)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(done) of \(mvp) in the first version done")
                    .textStyle(Theme.Text.callout)
                    .foregroundStyle(Theme.Colors.bodyLabel)
            }
            VStack(spacing: 0) {
                ForEach(Array(list.features.enumerated()), id: \.offset) { i, feature in
                    if i == list.mvpCount { mvpLine }
                    row(feature, at: i, in: list, isNext: i == next, isLater: i >= mvp)
                        .overlay(alignment: .top) { if i > 0, i != list.mvpCount { Rectangle().fill(Theme.Colors.separatorLight).frame(height: Theme.Size.hairline) } }
                }
                if list.mvpCount == list.features.count, !list.features.isEmpty { mvpLine }
                addRow
            }
            .surface(Theme.Colors.background, .projectCard, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
            Text("Moving, adding and removing edit FEATURES.md in Mel, no agent run. A new feature lands before the line; Mel writes its sentence when its spec starts.")
                .textStyle(Theme.Text.captionLoose)
                .foregroundStyle(Theme.Colors.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            nextCard(list)
        }
    }

    /// "Next: 5 · Market and prices" and Plan, which opens the feature's own spec (V3-2).
    private func nextCard(_ list: FeatureList) -> some View {
        let next = list.next.map { ($0, list.features[$0]) }
        return VStack(alignment: .leading, spacing: Theme.Space.x8) {
            HStack(spacing: Theme.Space.x12) {
                VStack(alignment: .leading, spacing: Theme.Space.x2) {
                    Text(next.map { "Next: \($0.0 + 1) · \($0.1.title)" } ?? "Every planned feature is done").textStyle(Theme.Text.bodyBold)
                    Text(next == nil ? "Add a feature to keep going." : "Mel writes its spec now: a few questions, then REQUIREMENTS, the ARCHITECTURE changes and TASKS. It reads the project spec and the code of the features before it.")
                        .textStyle(Theme.Text.calloutLoose)
                        .foregroundStyle(Theme.Colors.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let next {
                    Button("Plan \(next.1.title)") { plan(next.0) }
                        .buttonStyle(AccentPillStyle(height: Theme.Size.buttonToolbar, padding: Theme.Space.x16, hint: "⌘↩", elevation: .primary))
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!canEdit)
                        .layoutPriority(1)
                }
            }
            if let error {
                Text(error).textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.failure)
            }
        }
        .padding(.vertical, Theme.Space.x14)
        .padding(.horizontal, Theme.Space.x16)
        .surface(Theme.Colors.background, .nextCard, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
    }

    private func plan(_ i: Int) {
        do {
            error = nil
            try state.planFeature(i, from: session)
        } catch {
            self.error = "Couldn’t start the feature’s spec: \(error.localizedDescription)"
        }
    }

    private func row(_ feature: FeatureList.Feature, at i: Int, in list: FeatureList, isNext: Bool, isLater: Bool) -> some View {
        let pill: (String, FeaturePill) = switch feature.state {
        case .done: ("Done", .ready)
        case .building: ("Building", .next)
        case .writing: ("Planning", .writing)
        case .planned: isNext ? ("Next", .next) : isLater ? ("Later", .later) : ("Planned", .planned)
        }
        let meta = ([feature.spec.map { "Spec: \($0)" }, feature.needs.isEmpty ? nil : "Needs: " + feature.needs.map(String.init).joined(separator: ", "), isNext ? "next" : nil] as [String?])
            .compactMap { $0 }.joined(separator: " · ")
        return HStack(alignment: .top, spacing: Theme.Space.x12) {
            Text("\(i + 1)")
                .textStyle(Theme.Text.captionBold)
                .foregroundStyle(feature.state == .done ? Theme.Colors.onAccent : Theme.Colors.bodyLabel)
                .frame(width: Theme.Size.featureNumber, height: Theme.Size.featureNumber)
                .background(feature.state == .done ? Theme.Colors.success : Theme.Colors.badgeFill, in: Circle())
                .padding(.top, Theme.Space.x1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.x2) {
                HStack(spacing: Theme.Space.x8) {
                    Text(feature.title).textStyle(Theme.Text.bodyBold)
                    PillLabel(text: pill.0, style: pill.1, spins: false)
                }
                Text(feature.summary.isEmpty ? "Mel writes its sentence when its spec starts." : feature.summary)
                    .textStyle(Theme.Text.calloutLoose)
                    .foregroundStyle(feature.summary.isEmpty ? Theme.Colors.secondaryLabel : Theme.Colors.bodyLabel)
                    .fixedSize(horizontal: false, vertical: true)
                if !meta.isEmpty {
                    Text(meta).textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if list.isEditable(i) {
                HStack(spacing: Theme.Space.x2) {
                    iconButton("chevron.up", "Move \(feature.title) up", enabled: list.isEditable(i - 1)) { session.editFeatures { $0.move(i, by: -1) } }
                    iconButton("chevron.down", "Move \(feature.title) down", enabled: list.isEditable(i + 1)) { session.editFeatures { $0.move(i, by: 1) } }
                    iconButton("xmark", "Remove \(feature.title)", enabled: true) { session.editFeatures { $0.remove(i) } }
                }
                .disabled(!canEdit)
            }
        }
        .foregroundStyle(Theme.Colors.label)
        .padding(.vertical, Theme.Space.x12)
        .padding(.horizontal, Theme.Space.x14)
        .background(isNext ? Theme.Colors.accentTint : .clear)
        .accessibilityElement(children: .contain)
    }

    private func iconButton(_ symbol: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: Theme.Size.featureIcon * 0.8, weight: .semibold))
                .frame(width: Theme.Size.button, height: Theme.Size.button)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.Colors.secondaryLabel)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(label)
        .help(label)
    }

    /// "First version above · Later below".
    private var mvpLine: some View {
        let dash = Rectangle().fill(.clear).frame(height: 1).overlay {
            Line().stroke(Theme.Colors.mvpLineDash, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        return HStack(spacing: Theme.Space.x8) {
            dash
            Text("First version above · Later below")
                .textStyle(Theme.Text.captionBold)
                .foregroundStyle(Theme.Colors.secondaryLabel)
                .fixedSize()
            dash
        }
        .padding(.vertical, Theme.Space.x6)
        .padding(.horizontal, Theme.Space.x14)
        .background(Theme.Colors.mvpLineFill)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.separatorLight).frame(height: Theme.Size.hairline) }
        .accessibilityHidden(true)
    }

    private var addRow: some View {
        HStack(spacing: Theme.Space.x10) {
            Text("+")
                .textStyle(Theme.Text.body)
                .foregroundStyle(Theme.Colors.secondaryLabel)
                .frame(width: Theme.Size.featureNumber, height: Theme.Size.featureNumber)
                .background(Theme.Colors.chipFill, in: Circle())
                .accessibilityHidden(true)
            TextField("New feature", text: $draft, prompt: Text("Add a feature in your words, for example: Alliances between dynasties").foregroundStyle(Theme.Colors.tertiary))
                .textFieldStyle(.plain)
                .textStyle(Theme.Text.body)
                .onSubmit(add)
            Button("Add", action: add)
                .buttonStyle(BoardPillStyle(kind: .quiet))
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .disabled(!canEdit)
        .padding(.vertical, Theme.Space.x10)
        .padding(.horizontal, Theme.Space.x14)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.separatorLight).frame(height: Theme.Size.hairline) }
    }

    private func add() {
        let title = draft
        session.editFeatures { $0.add(title) }
        draft = ""
    }
}

/// A file card of V3-1 and V3-2: its name, a state pill and one line about it.
struct SpecFileCard: View {
    let file: String
    let pill: String
    let style: FeaturePill
    var spins = false
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x6) {
            // The inbox column leaves the cards narrower than drawn: the pill goes under the name rather than cut either.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.x6) {
                    Text(file).textStyle(Theme.Text.codeBold).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                    PillLabel(text: pill, style: style, spins: spins).fixedSize()
                }
                VStack(alignment: .leading, spacing: Theme.Space.x6) {
                    Text(file).textStyle(Theme.Text.codeBold).lineLimit(1).minimumScaleFactor(0.8)
                    PillLabel(text: pill, style: style, spins: spins).fixedSize()
                }
            }
            Text(text)
                .textStyle(Theme.Text.calloutLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.Colors.label)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(Theme.Space.x12)
        .surface(Theme.Colors.background, .projectCard, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(file), \(pill)")
    }
}

/// A horizontal line across its frame, for dashes.
nonisolated private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}

/// The 18 pt state pills of V3-1.
enum FeaturePill {
    case ready, writing, waiting, planned, next, later

    var colors: (fill: Color, text: Color) {
        switch self {
        case .ready: (Theme.Colors.successBadgeFill, Theme.Colors.successLabel)
        case .writing: (Theme.Colors.draftingPill, Theme.Colors.draftingLabel)
        case .waiting: (Theme.Colors.chipFill, Theme.Colors.secondaryLabel)
        case .planned: (Theme.Colors.chipFill, Theme.Colors.bodyLabel)
        case .next: (Theme.Colors.likelyPill, Theme.Colors.likely)
        case .later: (Theme.Colors.laterPill, Theme.Colors.secondaryLabel)
        }
    }
}

struct PillLabel: View {
    let text: String
    let style: FeaturePill
    let spins: Bool

    var body: some View {
        HStack(spacing: Theme.Space.x5) {
            if spins { PillSpinner(color: style.colors.text) }
            Text(text).textStyle(Theme.Text.captionBold)
        }
        .foregroundStyle(style.colors.text)
        .padding(.horizontal, Theme.Space.x7)
        .frame(height: Theme.Size.featurePill)
        .background(style.colors.fill, in: Capsule())
    }
}

/// The ring that turns in the Writing pill.
private struct PillSpinner: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turned = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(color, lineWidth: Theme.Size.statusDotStroke)
            .frame(width: Theme.Size.pillSpinner, height: Theme.Size.pillSpinner)
            .rotationEffect(.degrees(turned ? 360 : 0))
            .animation(reduceMotion ? nil : .linear(duration: 0.9).repeatForever(autoreverses: false), value: turned)
            .onAppear { turned = true }
            .accessibilityHidden(true)
    }
}

extension FileState {
    fileprivate var pill: FeaturePill {
        switch self {
        case .ready: .ready
        case .writing: .writing
        case .needsYou: .next
        case .waiting: .waiting
        }
    }
}

#Preview("Writing the project spec (V3-0)") {
    ScrollView { ProjectBoard(session: PreviewData.projectWritingSession) { _ in }.frame(width: 760).padding() }
        .frame(width: 900, height: 700)
        .environment(PreviewData.appState([PreviewData.projectWritingSession.spec], sessions: [PreviewData.projectWritingSession]))
}

#Preview("Features (V3-1)") {
    ScrollView { ProjectBoard(session: PreviewData.projectSession) { _ in }.frame(width: 760).padding() }
        .frame(width: 900, height: 1000)
        .environment(PreviewData.appState([PreviewData.projectSession.spec], sessions: [PreviewData.projectSession]))
}
