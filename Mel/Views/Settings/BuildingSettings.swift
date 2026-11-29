import SwiftUI
import MelSpec

/// Settings › Building: what Mel does when building starts, and who writes each task's tests
/// before it is built (V2-45, OQ #55; moved here from Agents on 2026-11-29 so no pane runs off the screen).
struct BuildingSettings: View {
    @Environment(AppState.self) private var state
    @AppStorage("writeAgentsFile") private var writesAgentsFile = true
    @AppStorage("commitSpec") private var commitsSpec = true

    var body: some View {
        @Bindable var state = state
        return VStack(alignment: .leading, spacing: Theme.Space.x20) {
            settingsGroup("When you start building") {
                settingsToggle("Write AGENTS.md", "Points every agent at the project, this spec and the task prompts.", $writesAgentsFile)
                settingsSeparator
                settingsToggle("Commit the spec to Git", "One commit with all spec files before the first task.", $commitsSpec)
            }
            settingsGroup("Tests") {
                settingsRow("Written by", "Before each part is built, this agent writes its tests from the plan’s Done when items, and Mel locks them.") {
                    settingsValue(state.testAgent.name) {
                        Picker("Written by", selection: $state.testAgent) {
                            ForEach(TestAgent.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                    }
                }
                settingsSeparator
                if state.testAgent == .codex {
                    settingsRow("Model", "Another AI than the one building checks the work. Codex runs on your ChatGPT plan.") {
                        settingsValue(state.codexModel.name) {
                            Picker("Model", selection: $state.codexModel) {
                                ForEach(CodexModel.allCases, id: \.self) { Text($0.name).tag($0) }
                            }
                        }
                    }
                    settingsSeparator
                    settingsRow("Codex", codexLine) { codexAction }
                } else {
                    settingsRow("Model", "Claude Code builds the part in a separate run.") {
                        settingsValue(state.model(for: .tests).name) {
                            Picker("Model", selection: Binding(get: { state.model(for: .tests) }, set: { state.models[.tests] = $0 })) {
                                ForEach(AgentModel.allCases, id: \.self) { Text($0.name).tag($0) }
                            }
                        }
                    }
                }
            }
        }
        .foregroundStyle(Theme.Colors.label)
        .padding(EdgeInsets(top: Theme.Space.x20, leading: Theme.Space.x24, bottom: Theme.Space.x28, trailing: Theme.Space.x24))
        .frame(width: Theme.Size.settingsWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.Colors.settingsBackground)
        .animation(.board, value: state.testAgent)
        .onChange(of: state.testAgent) { _, agent in
            if agent == .codex { Task { await state.scanForCodex() } }
        }
    }

    private var codexLine: String {
        switch state.codex {
        case .ready(_, let version): "✓ \(version) · signed in with ChatGPT"
        case .notSignedIn: "Not signed in"
        case .missing: "Not found on this Mac"
        case .checking: "Looking for Codex…"
        case .broken(let message): message
        }
    }

    @ViewBuilder
    private var codexAction: some View {
        switch state.codex {
        case .notSignedIn: settingsButton("Sign In…", action: state.signInToCodex)
        case .missing: Link("Install…", destination: URL(string: "https://developers.openai.com/codex/cli")!).buttonStyle(DesignLinkStyle())
        default: EmptyView()
        }
    }
}

#Preview("Building") {
    BuildingSettings().environment(PreviewData.appState([]))
}

#Preview("Building, tests by Codex") {
    let state = PreviewData.appState([])
    state.testAgent = .codex
    state.codex = .ready(executable: URL(filePath: "/opt/homebrew/bin/codex"), version: "0.172.0")
    return BuildingSettings().environment(state)
}

#Preview("Building, Codex not signed in") {
    let state = PreviewData.appState([])
    state.testAgent = .codex
    state.codex = .notSignedIn(executable: URL(filePath: "/opt/homebrew/bin/codex"))
    return BuildingSettings().environment(state)
}
