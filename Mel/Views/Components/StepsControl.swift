import SwiftUI

/// Idea › Plan › Build (FLOW.md › V2 · One whole): where the spec is, in the header of New, the board
/// and Build. Done steps show a green check, the current one is raised with a blue badge, later ones are
/// grey. A step with an action goes there: Plan on Build reopens the board, Build on the board returns.
struct StepsControl: View {
    enum Step: Int, CaseIterable {
        case idea, plan, build

        var label: String {
            switch self {
            case .idea: "Idea"
            case .plan: "Plan"
            case .build: "Build"
            }
        }
    }

    let current: Step
    /// Steps the user can go to, and what that does.
    var actions: [Step: () -> Void] = [:]

    var body: some View {
        // Badges only when the column is too narrow for the words, gone when too narrow for those:
        // never squeezed, and it never raises the window's minimum width.
        ViewThatFits(in: .horizontal) {
            track(labels: true)
            track(labels: false)
            Color.clear.frame(width: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Steps")
    }

    private func track(labels: Bool) -> some View {
        HStack(spacing: Theme.Space.x2) {
            ForEach(Step.allCases, id: \.self) { step in item(step, label: labels) }
        }
        .padding(Theme.Size.stepsInset)
        .frame(height: Theme.Size.stepsTrack)
        .fixedSize()
        .background(Theme.Colors.chipFill, in: Capsule())
    }

    @ViewBuilder
    private func item(_ step: Step, label showsLabel: Bool) -> some View {
        let isCurrent = step == current
        let label = HStack(spacing: Theme.Space.x6) {
            badge(step)
            if showsLabel { Text(step.label).textStyle(isCurrent ? Theme.Text.calloutBold : Theme.Text.callout) }
        }
        .foregroundStyle(isCurrent ? Theme.Colors.label : Theme.Colors.bodyLabel)
        .padding(EdgeInsets(top: 0, leading: Theme.Space.x5, bottom: 0, trailing: showsLabel ? Theme.Space.x12 : Theme.Space.x5))
        .frame(height: Theme.Size.stepsItem)
        .background {
            if isCurrent { Color.clear.surface(Theme.Colors.segmentFill, .segmentSelected, in: Capsule()) }
        }
        .contentShape(Capsule())
        if let action = actions[step], !isCurrent {
            Button(action: action) { label }
                .buttonStyle(.plain)
                .accessibilityLabel(step.label)
        } else {
            label
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(step.label + (isCurrent ? ", current step" : step.rawValue < current.rawValue ? ", done" : ", not open yet"))
        }
    }

    private func badge(_ step: Step) -> some View {
        let isCurrent = step == current, isDone = step.rawValue < current.rawValue
        return Text(isDone ? "✓" : "\(step.rawValue + 1)")
            .textStyle(Theme.Text.stepsBadge)
            .foregroundStyle(isCurrent || isDone ? Theme.Colors.onAccent : Theme.Colors.secondaryLabel)
            .frame(width: Theme.Size.stepsBadge, height: Theme.Size.stepsBadge)
            .background(isCurrent ? Theme.Colors.accent : isDone ? Theme.Colors.success : Theme.Colors.selectionFill, in: Circle())
            .accessibilityHidden(true)
    }
}

#Preview("New") { StepsControl(current: .idea).padding() }
#Preview("Board") { StepsControl(current: .plan, actions: [.build: {}]).padding() }
#Preview("Build") { StepsControl(current: .build, actions: [.plan: {}]).padding() }
