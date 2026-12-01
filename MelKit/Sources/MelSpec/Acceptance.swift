import Foundation

/// One `Done when:` item of a task (OQ #55): `3a. WHEN …, THEN …. (test)`. A test item gets a test
/// written before the task is built, named by its id; a try item is checked by the user.
public struct DoneItem: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case test, `try` }

    public var id: String
    public var text: String
    public var kind: Kind

    public init(id: String, text: String, kind: Kind) {
        self.id = id
        self.text = text
        self.kind = kind
    }

    /// `3a. The text. (test)`; an item without a tag is a test.
    init?(line: Substring) {
        let id = line.prefix { $0.isNumber || $0.isLetter }
        guard id.first?.isNumber == true, id.last?.isLetter == true, line.dropFirst(id.count).hasPrefix(".") else { return nil }
        var text = line.dropFirst(id.count + 1).trimmingCharacters(in: .whitespaces)
        var kind = Kind.test
        for tag in Kind.allTags where text.lowercased().hasSuffix("(\(tag.rawValue))") {
            kind = tag
            text = String(text.dropLast(tag.rawValue.count + 2)).trimmingCharacters(in: .whitespaces)
        }
        self.init(id: String(id), text: text, kind: kind)
    }
}

extension DoneItem.Kind {
    static let allTags: [DoneItem.Kind] = [.test, .try]
}

extension SpecTask {
    public var testItems: [DoneItem] { items.filter { $0.kind == .test } }
    public var tryItems: [DoneItem] { items.filter { $0.kind == .try } }

    /// The run that writes the task's tests before it is built (OQ #55), by the agent Settings names.
    public func testPrompt(slug: String, of total: Int) -> String {
        """
        Task \(number) of \(total) in specs/\(slug) is built next, by another agent. Write its tests first.
        Read AGENTS.md first\(reads.isEmpty ? "" : ", then only: \(reads)"), and the code that is already there.
        The tests check these items:
        \(testItems.map { "- \($0.id). \($0.text)" }.joined(separator: "\n"))

        Rules for this run:
        - Write only test files, where the project keeps its tests and with its test tools. Don't write the code they test: they fail until the task is built.
        - One test or more per item; each test's name starts with the item's id, like "\(testItems.first?.id ?? "\(number)a") …".
        - Test what a user can see or rely on, through the interfaces the plan names. Don't test how the code is written.
        - \(verify.isEmpty ? "Make the tests run with the project's test command." : "This command must run them: \(verify)")
        \(verify.isEmpty ? "- Don't run anything" : "- Run `sh \(checkScript(slug: slug))` once you're done: the tests must load and compile, and fail only because the task isn't built yet. A missing type, function or screen the task makes is fine; a mistake in a test (a name the language or engine already uses, a helper that doesn't exist or returns nothing) isn't: fix it and run again. Run nothing else"), don't change other files (earlier tasks' tests stay as they are: add yours beside them, in a new file or as new cases in theirs, and never change or remove a line of theirs; Mel checks) and don't commit: Mel commits the tests.
        - End with one line: the test files you wrote, separated by commas.
        """
    }
}

/// What Mel checks around a task's tests (OQ #55), in Swift: no tokens.
public enum Acceptance {
    /// A file that holds tests by the usual conventions: a folder named like `test`, `Tests`,
    /// `__tests__` or `androidTest`, or a name like `x.test.ts`, `x_test.go`, `XTests.swift`, `test_x.py`.
    public static func isTestPath(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        guard let name = parts.last, parts.first != "specs", parts.first != ".mel" else { return false }
        let camel = { (word: String) in word.hasSuffix("Test") || word.hasSuffix("Tests") }
        if parts.dropLast().contains(where: { ["test", "tests", "__tests__", "spec"].contains($0.lowercased()) || camel($0) }) { return true }
        let stem = name.split(separator: ".").first.map(String.init) ?? name
        return name.contains(".test.") || name.contains(".spec.") || camel(stem) || stem.lowercased().hasSuffix("_test") || stem.lowercased().hasPrefix("test_")
    }

    /// The items no test names: an id counts when it stands on its own (`3a` in "3a hero moves", not in "13a").
    public static func untested(_ items: [DoneItem], in texts: [String]) -> [DoneItem] {
        items.filter { item in !texts.contains { mentions($0, item.id) } }
    }

    static func mentions(_ text: String, _ id: String) -> Bool {
        var rest = text[...]
        while let range = rest.range(of: id, options: .caseInsensitive) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            if !(before?.isLetter == true || before?.isNumber == true) && !(after?.isLetter == true || after?.isNumber == true) { return true }
            rest = text[range.upperBound...]
        }
        return false
    }

    /// A check that passed without running a test (a filter that matched nothing) proves nothing.
    public static func ranNoTests(_ output: String) -> Bool {
        let text = output.lowercased()
        return ["no tests found", "no test files found", "no tests ran", "ran 0 tests", "executed 0 tests", "0 tests,", "# tests 0", "tests 0\n", "0 passing", "no tests to run", "test run with 0 tests"]
            .contains { text.contains($0) } || text.hasSuffix("tests 0")
    }
}
