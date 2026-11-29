import SwiftUI
import MelSpec

/// Settings › Models: the model Claude Code runs each step with (OQ #49). Its own pane since
/// 2026-11-29, so Agents fits the screen; the tests' model is under Building.
struct ModelsSettings: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x6) {
            settingsBox("Models for each step") {
                VStack(spacing: 0) {
                    ForEach(Array(ModelStep.allCases.filter { $0 != .tests }.enumerated()), id: \.element) { index, step in
                        if index > 0 { settingsBoxSeparator.padding(.leading, Theme.Space.x12) }
                        HStack(spacing: Theme.Space.x8) {
                            Text(step.title).textStyle(Theme.Text.body).frame(maxWidth: .infinity, alignment: .leading)
                            settingsValue(state.model(for: step).name) {
                                Picker(step.title, selection: Binding(get: { state.model(for: step) }, set: { state.models[step] = $0 })) {
                                    ForEach(AgentModel.allCases, id: \.self) { Text($0.name).tag($0) }
                                }
                            }
                        }
                        .padding(.horizontal, Theme.Space.x12)
                        .frame(height: Theme.Size.settingsRowCompact)
                    }
                }
            }
            Text("Claude Code runs each step with this model. The files and Tell Mel changes share one conversation, so on one model they come from its cache; a different model there reads the files again.")
                .textStyle(Theme.Text.caption)
                .foregroundStyle(Theme.Colors.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Space.x12)
        }
        .foregroundStyle(Theme.Colors.label)
        .padding(EdgeInsets(top: Theme.Space.x20, leading: Theme.Space.x24, bottom: Theme.Space.x24, trailing: Theme.Space.x24))
        .frame(width: Theme.Size.settingsWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.Colors.background)
    }
}

#Preview("Models") {
    ModelsSettings().environment(PreviewData.appState([]))
}
