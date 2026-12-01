import SwiftUI
import MelSpec

/// Project Settings…, from the sidebar's project menu: what belongs to one project, apart from the app's
/// Settings (user, 2026-11-28). What Mel knows, how the app works today (OQ #45), what tasks may do while
/// building (OQ #40) and the rules every agent follows.
struct ProjectSettingsSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let project: Project
    /// The rule being typed after Add Rule.
    @State private var newRule: String?
    @State private var error: String?
    @FocusState private var isAddingRule: Bool

    var body: some View {
        let project = state.projects.first { $0.id == self.project.id } ?? self.project
        return VStack(alignment: .leading, spacing: Theme.Space.x20) {
            Text("\(project.name) Settings").textStyle(Theme.Text.headline).accessibilityAddTraits(.isHeader)
            settingsGroup("What Mel knows") { knowledge(of: project) }
            settingsGroup("While building") { allowed(in: project) }
            settingsGroup("Rules") { rules(of: project) }
            HStack {
                Spacer(minLength: 0)
                Button("Done") { dismiss() }
                    .buttonStyle(AccentPillStyle(padding: Theme.Space.x16, hint: "↩"))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .foregroundStyle(Theme.Colors.label)
        .padding(Theme.Space.x24)
        .frame(width: Theme.Size.settingsWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.Colors.settingsBackground)
        .alert("Couldn’t Save the Rule", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
        } message: {
            Text(error ?? "")
        }
    }

    @ViewBuilder
    private func knowledge(of project: Project) -> some View {
        let isReading = state.readingContext.contains(project.id)
        settingsRow("What Mel knows about this project", knows(project, isReading: isReading)) {
            if project.hasContext { settingsButton("Show Files") { state.showContext(of: project) } }
            settingsButton(project.hasContext ? "Read Again" : "Read Now") { Task { await state.readContext(of: project) } }
                .disabled(isReading || !state.agent.isReady)
                .opacity(isReading || !state.agent.isReady ? 0.5 : 1)
        }
        settingsSeparator
        // OQ #45: the project spec, written by the first reading and updated when a spec is built.
        let areas = state.projectSpecAreas(of: project)
        settingsRow("How the app works today", areas.map { "specs/current/ · \($0) \($0 == 1 ? "area" : "areas") · updated each time a spec is built" } ?? "specs/current/ · written the next time Mel reads the project") {
            if areas != nil { settingsButton("Show Files") { state.showProjectSpec(of: project) } }
        }
    }

    private func rules(of project: Project) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
            Text("Rules every agent follows").textStyle(Theme.Text.body)
            Text("Saved in ARCHITECTURE.md › Rules. Every spec and every task reads them first.")
                .textStyle(Theme.Text.captionLoose)
                .foregroundStyle(Theme.Colors.secondaryLabel)
            ForEach(state.contexts[project.id]?.rules ?? [], id: \.self) { rule in
                HStack(alignment: .top, spacing: Theme.Space.x8) {
                    Text(rule).textStyle(Theme.Text.calloutLoose).frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Task { do { try await state.removeRule(rule, from: project) } catch { self.error = error.localizedDescription } }
                    } label: {
                        DesignIcon(glyph: .close, size: Theme.Size.readyCheck, weight: 2)
                            .foregroundStyle(Theme.Colors.secondaryLabel)
                            .frame(width: Theme.Size.ruleRemove, height: Theme.Size.ruleRemove)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove rule: \(rule)")
                }
                .padding(.vertical, Theme.Space.x6)
                .padding(.horizontal, Theme.Space.x8)
                .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.code))
            }
            if let text = Binding($newRule) {
                TextField("A rule in one sentence", text: text)
                    .textFieldStyle(.plain)
                    .textStyle(Theme.Text.calloutLoose)
                    .focused($isAddingRule)
                    .padding(.vertical, Theme.Space.x6)
                    .padding(.horizontal, Theme.Space.x8)
                    .surface(Theme.Colors.background, .focus, in: RoundedRectangle(cornerRadius: Theme.Radius.code))
                    .onSubmit { addRule(to: project) }
                    .onExitCommand { newRule = nil }
                    .accessibilityLabel("New rule")
            }
            settingsButton(newRule == nil ? "Add Rule" : "Save Rule") {
                if newRule == nil {
                    newRule = ""
                    isAddingRule = true
                } else {
                    addRule(to: project)
                }
            }
        }
        .padding(EdgeInsets(top: Theme.Space.x10, leading: Theme.Space.x12, bottom: Theme.Space.x12, trailing: Theme.Space.x12))
    }

    /// OQ #40: what "Always allow in this project" saved; each run of a task may do these without asking.
    @ViewBuilder
    private func allowed(in project: Project) -> some View {
        let all = state.allowsAll(in: project.folder)
        settingsToggle("Tasks may run anything without asking", all ? "Any command and any file, except specs/ and .mel/. A task can also push, delete or install." : "Off: a command or file outside the task’s rules asks first.",
               Binding(get: { all }, set: { state.setAllowsAll($0, in: project.folder) }))
        if !all {
            settingsSeparator
            allowedRules(in: project)
        }
    }

    private func allowedRules(in project: Project) -> some View {
        let rules = state.allowedRules(of: project)
        return VStack(alignment: .leading, spacing: Theme.Space.x8) {
            Text("Allowed while building").textStyle(Theme.Text.body)
            Text(rules.isEmpty ? "Nothing yet. When a task asks to run a command, Always allow in this project adds it here."
                 : "Saved in .mel/allowed.txt. Tasks run these without asking.")
                .textStyle(Theme.Text.captionLoose)
                .foregroundStyle(Theme.Colors.secondaryLabel)
            ForEach(rules, id: \.self) { rule in
                HStack(alignment: .top, spacing: Theme.Space.x8) {
                    Text(AllowedRule.label(rule)).textStyle(Theme.Text.codeCaptionLoose).frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Task { do { try await state.disallow(rule, in: project) } catch { self.error = error.localizedDescription } }
                    } label: {
                        DesignIcon(glyph: .close, size: Theme.Size.readyCheck, weight: 2)
                            .foregroundStyle(Theme.Colors.secondaryLabel)
                            .frame(width: Theme.Size.ruleRemove, height: Theme.Size.ruleRemove)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop allowing: \(AllowedRule.label(rule))")
                }
                .padding(.vertical, Theme.Space.x6)
                .padding(.horizontal, Theme.Space.x8)
                .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.code))
            }
        }
        .padding(EdgeInsets(top: Theme.Space.x10, leading: Theme.Space.x12, bottom: Theme.Space.x12, trailing: Theme.Space.x12))
    }

    private func knows(_ project: Project, isReading: Bool) -> String {
        if isReading { return "Reading the project now, about a minute. Nothing waits for it." }
        if let error = state.contextErrors[project.id] { return error }
        return project.hasContext ? "product, architecture · in specs/project/" : "Not read yet. Mel reads it once, in the background."
    }

    private func addRule(to project: Project) {
        let rule = (newRule ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        newRule = nil
        guard !rule.isEmpty else { return }
        Task { do { try await state.addRule(rule, to: project) } catch { self.error = error.localizedDescription } }
    }
}

#Preview("Project read") {
    ProjectSettingsSheet(project: PreviewData.project).environment(PreviewData.appState([], contexts: [PreviewData.project.id: PreviewData.context]))
}

#Preview("Reading the project") {
    ProjectSettingsSheet(project: PreviewData.habitTracker).environment(PreviewData.appState([], projects: [PreviewData.habitTracker], readingContext: [PreviewData.habitTracker.id]))
}

#Preview("Not read yet") {
    ProjectSettingsSheet(project: PreviewData.habitTracker).environment(PreviewData.appState([], projects: [PreviewData.habitTracker]))
}

#Preview("Tasks may run anything") {
    let state = PreviewData.appState([], contexts: [PreviewData.project.id: PreviewData.context])
    state.setAllowsAll(true, in: PreviewData.project.folder)
    return ProjectSettingsSheet(project: PreviewData.project).environment(state)
}
