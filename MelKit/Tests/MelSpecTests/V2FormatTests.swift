import Foundation
import Testing
@testable import MelSpec

struct V2FormatTests {
    @Test func intakeDecodesAllQuestionsAtOnce() throws {
        let reply = """
        ```json
        {"coverage":[{"label":"Goal","state":"covered"},{"label":"Payments","state":"notYet"}],
         "questions":[{"id":"payments","title":"How do members pay?","why":"Shapes checkout.","shapes":"requirements",
                       "options":[{"label":"Class packs","note":"From your idea","suggested":true},{"label":"At the desk"}]},
                      {"id":"offline","title":"Should the schedule work offline?"}]}
        ```
        """
        let intake = try Intake.decode(reply, size: .feature)
        #expect(intake.coverage.map(\.label) == ["Goal", "Payments"])
        #expect(intake.questions.count == 2)
        #expect(intake.questions[0].options == [Option(label: "Class packs", note: "From your idea", suggested: true), Option(label: "At the desk", note: "")])
        #expect(intake.questions[1].shapes == .requirements)   // the size's first file
        #expect(intake.questions.allSatisfy { $0.round == .intake && $0.answer == nil })
    }

    @Test func intakeTopicLeftToTheDraftDecodesAsLater() throws {
        let intake = try Intake.decode(#"{"coverage":[{"label":"Edge cases","state":"later"}],"questions":[]}"#, size: .feature)
        #expect(intake.coverage.map(\.state) == [.later])
        #expect(intake.name == nil)
    }

    @Test func intakeNameIsTrimmedAndBlankIsNone() throws {
        #expect(try Intake.decode(#"{"name":" Climb Slots ","coverage":[],"questions":[]}"#, size: .product).name == "Climb Slots")
        #expect(try Intake.decode(#"{"name":"  ","coverage":[],"questions":[]}"#, size: .product).name == nil)
    }

    @Test func contradictionsDecodeAlsoInAJSONFence() throws {
        let reply = """
        Here is the check.

        ```json
        {"issues":[{"id":"c1","location":"REQUIREMENTS 1.3 · EXPERIENCE › Confirm booking","text":"12 hours against 24 hours.","ids":["1.3"],
                    "actions":[{"label":"Use 24 Hours","fix":"Change criterion 1.3 to 24 hours.","files":["requirements"]},
                               {"label":"Use 12 Hours","fix":"Change the copy to 12 hours.","files":["experience"]}]}]}
        ```
        """
        let found = try AnalyzeResult.contradictions(in: reply)
        #expect(found.map(\.id) == ["c1"])
        #expect(found[0].ids == ["1.3"])
        #expect(found[0].actions[1].files == [.experience])
        #expect(try AnalyzeResult.contradictions(in: #"{"issues":[]}"#).isEmpty)
        #expect(throws: (any Error).self) { try AnalyzeResult.contradictions(in: "The files agree.") }
    }

    /// state.json written by 0.4 holds the agent's whole result, every mark set.
    @Test func analysisSavedByEarlierVersionsDecodes() throws {
        let saved = #"{"stats":[{"value":"14 of 15","label":"requirements have a task"}],"issues":[],"coverage":[{"id":"2.2","text":"Studio cancels","screen":null,"architecture":"covered","task":"missing","test":"missing"}]}"#
        let result = try JSONDecoder().decode(AnalyzeResult.self, from: Data(saved.utf8))
        #expect(result.coverage[0].architecture == .covered)
        #expect(result.coverage[0].screen == nil)
    }

    @Test func moduleNotesInParenthesesAreDropped() {
        let context = ProjectContext(architecture: "## Modules\n\n- FocusTimer (executable CLI) — Sources/FocusTimer\n- Core — Sources/Core")
        #expect(context.modules.map(\.name) == ["FocusTimer", "Core"])
    }

    @Test func projectScanBecomesTheProjectSpec() throws {
        let scan = try ProjectScan.decode(##"Here: {"product":"P","tech":"# Tech\n\nSwift.\n\n## Build\n\n```sh\n# all\nswift build\n```","structure":"# Structure\n\nOne package.\n\n## Modules\n\n- Booking — `Sources/Booking`\n- Payments — Sources/Payments\n\n## Tests\n\n- Unit — Tests","principles":"# Principles\n\n- Small PRs"}"##)
        let context = scan.context
        #expect(context.architecture == "# Architecture\n\n## Stack\n\nSwift.\n\n### Build\n\n```sh\n# all\nswift build\n```\n\n## Structure\n\nOne package.\n\n## Modules\n\n- Booking — `Sources/Booking`\n- Payments — Sources/Payments\n\n## Tests\n\n- Unit — Tests\n\n## Rules\n\n- Small PRs\n")
        #expect(context.modules == [Module(name: "Booking", path: "Sources/Booking"), Module(name: "Payments", path: "Sources/Payments")])
        #expect(context.rules == ["Small PRs"])
        #expect(context.promptText.hasPrefix("### specs/project/PRODUCT.md\n\nP\n\n### specs/project/ARCHITECTURE.md\n\n# Architecture"))
        #expect(!context.promptText.contains("EXPERIENCE.md"))
    }

    @Test func featureListRoundTrips() {
        let text = """
            # Features

            ## 1. Account and sign-in · Done
            Players create an account and sign in with email.
            Spec: specs/account-and-sign-in/

            ## 2. Dynasty creation · Building
            A player founds a dynasty and picks a starting fief.
            Spec: specs/dynasty-creation/

            <!-- MVP line -->

            ## 3. Market and prices · Planned
            Players buy and sell goods at prices set by supply.
            Needs: 1, 2

            """
        let list = FeatureList.parse(text)
        #expect(list.features.map(\.state) == [.done, .building, .planned])
        #expect(list.features[2] == FeatureList.Feature(title: "Market and prices", summary: "Players buy and sell goods at prices set by supply.", needs: [1, 2]))
        #expect(list.features[0].spec == "specs/account-and-sign-in/")
        #expect(list.mvpCount == 2)
        #expect(list.markdown == text)
        // A title with a middle dot and no known state.
        #expect(FeatureList.parse("## 1. Maps · tiles").features.first?.title == "Maps · tiles")
    }

    /// V3-1: Move, Remove and Add renumber `Needs:` and keep the MVP line in place.
    @Test func featureListEditsRenumberNeeds() {
        var list = FeatureList(features: [
            .init(title: "Accounts", state: .done, summary: "A."),
            .init(title: "Market", summary: "B.", needs: [1]),
            .init(title: "Contracts", summary: "C.", needs: [2]),
            .init(title: "Heirs", summary: "D.", needs: [1, 3]),
        ], mvpCount: 3)
        list.move(0, by: 1)   // Done doesn't move
        #expect(list.features[0].title == "Accounts")
        list.move(2, by: 1)   // Contracts below the line, Heirs above it
        #expect(list.features.map(\.title) == ["Accounts", "Market", "Heirs", "Contracts"])
        #expect(list.features.map(\.needs) == [[], [1], [1, 4], [2]])
        #expect(list.mvpCount == 3)
        list.add("alliances")
        #expect(list.features.map(\.title) == ["Accounts", "Market", "Heirs", "Alliances", "Contracts"])
        #expect(list.features[2].needs == [1, 5])
        #expect(list.mvpCount == 4)
        list.remove(1)   // Market goes, and every Needs on it
        #expect(list.features.map(\.needs) == [[], [1, 4], [], []])
        #expect(list.mvpCount == 3)
        #expect(FeatureList.parse(list.markdown) == list)
    }

    /// OQ #58: a feature's ARCHITECTURE.md patches the project's; V3.md §5: it reads only its own entry.
    @Test func featureArchitectureIsPatchesToTheProjects() throws {
        let project = "# Architecture\n\n## Modules\n\n- Economy — server/economy\n\n## Rules\n\n- Small PRs\n"
        let feature = "# Architecture\n\n## Changes to ARCHITECTURE\n\n### Market\n\n```old\n- Economy — server/economy\n```\n\n```new\n- Economy — server/economy\n- Market — server/market\n```\n\n## Data\n\n```old\nnot a patch\n```\n"
        let patch = Patch.architectureChanges(in: feature)
        #expect(patch.edits == [Patch.Edit(old: "- Economy — server/economy", new: "- Economy — server/economy\n- Market — server/market")])
        #expect(ProjectContext(architecture: try #require(patch.apply(to: project))).modules.map(\.name) == ["Economy", "Market"])

        let features = "# Features\n\n## 1. Accounts · Done\nSign in.\n\n## 2. Market · Writing\nTrade goods.\nNeeds: 1\n\n## 3. Heirs · Planned\nInherit.\n"
        let text = ProjectContext(product: "# Product\n", architecture: project, features: features).promptText(feature: 1)
        #expect(text.contains("### This feature (from specs/project/FEATURES.md, feature 2 of 3)\n\n## 2. Market\nTrade goods."))
        #expect(text.contains("- 1. Accounts: Sign in."))
        #expect(!text.contains("Heirs"))
        #expect(!text.contains("### specs/project/FEATURES.md"))
        #expect(FeatureList.parse(features).next == 2)

        let lines = Patch.lines(of: Patch.Edit(old: "## Modules\n\n- Economy — server/economy", new: "## Modules\n\n- Economy — server/economy\n- Market — server/market"))
        #expect(lines.map(\.sign) == [nil, "+"])
        #expect(lines.map(\.text) == ["## Modules", "- Market — server/market"])
    }

    @Test func featureDoneMovesTheTickedDecisions() throws {
        let date = try Date("2026-11-23T12:00:00Z", strategy: .iso8601)
        let feature = [
            Decision(id: "D-03", title: "Button reads Collect", reason: "", source: "You", date: date),
            Decision(id: "D-02", title: "Recipes offline", reason: "", source: "You", date: date, replaces: "D-01", affects: ["1.2"]),
            Decision(id: "D-01", title: "Recipes are server data", reason: "", source: "You", date: date),
        ]
        let project = [Decision(id: "D-04", title: "Godot client", reason: "", source: "You", date: date)]
        let (rest, merged) = Decision.moving(["D-01", "D-02"], from: feature, to: project, featureName: "Production")
        #expect(rest.map(\.id) == ["D-03"])
        #expect(merged.map(\.id) == ["D-06", "D-05", "D-04"])
        #expect(merged[0].replaces == "D-05" && merged[0].affects.isEmpty && merged[0].source == "Production, D-02")
    }

    @Test func decisionsRoundTripNewestFirst() throws {
        let date = try Date("2026-11-23T12:00:00Z", strategy: .iso8601)
        let decisions = [
            Decision(id: "D-03", title: "Cancellation window 12 hours", reason: "Your first answer in review.", source: "You", date: date, affects: ["1.3"]),
            Decision(id: "D-07", title: "Cancellation window 24 hours", reason: "Studio policy changed.\nTeachers need a day.", source: "You", date: date, replaces: "D-03", affects: ["1.3", "Q1"]),
        ]
        let text = Decision.markdown(decisions)
        #expect(text.hasPrefix("# Decisions\n\n## D-07 · Cancellation window 24 hours\n\nStudio policy changed.\nTeachers need a day.\n\n- Source: You · "))
        #expect(text.contains("- Replaces: D-03\n- Affects: 1.3, Q1"))

        let parsed = Decision.parse(text)
        #expect(parsed.map(\.id) == ["D-07", "D-03"])
        #expect(parsed[0].reason == "Studio policy changed.\nTeachers need a day.")
        #expect(parsed[0].replaces == "D-03")
        #expect(parsed[0].affects == ["1.3", "Q1"])
        #expect(parsed[0].source == "You")
        #expect(Calendar.current.isDate(parsed[0].date, inSameDayAs: date))
        #expect(parsed[1].replacedBy(in: parsed) == "D-07")
        #expect(Decision.nextID(after: parsed) == "D-08")
        #expect(Decision.nextID(after: []) == "D-01")
    }

    private let tasks = """
    # Tasks

    - [ ] 1. Booking data model and local store
      - Priority: P1
      - Covers: 1.1, 1.2
      - Reads: ARCHITECTURE › Data
      - Verify: `swift test --filter Booking`
    - [x] 2. Schedule screen
      - Priority: P2
      - Covers: Q1
      - Parallel with: 3
    """

    @Test func tasksParse() {
        let parsed = SpecTask.parse(tasks)
        #expect(parsed == [
            SpecTask(number: 1, title: "Booking data model and local store", priority: "P1", covers: ["1.1", "1.2"], reads: "ARCHITECTURE › Data", verify: "swift test --filter Booking"),
            SpecTask(number: 2, title: "Schedule screen", priority: "P2", covers: ["Q1"], reads: "", verify: "", parallelWith: [3]),
        ])
        #expect(parsed[0].promptFileName == "task-01.md")
    }

    @Test func taskPromptCarriesCriteriaInFull() {
        let requirements = "## 1. Book\n\n- 1.1 WHEN a member books, THE APP SHALL reserve a spot.\n"
        let prompt = SpecTask.parse(tasks)[0].prompt(requirements: requirements)
        #expect(prompt.hasPrefix("# Task 1 · Booking data model and local store\n\nPriority: P1\n"))
        #expect(prompt.contains("- 1.1 WHEN a member books, THE APP SHALL reserve a spot.\n- 1.2 (see REQUIREMENTS.md)"))
        #expect(prompt.contains("## Read first\n\nARCHITECTURE › Data"))
        #expect(prompt.contains("`swift test --filter Booking` passes"))
    }

    @Test func bugReportIdeaTextSkipsEmptyFields() {
        let report = BugReport(now: "Two taps book twice.", should: " One booking. ", where: "")
        #expect(report.ideaText == "Happens now: Two taps book twice.\nShould happen: One booking.")
        #expect(BugReport().ideaText == "")
    }

    @Test func agentsFileReplacesOnlyMelsBlock() {
        let block = "Specs live in specs/."
        #expect(AgentsFile.merge(existing: nil, block: block) == "<!-- mel:begin -->\nSpecs live in specs/.\n<!-- mel:end -->\n")
        #expect(AgentsFile.merge(existing: "# Rules\n\nBe nice.\n\n", block: block) == "# Rules\n\nBe nice.\n\n<!-- mel:begin -->\nSpecs live in specs/.\n<!-- mel:end -->\n")
        let existing = "# Rules\n\n<!-- mel:begin -->\nold\n<!-- mel:end -->\n\nMine.\n"
        #expect(AgentsFile.merge(existing: existing, block: "new") == "# Rules\n\n<!-- mel:begin -->\nnew\n<!-- mel:end -->\n\nMine.\n")
    }

    @Test func stepMarkersAndTrailer() {
        let reply = """
        # Requirements
        <!-- mel:step 1 -->

        ## 1. Book
        <!-- mel:step 2 -->
        - 1.1 THE APP SHALL book.

        <!-- mel:questions
        [{"id":"r2-1","title":"Should the waitlist expire?","options":[{"label":"Yes"},{"label":"No"}]},
         {"id":"r2-2","title":"A"},{"id":"r2-3","title":"B"},{"id":"r2-4","title":"C"}]
        -->
        """
        #expect(DraftText.strippingMarkers(reply) == "# Requirements\n\n## 1. Book\n- 1.1 THE APP SHALL book.\n")
        let questions = DraftText.questions(in: reply, kind: .requirements)
        #expect(questions.map(\.id) == ["r2-1", "r2-2", "r2-3", "r2-4"])
        #expect(questions.allSatisfy { $0.round == .draft && $0.shapes == .requirements })
        #expect(DraftText.questions(in: "# No trailer", kind: .tasks).isEmpty)
    }

    @Test func streamingHidesAHalfWrittenMarker() {
        #expect(DraftText.strippingMarkers("# Product\n\nText.\n<!-- mel:st") == "# Product\n\nText.\n")
    }

    @Test func openQuestionsComeFromCallouts() {
        let text = "> [!OPEN QUESTION]\n> Unused credits?\n\n> [!ASSUMPTION]\n> FIFO.\n\n> [!OPEN QUESTION]\n> Refunds?"
        #expect(OpenQuestion.parse(text, kind: .requirements) == [
            OpenQuestion(kind: .requirements, index: 0, text: "Unused credits?"),
            OpenQuestion(kind: .requirements, index: 1, text: "Refunds?"),
        ])
    }

    @Test(arguments: DocKind.allCases)
    func everyKindHasDraftSteps(_ kind: DocKind) {
        #expect(kind.draftSteps.count >= 5)
    }
}
