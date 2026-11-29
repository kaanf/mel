import Foundation
import Testing
@testable import MelSpec

struct AcceptanceTests {
    let tasks = """
    ## 1 · Map

    - [ ] 3. Map and movement
      - Covers: 2.1, 2.2
      - Done when:
        - 3a. WHEN the player presses an arrow key, THEN the hero moves one tile. (test)
        - 3b. WHEN the hero walks into water, THEN it stops: no swimming.
        - 3c. The map is 2D top-down pixel art, as in the idea. (try)
      - Verify: `pnpm test -- task-3`
      - Changes: src/map
    """

    @Test func doneWhenItemsAreReadUnderTheirTask() throws {
        let task = try #require(SpecTask.parse(tasks).first)
        #expect(task.items == [
            DoneItem(id: "3a", text: "WHEN the player presses an arrow key, THEN the hero moves one tile.", kind: .test),
            DoneItem(id: "3b", text: "WHEN the hero walks into water, THEN it stops: no swimming.", kind: .test),
            DoneItem(id: "3c", text: "The map is 2D top-down pixel art, as in the idea.", kind: .try),
        ])
        #expect(task.verify == "pnpm test -- task-3")
        #expect(task.changes == ["src/map"])
        #expect(task.testItems.map(\.id) == ["3a", "3b"])
    }

    @Test func testPaths() {
        for path in ["tests/map.test.ts", "src/map/__tests__/move.ts", "Tests/MapTests/MoveTests.swift", "app/src/androidTest/MapTest.kt", "map_test.go", "test_map.py", "src/map.spec.ts"] {
            #expect(Acceptance.isTestPath(path), "\(path)")
        }
        for path in ["src/map/move.ts", "specs/game/TASKS.md", ".mel/state.json", "package.json", "src/contest.ts"] {
            #expect(!Acceptance.isTestPath(path), "\(path)")
        }
    }

    @Test func untestedItems() {
        let items = [DoneItem(id: "3a", text: "", kind: .test), DoneItem(id: "3b", text: "", kind: .test)]
        #expect(Acceptance.untested(items, in: ["test('3a hero moves one tile', …)", "test('13b other', …)"]).map(\.id) == ["3b"])
    }

    @Test func checkThatRanNoTests() {
        #expect(Acceptance.ranNoTests("No tests found, exiting with code 0"))
        #expect(Acceptance.ranNoTests("ℹ tests 0\nℹ pass 0"))
        #expect(Acceptance.ranNoTests("Executed 0 tests, with 0 failures"))
        #expect(!Acceptance.ranNoTests("ℹ tests 4\nℹ pass 4"))
        #expect(!Acceptance.ranNoTests("Test run with 10 tests passed"))
    }

    @Test func runPromptNamesTheLockedTests() throws {
        let task = try #require(SpecTask.parse(tasks).first)
        let prompt = task.runPrompt(slug: "game", of: 5, tests: ["tests/map.test.ts"], locked: ["tests/map.test.ts", "tests/start.test.ts"])
        #expect(prompt.contains("- 3a. WHEN the player presses an arrow key"))
        #expect(prompt.contains("Another agent wrote this task's tests from the items above: tests/map.test.ts."))
        #expect(prompt.contains("Never change these test files; Mel fails the task if one changes: tests/map.test.ts, tests/start.test.ts."))
        #expect(task.testPrompt(slug: "game", of: 5).contains("each test's name starts with the item's id, like \"3a …\""))
        #expect(task.testPrompt(slug: "game", of: 5).contains("- Run `sh \(task.checkScript(slug: "game"))` once you're done: the tests must load and compile"))
    }

    /// V2-44: Looks right checks a try item, Change undoes it; Reopen clears only its part's.
    @Test func triedItemsFollowTheirPart() {
        var spec = Spec(name: "Game", idea: "x", folder: URL(filePath: "/tmp/game/specs/game"))
        spec.tried("3c", true)
        spec.tried("13a", true)
        spec.tried("3c", true)
        #expect(spec.tried == ["13a", "3c"])
        spec.reopen(3)
        #expect(spec.tried == ["13a"])
        spec.tried("13a", false)
        #expect(spec.tried == [])
    }
}
