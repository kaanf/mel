import Foundation
import Testing
@testable import MelSpec

/// V2-3 Build: the drawn example, tasks 1–5 in three steps.
struct BuildTests {
    let tasks = SpecTask.parse("""
    - [ ] 1. Booking data and local store
      - Covers: 1.1, 1.2
      - Reads: REQUIREMENTS.md 1.1 and 1.2, ARCHITECTURE.md › Data
      - Verify: `./gradlew :shared:allTests --tests "*Booking*"`
      - Changes: shared/booking
    - [ ] 2. Schedule and class screens
      - Verify: `./gradlew :androidApp:connectedCheck`
      - Changes: androidApp, iosApp
      - Parallel with: 3
    - [ ] 3. Class pack checkout
      - Changes: `shared/payments`
      - Parallel with: 2
    - [ ] 4. Cancel a booking
      - Changes: shared/booking
      - Parallel with: 5
    - [ ] 5. Waitlist
      - Changes: shared/booking
      - Parallel with: 4
    """)

    let yoga = Spec(name: "Yoga", idea: "x", size: .feature, folder: URL(filePath: "/tmp/yoga/specs/yoga"))

    @Test func stepsFollowParallelWithAndSharedFolders() {
        let steps = BuildStep.steps(tasks)
        #expect(steps.map(\.kind) == [.alone, .together, .inOrder])
        #expect(steps.map { $0.tasks.map(\.number) } == [[1], [2, 3], [4, 5]])
        #expect(tasks[2].changes == ["shared/payments"])
    }

    @Test func aStepOpensWhenTheOneBeforeIsDone() {
        var spec = yoga
        let steps = BuildStep.steps(tasks)
        #expect(spec.status(of: tasks[0], in: steps) == .ready)
        #expect(spec.status(of: tasks[1], in: steps) == .waiting("Starts after step 1 is done."))

        spec.started(1)
        #expect(spec.build == .building)
        #expect(spec.status(of: tasks[0], in: steps) == .running)
        spec.finished(1, passed: false, output: "BookingTest FAILED", of: tasks)
        #expect(spec.status(of: tasks[0], in: steps) == .failed("BookingTest FAILED"))
        spec.finished(1, passed: true, at: Date(timeIntervalSince1970: 0), of: tasks)
        #expect(spec.status(of: tasks[1], in: steps) == .ready)
        #expect(spec.status(of: tasks[2], in: steps) == .ready)

        spec.finished(2, passed: true, byHand: true, of: tasks)
        spec.finished(3, passed: true, of: tasks)
        #expect(spec.status(of: tasks[3], in: steps) == .ready)
        #expect(spec.status(of: tasks[4], in: steps) == .waiting("Starts after task 4. Both change shared/booking."))
    }

    @Test func theLastTaskMovesTheSpecToDoneAndReopenBack() {
        var spec = yoga
        for task in tasks { spec.finished(task.number, passed: true, of: tasks) }
        #expect(spec.build == .done)
        #expect(spec.doneCount(tasks) == 5)
        spec.reopen(3)
        #expect(spec.build == .building)
        #expect(spec.doneCount(tasks) == 4)
        spec.startOver()
        #expect(spec.runs == nil)
    }

    @Test func aRunAgainKeepsTheFirstCommitAndAnAddedTaskReopensTheBuild() {
        var spec = yoga
        // The first run's commit stays through a failed check and the run again.
        spec.started(3)
        spec.based(3, on: "abc")
        spec.finished(3, passed: false, output: "x", of: tasks)
        spec.started(3)
        spec.based(3, on: "def")
        #expect(spec.runs?[3]?.base == "abc")

        for task in tasks { spec.finished(task.number, passed: true, of: tasks) }
        #expect(spec.build == .done)
        let added = tasks + SpecTask.parse("- [ ] 6. Receipt email")
        spec.retasked(added)
        #expect(spec.build == .building)
        #expect(spec.taskCount == 6)
    }

    @Test func phasesComeFromTheRunsSteps() {
        let checks = ["sh specs/yoga/.mel/checks/task-1.sh", "swift test"]
        #expect(BuildPhase.current([], checks: checks) == .read)
        #expect(BuildPhase.current(["read AGENTS.md", "search Booking"], checks: checks) == .read)
        #expect(BuildPhase.current(["read AGENTS.md", "edit Booking.swift", "run ls"], checks: checks) == .write)
        #expect(BuildPhase.current(["write a.swift", "run sh specs/yoga/.mel/checks/task-1.sh"], checks: checks) == .check)
        #expect(BuildPhase.current(["run swift test", "run git add -A", "write b.swift"], checks: checks) == .save)
    }

    @Test func criteriaWorkOnceTheirTaskIsDone() {
        var spec = yoga
        let (all, working) = spec.criteria(of: tasks)
        let more = tasks + SpecTask.parse("- [ ] 6. Booking again\n  - Covers: 1.2, 2.1")
        #expect(spec.criteria(of: more).all == ["1.1", "1.2", "2.1"])
        #expect(all == ["1.1", "1.2"])
        #expect(working.isEmpty)
        spec.finished(1, passed: true, of: tasks)
        #expect(spec.criteria(of: more).working == ["1.1", "1.2"])
    }

    @Test func changedTestItemsUnlockOnlyThatOpenTasksTests() {
        let task = { (item: String) in SpecTask.parse("- [ ] 7. Invasions\n  - Done when:\n    - 7a. \(item) (test)\n    - 7b. Waves land. (test)") }
        let old = task("Every fief's grain rises.") + SpecTask.parse("- [ ] 8. Map\n  - Done when:\n    - 8a. It draws. (test)")
        let new = task("Player fiefs' grain rises.") + SpecTask.parse("- [ ] 8. Map\n  - Done when:\n    - 8a. It draws. (test)")
        var spec = yoga
        spec.tested(7, files: ["WarTest.kt"])
        spec.tested(8, files: ["MapTest.kt"])
        spec.retested(from: old, to: old)
        #expect(spec.lockedTests == ["MapTest.kt", "WarTest.kt"])
        spec.retested(from: old, to: new)
        #expect(spec.lockedTests == ["MapTest.kt"])

        spec.tested(7, files: ["WarTest.kt"])
        spec.finished(7, passed: true, of: new)
        spec.retested(from: new, to: old)
        #expect(spec.lockedTests == ["MapTest.kt", "WarTest.kt"])
    }

    @Test func promptsNameOnlyWhatTheTaskNeeds() {
        #expect(tasks[0].buildPrompt(slug: "yoga", of: 5) == """
        Task 1 of 5 in specs/yoga.
        Read AGENTS.md first, then only: REQUIREMENTS.md 1.1 and 1.2, ARCHITECTURE.md › Data.
        Build: Booking data and local store (requirements 1.1, 1.2).
        Change only shared/booking.
        Done when this passes: ./gradlew :shared:allTests --tests "*Booking*"
        When it's done, commit with a Conventional Commits message (feat:, fix: …) whose last line is: Mel-Task: yoga/1
        If the plan doesn’t fit what you find, stop and say why instead of changing the plan.
        """)
    }

    @Test func reportIsTheLastWorksObject() {
        let reply = """
        Done. I used {braces} in prose.

        ```json
        {"works":["Members can book a class."],"decisions":[{"title":"Random IDs","why":"No clashes offline.","instead":"Server numbers."}],"notDone":[""],"refused":["Editing README.md"]}
        ```
        """
        let report = BuildReport.parse(reply)
        #expect(report?.works == ["Members can book a class."])
        #expect(report?.decisions.first?.title == "Random IDs")
        #expect(report?.notDone.isEmpty == true)
        #expect(report?.refused == ["Editing README.md"])
        #expect(BuildReport.parse("No JSON here.") == nil)
    }

    @Test func reportWorksCarryTheirCriterionAndDecisionsTheirOptions() {
        let reply = #"{"works":[{"text":"Members see this week's classes.","id":"1.1"},{"text":"Offline shows the last schedule.","id":""}],"decisions":[{"title":"The week starts on","why":"The plan didn't say.","options":["Monday","Today","Sunday","Saturday"]}],"notDone":[],"refused":[]}"#
        let report = try! #require(BuildReport.parse(reply))
        #expect(report.works == ["Members see this week's classes.", "Offline shows the last schedule."])
        #expect(report.id(of: 0) == "1.1")
        #expect(report.id(of: 1) == nil)
        #expect(report.decisions[0].choices == ["Monday", "Today", "Sunday"])
        #expect(report.decisions[0].instead == "Today / Sunday")
        // A report from before options: the chosen title and its instead.
        let old = BuildReport.Decision(title: "Random IDs", why: "", instead: "Server numbers.")
        #expect(old.choices == ["Random IDs", "Server numbers."])
        #expect(BuildReport.parse(#"{"works":["Members can book."]}"#)?.ids == nil)
    }

    @Test func theLastStatusLineIsTheLiveSentence() {
        #expect(BuildStatus.last(in: "I'll start.") == nil)
        let text = "Status: Reading the plan — what a booking needs.\nStatus: Checking the booking — the test books a class for one credit"
        #expect(BuildStatus.last(in: text) == BuildStatus(title: "Checking the booking", line: "The test books a class for one credit"))
        #expect(BuildStatus.last(in: "Status: Writing the schedule") == BuildStatus(title: "Writing the schedule", line: ""))
        #expect(BuildStatus.last(in: "Status: ") == nil)
    }

    @Test func runPromptAddsTheRulesToTheCopyPrompt() {
        let prompt = tasks[0].runPrompt(slug: "demo", of: 5)
        #expect(prompt.hasPrefix(tasks[0].buildPrompt(slug: "demo", of: 5)))
        #expect(prompt.contains(#"{"works""#))
        #expect(prompt.contains("Status:"))
        #expect(prompt.contains(#""options""#))
    }

    @Test func aStoppedRunIsStopped() {
        var spec = yoga
        spec.runs = [1: TaskRun(state: .stopped)]
        #expect(spec.status(of: tasks[0], in: BuildStep.steps(tasks)) == .stopped)
    }

    @Test func aRunCanStopOnAQuestion() {
        let reply = """
        I need one answer first.
        {"question":{"title":"What should members see offline?","why":"Members open it on the way.","options":[{"label":"The last schedule","means":"Booking still needs a connection.","suggested":true},{"label":"You’re offline"}]}}
        """
        let question = BuildQuestion.parse(reply)
        #expect(question?.title == "What should members see offline?")
        #expect(question?.options.map(\.label) == ["The last schedule", "You’re offline"])
        #expect(question?.options.first?.suggested == true)
        #expect(BuildQuestion.parse(#"{"works":[]}"#) == nil)

        var spec = yoga
        spec.runs = [1: TaskRun(state: .running)]
        spec.runs?[1]?.question = question
        #expect(spec.status(of: tasks[0], in: BuildStep.steps(tasks)) == .asking(question!))
        #expect(tasks[0].answerPrompt("The last schedule").contains("My answer: The last schedule"))
    }

    @Test func aRunInMelKeepsItsSessionAndAddsUpTokens() {
        var spec = yoga
        spec.opened(1, session: "nothing to open")
        #expect(spec.runs == nil)
        spec.started(1)
        spec.opened(1, session: "build-1")
        spec.spent(1_000, on: 1)
        spec.spent(500, on: 1)
        #expect(spec.runs?[1]?.session == "build-1")
        #expect(spec.runs?[1]?.tokens == 1_500)
        #expect(spec.runs?[1]?.state == .running)
    }

    @Test func aStoppedRunKeepsWhatItDid() {
        var spec = yoga
        spec.started(1)
        spec.opened(1, session: "build-1")
        spec.spent(800, on: 1)
        spec.reported(1, BuildReport(works: ["Members can book."]))
        spec.stopped(1)
        #expect(spec.runs?[1]?.state == .stopped)
        #expect(spec.runs?[1]?.session == "build-1")
        #expect(spec.runs?[1]?.tokens == 800)
        #expect(spec.runs?[1]?.report?.works == ["Members can book."])
    }

    @Test func aQuestionIsAskedAndGoneWhenTheRunResumes() {
        var spec = yoga
        spec.started(1)
        let question = BuildQuestion(title: "Offline?", why: "", options: [])
        spec.asked(1, question)
        #expect(spec.status(of: tasks[0], in: BuildStep.steps(tasks)) == .asking(question))
        spec.stopped(1)
        spec.resumed(1)
        #expect(spec.runs?[1]?.state == .running)
        #expect(spec.runs?[1]?.question == nil)
    }

    @Test func onlyDoneTasksArePushed() {
        var spec = yoga
        spec.started(1)
        spec.started(2)
        spec.finished(1, passed: true, of: tasks)
        spec.pushedDone()
        #expect(spec.runs?[1]?.pushed == true)
        #expect(spec.runs?[2]?.pushed == nil)
    }
}
