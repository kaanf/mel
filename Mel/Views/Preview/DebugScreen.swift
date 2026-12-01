#if DEBUG
import SwiftUI
import MelSpec

/// Debug builds only: `-screen <name>` opens one fixture state in the main window (design size
/// 1280 × 800), so it can be captured and compared with its `.dc.html`.
enum DebugScreen: String, CaseIterable {
    case start, noAgent, new, newEmpty, ready, building, buildWorking, buildChanged, buildUnplaced, buildRun, buildQuestion, buildAsk, buildReport, buildStopped, buildTaskError, buildNoCommit, buildBlocked, built, settings, specsSettings, board, boardAsking, boardWaiting, boardWriting, boardStopped, boardUnplaced, boardChanged, boardEdited, startGitHub, startSignIn, startNoGitHub, buildPR, buildPRReady, buildPRFailed, buildMerged, builtInMel, mergeConflict, conflictResolved, mergedLocally, tellCompose, tellWorking, tellReview, tellUnplaced, projectSpec, newSplit, diagram, sendTasks, buildTesting, buildTested, buildTry, settingsTests, projectWriting, projectFeatures, featureAsking, featureDone

    /// The Tell Mel panel opens by itself on these (V2-24 to V2-27); `review` shows the last change.
    var opensTell: (open: Bool, review: Bool) {
        switch self {
        case .tellCompose, .tellWorking, .tellUnplaced: (true, false)
        case .tellReview: (true, true)
        default: (false, false)
        }
    }

    static var current: DebugScreen? {
        UserDefaults.standard.string(forKey: "screen").flatMap(DebugScreen.init(rawValue:))
    }

    private static func pullRequest(_ session: SpecSession) -> AppState {
        PreviewData.appState([session.spec] + PreviewData.others, sessions: [session], github: .signedIn("kaanf"), remotes: PreviewData.remotes)
    }

    /// V2-45: Codex writes the tests.
    private static var codexTests: AppState {
        let state = PreviewData.appState([])
        state.testAgent = .codex
        state.codex = .ready(executable: URL(filePath: "/opt/homebrew/bin/codex"), version: "0.172.0")
        return state
    }

    var state: AppState {
        switch self {
        case .start: PreviewData.appState([], projects: [], foundRepositories: PreviewData.repositories)
        case .noAgent: PreviewData.appState([], agent: .missing, projects: [], foundRepositories: PreviewData.repositories)
        case .new, .newEmpty, .newSplit: PreviewData.appState(PreviewData.others)
        case .ready: PreviewData.appState([PreviewData.done] + PreviewData.others, sessions: [PreviewData.doneSession])
        case .building: PreviewData.appState([PreviewData.buildingSession.spec] + PreviewData.others, sessions: [PreviewData.buildingSession])
        case .buildWorking: PreviewData.appState([PreviewData.buildTellingSession.spec], sessions: [PreviewData.buildTellingSession])
        case .buildChanged: PreviewData.appState([PreviewData.buildChangedSession.spec], sessions: [PreviewData.buildChangedSession])
        case .buildUnplaced: PreviewData.appState([PreviewData.buildUnplacedSession.spec], sessions: [PreviewData.buildUnplacedSession])
        case .buildRun: PreviewData.appState([PreviewData.buildRunSession.spec], sessions: [PreviewData.buildRunSession])
        case .buildQuestion: PreviewData.appState([PreviewData.buildQuestionSession.spec], sessions: [PreviewData.buildQuestionSession])
        case .buildAsk: PreviewData.appState([PreviewData.buildAskSession.spec], sessions: [PreviewData.buildAskSession])
        case .buildReport: PreviewData.appState([PreviewData.buildReportSession.spec], sessions: [PreviewData.buildReportSession])
        case .buildStopped: PreviewData.appState([PreviewData.buildStoppedSession.spec], sessions: [PreviewData.buildStoppedSession])
        case .buildTaskError: PreviewData.appState([PreviewData.buildTaskErrorSession.spec], sessions: [PreviewData.buildTaskErrorSession])
        case .buildNoCommit: PreviewData.appState([PreviewData.buildNoCommitSession.spec], sessions: [PreviewData.buildNoCommitSession])
        case .buildBlocked: PreviewData.appState([PreviewData.buildBlockedSession.spec], sessions: [PreviewData.buildBlockedSession])
        case .built: PreviewData.appState([PreviewData.builtSession.spec] + PreviewData.others, sessions: [PreviewData.builtSession])
        case .settings: PreviewData.appState([])
        case .settingsTests: Self.codexTests
        case .buildTesting: PreviewData.appState([PreviewData.buildTestingSession.spec], sessions: [PreviewData.buildTestingSession])
        case .buildTested: PreviewData.appState([PreviewData.buildTestedRunSession.spec], sessions: [PreviewData.buildTestedRunSession])
        case .buildTry: PreviewData.appState([PreviewData.buildTestedReportSession.spec], sessions: [PreviewData.buildTestedReportSession])
        case .specsSettings: PreviewData.appState([], contexts: [PreviewData.project.id: PreviewData.context])
        case .board: PreviewData.appState([PreviewData.board] + PreviewData.others, sessions: [PreviewData.boardSession])
        case .boardAsking: PreviewData.appState([PreviewData.boardAsking], sessions: [PreviewData.boardAskingSession])
        case .boardWaiting: PreviewData.appState([PreviewData.boardWaiting], sessions: [PreviewData.boardWaitingSession])
        case .projectWriting: PreviewData.appState([PreviewData.projectWritingSession.spec], sessions: [PreviewData.projectWritingSession])
        case .projectFeatures: PreviewData.appState([PreviewData.projectSession.spec], contexts: [PreviewData.project.id: PreviewData.projectContext], sessions: [PreviewData.projectSession])
        case .featureAsking: PreviewData.featureState
        case .featureDone: PreviewData.featureDoneState(nil)
        case .boardWriting: PreviewData.appState([PreviewData.boardWritingSession.spec] + PreviewData.others, sessions: [PreviewData.boardWritingSession])
        case .boardStopped: PreviewData.appState([PreviewData.boardStopped], sessions: [PreviewData.boardStoppedSession])
        case .boardUnplaced: PreviewData.appState([PreviewData.boardUnplaced], sessions: [PreviewData.boardUnplacedSession])
        case .boardChanged: PreviewData.appState([PreviewData.boardChangedSession.spec], sessions: [PreviewData.boardChangedSession])
        case .startGitHub: PreviewData.appState([], projects: [], foundRepositories: PreviewData.repositories, github: .signedIn("kaanf"), githubRepos: PreviewData.githubRepos)
        case .startSignIn: PreviewData.appState([], projects: [], foundRepositories: PreviewData.repositories, github: .signingIn(code: "5C2F-81AD"))
        case .startNoGitHub: PreviewData.appState([], projects: [], foundRepositories: PreviewData.repositories, github: .missing)
        case .buildPR: Self.pullRequest(PreviewData.pullRequestChecking)
        case .buildPRReady: Self.pullRequest(PreviewData.pullRequestReady)
        case .buildPRFailed: Self.pullRequest(PreviewData.pullRequestFailed)
        case .buildMerged: Self.pullRequest(PreviewData.pullRequestMerged)
        case .builtInMel: PreviewData.appState([PreviewData.builtInMelSession.spec], sessions: [PreviewData.builtInMelSession])
        case .mergeConflict: PreviewData.appState([PreviewData.mergeConflictSession.spec], sessions: [PreviewData.mergeConflictSession])
        case .conflictResolved: PreviewData.appState([PreviewData.conflictResolvedSession.spec], sessions: [PreviewData.conflictResolvedSession])
        case .mergedLocally: PreviewData.appState([PreviewData.mergedLocallySession.spec], sessions: [PreviewData.mergedLocallySession])
        case .tellCompose: PreviewData.appState([PreviewData.tellComposeSession.spec], sessions: [PreviewData.tellComposeSession])
        case .tellWorking: PreviewData.appState([PreviewData.tellWorkingSession.spec], sessions: [PreviewData.tellWorkingSession])
        case .tellReview: PreviewData.appState([PreviewData.tellReviewSession.spec], sessions: [PreviewData.tellReviewSession])
        case .tellUnplaced: PreviewData.appState([PreviewData.boardUnplaced], sessions: [PreviewData.boardUnplacedSession])
        case .sendTasks: PreviewData.appState([PreviewData.done] + PreviewData.others, sessions: [PreviewData.doneSession], github: .signedIn("kaanf"), remotes: PreviewData.remotes)
        case .diagram: PreviewData.appState([PreviewData.board] + PreviewData.others, sessions: [PreviewData.boardSession])
        case .projectSpec: PreviewData.appState([PreviewData.projectSpecSession.spec], sessions: [PreviewData.projectSpecSession])
        case .boardEdited: PreviewData.appState([PreviewData.boardEditedSession.spec], sessions: [PreviewData.boardEditedSession])
        }
    }
}
#endif
