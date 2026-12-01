import SwiftUI
import MelSpec
import UniformTypeIdentifiers

/// The V2 sidebar (drawn on V2-1, V2-2, V2-3): the project, its specs in one list (Needs you,
/// Building, Done), New and the agent's status. Settings › Specs can list the open spec's files under it (V2-5).
struct SidebarView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openSettings) private var openSettings
    @AppStorage("settingsTab") private var settingsTab = SettingsView.Pane.agents
    @AppStorage("showSidebarFiles") private var showsFiles = false
    @Binding var isShowingNew: Bool
    /// The file open in the board's center.
    @Binding var openFile: BoardFile?
    @FocusState private var isFocused: Bool
    @State private var isAdding = false
    /// A missing project being located.
    @State private var locating: URL?
    @State private var error: String?
    /// The spec being renamed, and the name typed so far.
    @State private var renaming: Spec.ID?
    @State private var newName = ""
    /// The project waiting for "Move to Trash" to be confirmed.
    @State private var trashing: Project?
    /// GH-3: the project being connected to GitHub.
    @State private var connecting: Project?
    /// The project whose Project Settings… sheet is open.
    @State private var configuring: Project?

    private var project: Project? { state.currentProject }
    private var specs: [Spec] { project.map(state.specs) ?? [] }
    private var selection: Spec.ID? { isShowingNew ? nil : state.selection }

    /// One list, no group headers: a window holds one project with a few specs, so the dot and the
    /// note under the name tell the state. Needs you first, then Building, then Done.
    private var listed: [Spec] {
        let order: [BuildState?] = [nil, .building, .done]
        let linked = Set(features?.features.compactMap(\.spec) ?? [])
        return order.flatMap { build in specs.filter { $0.build == build } }
            .filter { $0.id != projectSpec?.id && !linked.contains("specs/\($0.folder.lastPathComponent)/") }
    }

    /// V3-1: a New project's spec once its questions are answered; the sidebar then lists it and its features.
    private var projectSpec: Spec? { specs.first { $0.size == .project && $0.stage != .discovery } }
    private var features: FeatureList? {
        guard projectSpec != nil, let project, let text = state.contexts[project.id]?.features, !text.isEmpty else { return nil }
        return FeatureList.parse(text)
    }

    var body: some View {
        VStack(spacing: 0) {
            projectButton
                .padding(EdgeInsets(top: Theme.Size.sidebarTop, leading: Theme.Space.x8, bottom: Theme.Space.x8, trailing: Theme.Space.x8))
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.x1) {
                    if let projectSpec { projectSection(projectSpec) }
                    if specs.isEmpty {
                        Text("No specs yet")
                            .textStyle(Theme.Text.callout)
                            .foregroundStyle(Theme.Colors.emptyGroup)
                            .padding(.vertical, Theme.Space.x2)
                            .padding(.horizontal, Theme.Space.x8)
                    }
                    ForEach(listed) { spec in
                        row(spec)
                        if showsFiles, selection == spec.id, spec.stage == .board { files(of: spec) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: Theme.Space.x6, leading: Theme.Space.x8, bottom: Theme.Space.x8, trailing: Theme.Space.x8))
                // A new spec, one moving to Building or Done, the file rows opening under the selected one.
                .animation(.board, value: specs.map { $0.id.uuidString + ($0.build?.rawValue ?? "") })
                .animation(.board, value: selection)
                .animation(.board, value: showsFiles)
            }
            .scrollIndicators(.never)
            footer
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(.upArrow) { move(by: -1) }
        .onKeyPress(.downArrow) { move(by: 1) }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toolbar(removing: .sidebarToggle)
        .fileImporter(isPresented: Binding(get: { isAdding || locating != nil }, set: { if !$0 { isAdding = false; locating = nil } }), allowedContentTypes: [.folder]) { result in
            guard case .success(let folder) = result else { return }
            do {
                if let missing = locating { try state.locate(missing, at: folder) } else { try state.startProject(folder) }
                state.selection = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
        .confirmationDialog("Move \(trashing?.name ?? "") to the Trash?", isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } }), presenting: trashing) { project in
            Button("Move to Trash", role: .destructive) {
                Task {
                    do { try await state.trashProject(project) } catch { self.error = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { project in
            Text("The whole folder goes to the Trash, code and specs included: \(project.folder.path). You can put it back from the Trash.")
        }
        .sheet(item: $connecting) { ConnectRepoSheet(project: $0) }
        .sheet(item: $configuring) { ProjectSettingsSheet(project: $0) }
        .alert("Something Went Wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
        } message: {
            Text(error ?? "")
        }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let renaming { state.session(for: renaming).setName(newName) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The name Mel shows for this spec. Its folder keeps its name.")
        }
    }

    // MARK: Project

    private var projectButton: some View {
        Menu {
            ForEach(state.projects) { other in
                Toggle(other.name, isOn: Binding(get: { other.id == project?.id }, set: { _ in
                    state.projectID = other.id
                    state.selection = nil
                }))
            }
            ForEach(state.missingFolders, id: \.self) { folder in
                Button("Locate \(folder.lastPathComponent)…") { locating = folder }
            }
            Divider()
            Button("Add Project…") { isAdding = true }
            if let project {
                Button("\(project.name) Settings…") { configuring = project }
                if let repo = state.remotes[project.id] {
                    Button("Open \(repo) on GitHub") { state.openOnGitHub(project) }
                } else {
                    Button("Connect to GitHub…") { connecting = project }
                }
                Button("Remove \(project.name) from the List") { state.removeProject(project) }
                Button("Move \(project.name) to Trash…") { trashing = project }
                    .disabled(state.isAgentBusy || state.readingContext.contains(project.id))
            }
            ForEach(state.missingFolders, id: \.self) { folder in
                Button("Remove \(folder.lastPathComponent) from the List") { state.removeMissing(folder) }
            }
        } label: {
            HStack(spacing: Theme.Space.x8) {
                Text((project?.name.first.map(String.init) ?? "?").uppercased())
                    .textStyle(Theme.Text.tileLetter)
                    .foregroundStyle(Theme.Colors.projectTileText)
                    .frame(width: Theme.Size.projectTile, height: Theme.Size.projectTile)
                    .background(Theme.Colors.projectTile, in: RoundedRectangle(cornerRadius: Theme.Radius.field))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(project?.name ?? "No project").textStyle(Theme.Text.sidebarProject).lineLimit(1).truncationMode(.tail)
                    Text(projectNote).textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DesignIcon(glyph: .popUp, size: Theme.Size.popUpHeight, weight: 1.6)
                    .frame(width: Theme.Size.popUpWidth)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
            }
            .foregroundStyle(Theme.Colors.label)
            .padding(.vertical, Theme.Space.x6)
            .padding(.horizontal, Theme.Space.x8)
            .frame(minHeight: Theme.Size.projectButton)
            .surface(Theme.Colors.background, .sidebarButton, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.box))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(project?.folder.path(percentEncoded: false).abbreviatingHome ?? "")
        .accessibilityLabel("Project: \(project?.name ?? "none"). \(projectNote)")
    }

    private var projectNote: String {
        guard let project else { return "Add or locate a project" }
        if state.readingContext.contains(project.id) { return "Mel is reading this project" }
        if let features {
            let mvp = features.mvpCount ?? features.features.count
            return "Project spec · \(features.features.prefix(mvp).filter { $0.state == .done }.count) of \(mvp) features"
        }
        if project.hasContext { return "Mel knows this project" }
        return state.contextErrors[project.id] != nil ? "Couldn’t read the project" : "Not read yet"
    }

    // MARK: Project spec and features (V3-1)

    private func projectSection(_ projectSpec: Spec) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            VStack(alignment: .leading, spacing: Theme.Space.x1) {
                Button { select(projectSpec.id) } label: {
                    Text("Project spec")
                        .textStyle(Theme.Text.captionBold)
                        .foregroundStyle(selection == projectSpec.id && openFile == nil ? Theme.Colors.label : Theme.Colors.secondaryLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(EdgeInsets(top: 0, leading: Theme.Space.x8, bottom: Theme.Space.x2, trailing: Theme.Space.x8))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help("The project spec and its features")
                ForEach([DocKind.product, .architecture, .experience], id: \.self) { kind in
                    projectFileRow(kind.title, file: .doc(kind), of: projectSpec, state: projectSpec.fileState(kind))
                }
                projectFileRow("Decisions", file: .decisions, of: projectSpec, state: projectSpec.isReady ? .ready : nil)
            }
            VStack(alignment: .leading, spacing: Theme.Space.x1) {
                Text(features.map { list in
                    let mvp = list.mvpCount ?? list.features.count
                    return "Features · \(list.features.prefix(mvp).filter { $0.state == .done }.count) of \(mvp) done"
                } ?? "Features")
                    .textStyle(Theme.Text.captionBold)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .padding(EdgeInsets(top: 0, leading: Theme.Space.x8, bottom: Theme.Space.x2, trailing: Theme.Space.x8))
                    .accessibilityAddTraits(.isHeader)
                if let features {
                    ForEach(Array(features.features.enumerated()), id: \.offset) { i, feature in
                        featureRow(feature, at: i, in: features, projectSpec: projectSpec)
                    }
                }
            }
        }
        .padding(.bottom, Theme.Space.x12)
    }

    private func projectFileRow(_ name: String, file: BoardFile, of projectSpec: Spec, state fileState: FileState?) -> some View {
        let isOpen = selection == projectSpec.id && openFile == file
        return Button {
            select(projectSpec.id)
            // The selection change closes any open file first.
            Task { openFile = file }
        } label: {
            HStack(spacing: Theme.Space.x8) {
                DesignIcon(glyph: .file, size: Theme.Size.paperclipIcon).foregroundStyle(Theme.Colors.secondaryLabel)
                Text(name).textStyle(Theme.Text.body).frame(maxWidth: .infinity, alignment: .leading)
                if let fileState { FileStateDot(state: fileState) }
            }
            .foregroundStyle(Theme.Colors.label)
            .padding(.vertical, Theme.Space.x4)
            .padding(.horizontal, Theme.Space.x8)
            .frame(minHeight: Theme.Size.sidebarProjectFileRow)
            .background { if isOpen { RoundedRectangle(cornerRadius: Theme.Radius.row).fill(Theme.Colors.selectionFill) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(fileState == .waiting)
        .accessibilityLabel(fileState.map { "\(name), \($0.word)" } ?? name)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    /// A FEATURES.md entry: its spec when it has one, else the project spec's list.
    private func featureRow(_ feature: FeatureList.Feature, at i: Int, in list: FeatureList, projectSpec: Spec) -> some View {
        let linked = feature.spec.flatMap { link in specs.first { "specs/\($0.folder.lastPathComponent)/" == link } }
        let isSelected = linked.map { $0.id == selection } ?? false
        let isLater = i >= (list.mvpCount ?? list.features.count)
        // V3-3: merged, the project spec not updated yet.
        let isBuilt = feature.state == .building && linked.map { $0.mergedInto != nil || $0.pullRequest?.merged == true } == true
        let note: String = switch feature.state {
        case .done: "Done"
        case .building where isBuilt: "Built · update the project spec"
        case .building: linked.map { "Building · \($0.sidebarNote)" } ?? "Building"
        case .writing: linked.map { "Planning · \($0.sidebarNote)" } ?? "Planning"
        case .planned: i == list.next ? "Next" : isLater ? "Later" : "Planned"
        }
        let dot: StatusDot.Style = switch feature.state {
        case .done: .filled(Theme.Colors.success)
        case .building where isBuilt: .filled(Theme.Colors.success)
        case .building: .ring(Theme.Colors.accent)
        case .writing: .filled(Theme.Colors.drafting)
        case .planned: .dashed
        }
        return Button { select(linked?.id ?? projectSpec.id) } label: {
            HStack(spacing: Theme.Space.x8) {
                StatusDot(style: dot)
                VStack(alignment: .leading, spacing: 0) {
                    Text(feature.title).textStyle(isSelected ? Theme.Text.bodyMedium : Theme.Text.body).lineLimit(1).truncationMode(.tail)
                    Text(note).textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(isLater ? Theme.Colors.secondaryLabel : Theme.Colors.label)
            .padding(.vertical, Theme.Space.x3)
            .padding(.horizontal, Theme.Space.x8)
            .frame(minHeight: Theme.Size.sidebarFeatureRow)
            .background { if isSelected { RoundedRectangle(cornerRadius: Theme.Radius.row).fill(Theme.Colors.selectionFill) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel("\(feature.title), \(note)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Specs

    private func row(_ spec: Spec) -> some View {
        let isSelected = selection == spec.id
        return Button {
            select(spec.id)
        } label: {
            HStack(spacing: Theme.Space.x8) {
                spec.sidebarDot
                VStack(alignment: .leading, spacing: 0) {
                    Text(spec.name).textStyle(isSelected ? Theme.Text.bodyMedium : Theme.Text.body).lineLimit(1).truncationMode(.tail)
                    Text(spec.sidebarNote).textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel).lineLimit(1)
                        .contentTransition(.opacity)
                        .animation(.board, value: spec.sidebarNote)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Theme.Colors.label)
            .padding(.vertical, Theme.Space.x4)
            .padding(.horizontal, Theme.Space.x8)
            .frame(minHeight: Theme.Size.specRow)
            .background {
                if isSelected { RoundedRectangle(cornerRadius: Theme.Radius.row).fill(Theme.Colors.selectionFill) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel("\(spec.name), \(spec.sidebarNote)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .transition(.opacity)
        .contextMenu {
            Button("Rename…") {
                newName = spec.name
                renaming = spec.id
            }
            if spec.stage == .done {
                // Mel can't see the coding agent work: the user moves a built spec on.
                if spec.build != .building { Button("Move to Building") { state.session(for: spec.id).setBuild(.building) } }
                if spec.build != .done { Button("Mark as Done") { state.session(for: spec.id).setBuild(.done) } }
                Divider()
            }
            Button("Remove from List") { state.removeFromLibrary(spec.id) }
        }
    }

    /// The open spec's Markdown files (Settings › Specs › Show spec files in the sidebar).
    private func files(of spec: Spec) -> some View {
        VStack(spacing: Theme.Space.x1) {
            ForEach(spec.size.files, id: \.self) { kind in
                fileRow(.doc(kind), state: spec.fileState(kind))
                    .disabled(spec.fileState(kind) == .waiting && spec.halted?.file != kind)   // not started yet
            }
            fileRow(.decisions, state: nil)
        }
        .padding(EdgeInsets(top: Theme.Space.x2, leading: Theme.Space.x22, bottom: Theme.Space.x4, trailing: 0))
        .transition(.drop)
    }

    private func fileRow(_ file: BoardFile, state: FileState?) -> some View {
        Button { openFile = file } label: {
            HStack(spacing: Theme.Space.x6) {
                Text(file.name).textStyle(Theme.Text.codeCaption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if let state { FileStateDot(state: state) }
            }
            .foregroundStyle(Theme.Colors.bodyLabel)
            .padding(.horizontal, Theme.Space.x8)
            .frame(height: Theme.Size.sidebarFileRow)
            .background {
                if openFile == file { RoundedRectangle(cornerRadius: Theme.Radius.code).fill(Theme.Colors.selectionFill) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel(state.map { "\(file.name), \($0.word)" } ?? file.name)
        .accessibilityAddTraits(openFile == file ? .isSelected : [])
    }

    private func select(_ id: Spec.ID) {
        state.selection = id
        isShowingNew = false
        isFocused = true
    }

    /// ↑/↓ through the rows as listed.
    private func move(by step: Int) -> KeyPress.Result {
        let order = listed.map(\.id)
        guard !order.isEmpty else { return .ignored }
        let index = selection.flatMap(order.firstIndex).map { min(max($0 + step, 0), order.count - 1) } ?? 0
        select(order[index])
        return .handled
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: Theme.Space.x8) {
            Button { isShowingNew = true } label: {
                HStack(spacing: Theme.Space.x6) {
                    Text("New").textStyle(isShowingNew ? Theme.Text.bodyBold : Theme.Text.bodyMedium)
                    Text("⌘N").textStyle(Theme.Text.caption).foregroundStyle(isShowingNew ? Theme.Colors.likely : Theme.Colors.secondaryLabel)
                }
                .foregroundStyle(isShowingNew ? Theme.Colors.likely : Theme.Colors.label)
                .frame(maxWidth: .infinity)
                .frame(height: Theme.Size.sidebarNew)
                .surface(isShowingNew ? Theme.Colors.newActiveFill : Theme.Colors.background, isShowingNew ? .init() : .sidebarButton, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.row))
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityLabel("New")
            Button {
                settingsTab = .agents
                openSettings()
            } label: {
                HStack(spacing: Theme.Space.x6) {
                    Circle().fill(agentColor).frame(width: Theme.Size.topicDot, height: Theme.Size.topicDot)
                    Text(agentLine).textStyle(Theme.Text.caption).foregroundStyle(Theme.Colors.secondaryLabel).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, Theme.Space.x4)
                .padding(.trailing, Theme.Size.sidebarAgentLine)
                .frame(height: Theme.Size.sidebarAgentLine)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("Open Settings › Agents")
            .overlay(alignment: .trailing) {
                Button { openSettings() } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: Theme.Size.sidebarGear))
                        .foregroundStyle(Theme.Colors.secondaryLabel)
                        .frame(width: Theme.Size.sidebarAgentLine, height: Theme.Size.sidebarAgentLine)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help("Settings (⌘,)")
                .accessibilityLabel("Settings")
            }
        }
        .padding(Theme.Space.x10)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.Colors.separatorLight).frame(height: Theme.Size.hairline)
        }
    }

    /// The open spec's usage limit shows here too, as drawn on V2-5.
    private var hitLimit: Bool {
        guard state.agent.isReady, let spec = specs.first(where: { $0.id == selection }), case .usageLimit = spec.halted?.reason else { return false }
        return true
    }

    private var agentLine: String { "Claude Code · " + (hitLimit ? "Usage limit" : state.agent.word) }

    private var agentColor: Color {
        if hitLimit { return Theme.Colors.caution }
        switch state.agent {
        case .ready: return Theme.Colors.success
        case .checking: return Theme.Colors.tertiary
        default: return Theme.Colors.caution
        }
    }
}

extension Spec {
    /// The line under a spec's name in the sidebar: what it waits for, or what Mel is doing.
    var sidebarNote: String {
        switch build {
        case .building:
            if let asking = runs?.first(where: { $0.value.question != nil })?.key { return "Task \(asking) asks a question" }
            let done = runs?.values.count { $0.state == .done } ?? 0
            return taskCount.map { "Task \(min($0, done + 1)) of \($0)" } ?? "Building with Claude Code"
        case .done:
            // Checks and merges on GitHub aren't read here: the note says only what Mel did.
            if let pullRequest { return pullRequest.merged ? "Merged · #\(pullRequest.number)" : "Pull request #\(pullRequest.number)" }
            return "First version built"
        case nil: break
        }
        if let halted { return halted.reason == .user ? "Paused" : "Agent stopped" }
        if stage == .discovery {
            let asked = questions.filter { $0.round == .intake }
            guard let open = asked.firstIndex(where: { $0.answer == nil }) else { return "Reading your idea" }
            return "Question \(open + 1) of \(asked.count)"
        }
        if size == .project, isReady { return "Project spec ready" }
        if stage == .done || isReady { return "Ready to build" }
        if docs.values.contains(.edited) { return builtOnEdit.isEmpty ? "Edited by you" : "\(builtOnEdit.count) \(builtOnEdit.count == 1 ? "file" : "files") to update" }
        if unplacedChange != nil { return "Rewrite or cancel?" }
        let open = openCards.count
        if open > 0 { return "\(open) \(open == 1 ? "question" : "questions")" }
        if let next = size.files.first(where: { !written.contains($0) }) { return "Writing \(next.fileName)" }
        return analyze == .stale ? "Check didn’t finish" : "Checking the files"
    }

    /// Needs you: blue dot (#C93400 while stopped). Building: blue ring. Done: green dot.
    @ViewBuilder var sidebarDot: some View {
        switch build {
        case .building: StatusDot(style: .ring(Theme.Colors.accent))
        case .done: StatusDot(style: .filled(Theme.Colors.success))
        case nil: StatusDot(style: .filled(halted != nil && halted?.reason != .user ? Theme.Colors.caution : Theme.Colors.accent))
        }
    }
}

#Preview("Needs you, building, done") {
    @Previewable @State var isShowingNew = false
    @Previewable @State var openFile: BoardFile?
    NavigationSplitView {
        SidebarView(isShowingNew: $isShowingNew, openFile: $openFile)
    } detail: {
        Theme.Colors.background
    }
    .environment(PreviewData.appState(PreviewData.library))
    .frame(width: 900, height: 600)
}

#Preview("New, no specs") {
    @Previewable @State var isShowingNew = true
    @Previewable @State var openFile: BoardFile?
    NavigationSplitView {
        SidebarView(isShowingNew: $isShowingNew, openFile: $openFile)
    } detail: {
        Theme.Colors.background
    }
    .environment(PreviewData.appState([]))
    .frame(width: 900, height: 600)
}

#Preview("Stopped, usage limit") {
    @Previewable @State var isShowingNew = false
    @Previewable @State var openFile: BoardFile?
    NavigationSplitView {
        SidebarView(isShowingNew: $isShowingNew, openFile: $openFile)
    } detail: {
        Theme.Colors.background
    }
    .environment(PreviewData.appState([PreviewData.boardStopped]))
    .frame(width: 900, height: 600)
}

#Preview("Missing project") {
    @Previewable @State var isShowingNew = false
    @Previewable @State var openFile: BoardFile?
    NavigationSplitView {
        SidebarView(isShowingNew: $isShowingNew, openFile: $openFile)
    } detail: {
        Theme.Colors.background
    }
    .environment(PreviewData.appState([], projects: [], missing: [URL(filePath: "/Users/me/Developer/old-portfolio")]))
    .frame(width: 900, height: 600)
}
