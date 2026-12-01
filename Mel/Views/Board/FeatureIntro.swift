import SwiftUI
import MelSpec

/// V3-2 (design/v2/V3-2-Feature-Plan): a feature of FEATURES.md while its questions are asked. Where it sits in
/// the project, what Mel reads for it (so the questions are few), and its three files. The question itself is
/// the inbox's card, as for every spec.
struct FeatureIntro: View {
    let session: SpecSession
    /// Its index in FEATURES.md.
    let feature: Int

    @Environment(AppState.self) private var state

    private var spec: Spec { session.spec }
    private var project: Project { Project(folder: spec.project) }
    private var context: ProjectContext? { state.contexts[project.id] }
    private var list: FeatureList { FeatureList.parse(context?.features ?? "") }
    private var projectSpec: Spec? { state.specs.first { $0.project == spec.project && $0.size == .project } }

    var body: some View {
        let entry = list.features.indices.contains(feature) ? list.features[feature] : nil
        VStack(alignment: .leading, spacing: Theme.Space.x20) {
            VStack(alignment: .leading, spacing: Theme.Space.x4) {
                HStack(spacing: Theme.Space.x4) {
                    if let projectSpec {
                        Button(projectSpec.name) { state.selection = projectSpec.id }.buttonStyle(.plain)
                        Text("›")
                    }
                    Text("Feature \(feature + 1) of \(list.features.count)")
                }
                .textStyle(Theme.Text.callout)
                .foregroundStyle(Theme.Colors.secondaryLabel)
                Text(spec.name).textStyle(Theme.Text.projectTitle).accessibilityAddTraits(.isHeader)
                (Text((entry?.summary.isEmpty == false ? entry!.summary + " " : "") + "Its own spec in ")
                 + Text("specs/\(session.slug)/").font(Theme.Text.code.font)
                 + Text(", built and merged on its own."))
                    .textStyle(Theme.Text.bodyLoose)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            reads(entry)
            VStack(alignment: .leading, spacing: Theme.Space.x8) {
                Text("This feature’s spec").textStyle(Theme.Text.sectionTitle).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.Size.featureFileCardMin), spacing: Theme.Space.x8)], spacing: Theme.Space.x8) {
                    SpecFileCard(file: "REQUIREMENTS.md", pill: "After the questions", style: .waiting, text: "Stories and WHEN … THEN … criteria for this feature only.")
                    SpecFileCard(file: "ARCHITECTURE.md", pill: "Waiting", style: .waiting, text: "Only the changes to the project’s architecture, as patches.")
                    SpecFileCard(file: "TASKS.md", pill: "Waiting", style: .waiting, text: "This feature’s tasks, built on its own branch.")
                }
            }
        }
    }

    /// "What Mel reads for this feature": the project files that exist, this entry, and how it works today.
    private func reads(_ entry: FeatureList.Feature?) -> some View {
        let decisions = projectSpec.map { state.session(for: $0.id).decisions.count } ?? 0
        let files: [(String, String)] = [("PRODUCT.md", context?.product), ("ARCHITECTURE.md", context?.architecture), ("EXPERIENCE.md", context?.experience), ("DECISIONS.md", context?.decisions)]
            .filter { $0.1?.isEmpty == false || ($0.0 == "DECISIONS.md" && decisions > 0) }
            .map { ($0.0, $0.0 == "DECISIONS.md" ? "· \(decisions) lasting" : "") }
        let needs = entry?.needs ?? []
        let areas = state.projectSpecAreas(of: project) ?? 0
        let chips = files + [("FEATURES.md", "· this entry" + (needs.isEmpty ? "" : ", needs " + needs.map(String.init).joined(separator: ", ")))]
            + (areas > 0 ? [("How it works today", "· \(areas) \(areas == 1 ? "area" : "areas")")] : [])
        return VStack(alignment: .leading, spacing: Theme.Space.x10) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
                Text("What Mel reads for this feature").textStyle(Theme.Text.bodyBold).accessibilityAddTraits(.isHeader)
                Text("so it asks only what is new").textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel)
            }
            FlowLayout(spacing: Theme.Space.x6) {
                ForEach(chips, id: \.0) { label, note in
                    HStack(spacing: Theme.Space.x6) {
                        StatusDot(style: .filled(Theme.Colors.success))
                        Text(label).foregroundStyle(Theme.Colors.label)
                        if !note.isEmpty { Text(note).foregroundStyle(Theme.Colors.secondaryLabel) }
                    }
                    .textStyle(Theme.Text.callout)
                    .padding(.horizontal, Theme.Space.x10)
                    .frame(height: Theme.Size.buttonSmall)
                    .surface(Theme.Colors.background, .fileChip, in: Capsule())
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Not sent: the specs of earlier features. Their code is in the repo, and Claude Code reads what it needs.")
                .textStyle(Theme.Text.captionLoose)
                .foregroundStyle(Theme.Colors.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.x16)
        .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
    }
}

#Preview("Feature questions (V3-2)") {
    let state = PreviewData.featureState
    return ScrollView { FeatureIntro(session: PreviewData.featureSession, feature: 2).frame(width: 760).padding() }
        .frame(width: 900, height: 700)
        .environment(state)
}
