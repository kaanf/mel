import SwiftUI
import MelSpec

/// V2-6 Settings › Specs (design/v2 V2-6-Settings-Specs): the defaults V2 stopped asking about.
/// The current project's part moved to Project Settings… (user, 2026-11-28). Hidden (OQ #28): Default agent and "Ask me before
/// an agent changes the plan"; "Save specs to" is always `specs/`. Spec language isn't drawn (added in 0.4).
struct SpecsSettings: View {
    @Environment(AppState.self) private var state
    @AppStorage("showSidebarFiles") private var showsSidebarFiles = false
    @AppStorage("fillGaps") private var fillsGaps = true
    @AppStorage("whenThen") private var writesWhenThen = true
    @AppStorage("suggestSplit") private var suggestsSplit = true
    @AppStorage("showTokens") private var showsTokens = true
    @AppStorage("writeAgentsFile") private var writesAgentsFile = true
    @AppStorage("commitSpec") private var commitsSpec = true
    @State private var editors: [URL] = []

    var body: some View {
        @Bindable var state = state
        return VStack(alignment: .leading, spacing: Theme.Space.x20) {
            settingsGroup("Files") {
                settingsToggle("Show spec files in the sidebar", showsSidebarFiles ? "The Markdown files are always listed under the open spec." : "Off: open them from Files on the board. Most people never need them.", $showsSidebarFiles)
                settingsSeparator
                settingsRow("Open files in", "Used by Open in Editor on the board.") {
                    settingsValue(state.editor.map(Self.name) ?? "Default app") {
                        Picker("Open files in", selection: $state.editor) {
                            Text("Default app").tag(URL?.none)
                            ForEach(editors, id: \.self) { Text(Self.name($0)).tag(URL?.some($0)) }
                        }
                    }
                }
            }
            settingsGroup("Writing a spec") {
                settingsToggle("Let Mel guess small details", "Each guess is listed on the board so you can check it.", $fillsGaps)
                settingsSeparator
                settingsToggle("Write criteria as When / Then", writesWhenThen ? "WHEN the situation, THEN what must be true. Checks and tests are written from them." : "Off: classic EARS, WHEN … THE APP SHALL …. For new specs.", $writesWhenThen)
                settingsSeparator
                settingsToggle("Suggest splitting big requests", "An idea with two separate features is offered as two specs on New.", $suggestsSplit)
                settingsSeparator
                settingsToggle("Show token use on the board", "A small total in the board toolbar. Click it to see each step.", $showsTokens)
                settingsSeparator
                settingsRow("Spec language", "What new specs are written in. Mel itself stays in English.") {
                    settingsValue(state.specLanguage.name) {
                        Picker("Spec language", selection: $state.specLanguage) {
                            ForEach(SpecLanguage.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                    }
                }
            }
            settingsGroup("When you start building") {
                settingsToggle("Write AGENTS.md", "Points every agent at the project, this spec and the task prompts.", $writesAgentsFile)
                settingsSeparator
                settingsToggle("Commit the spec to Git", "One commit with all spec files before the first task.", $commitsSpec)
            }
        }
        .foregroundStyle(Theme.Colors.label)
        .padding(EdgeInsets(top: Theme.Space.x20, leading: Theme.Space.x24, bottom: Theme.Space.x28, trailing: Theme.Space.x24))
        .frame(width: Theme.Size.settingsWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.Colors.settingsBackground)
        .task { editors = state.markdownEditors() }
    }

    /// "Visual Studio Code" from its bundle's file name.
    private static func name(_ app: URL) -> String { app.deletingPathExtension().lastPathComponent }
}

#Preview("Specs") {
    SpecsSettings().environment(PreviewData.appState([], contexts: [PreviewData.project.id: PreviewData.context]))
}
