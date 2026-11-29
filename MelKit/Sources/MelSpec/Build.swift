import Foundation

/// Build (V2-36): TASKS.md in steps. A step opens when every task of the step before it is done.
public struct BuildStep: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// One task.
        case alone
        /// Tasks marked `Parallel with` each other that change different folders.
        case together
        /// Tasks marked parallel that change a folder in common: one after the other, in order.
        case inOrder
    }

    public var kind: Kind
    public var tasks: [SpecTask]

    /// Tasks in build order; a run of tasks marked `Parallel with` each other is one step.
    public static func steps(_ tasks: [SpecTask]) -> [BuildStep] {
        var groups: [[SpecTask]] = []
        for task in tasks {
            if let last = groups.last, last.contains(where: { task.parallelWith.contains($0.number) || $0.parallelWith.contains(task.number) }) {
                groups[groups.count - 1].append(task)
            } else {
                groups.append([task])
            }
        }
        return groups.map { group in
            guard group.count > 1 else { return BuildStep(kind: .alone, tasks: group) }
            var seen = Set<String>()
            let shares = group.contains { task in !task.changes.allSatisfy { seen.insert($0).inserted } }
            return BuildStep(kind: shares ? .inOrder : .together, tasks: group)
        }
    }
}

/// The four steps a run shows (V2-36): read the plan, write, check, save. Read from the run's tool
/// steps in Swift; no tokens.
public enum BuildPhase: Int, CaseIterable, Comparable, Sendable {
    case read, write, check, save

    public var label: String { ["Read the plan", "Write", "Check", "Save"][rawValue] }

    /// The phase a tool step ("write src/a.swift", "run git commit -m …") moves the run to; nil for one
    /// that doesn't. `checks` are the commands that run the task's check.
    public static func of(step: String, checks: [String]) -> BuildPhase? {
        if step.hasPrefix("write ") || step.hasPrefix("edit ") { return .write }
        guard step.hasPrefix("run ") else { return nil }
        let command = String(step.dropFirst(4))
        if command.hasPrefix("git add") || command.hasPrefix("git commit") { return .save }
        return checks.contains(command) ? .check : nil
    }

    /// The furthest phase the run's steps reached.
    public static func current(_ steps: [String], checks: [String]) -> BuildPhase {
        steps.compactMap { of(step: $0, checks: checks) }.max() ?? .read
    }

    public static func < (lhs: BuildPhase, rhs: BuildPhase) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One task's run in Mel. A task with no run is ready to start, or waiting.
public struct TaskRun: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable {
        /// Claude Code is building it.
        case running
        case failed
        /// The check passed, or the plan has none (`byHand`).
        case done
        /// A run in Mel was stopped: its changes aren't committed until the user keeps or undoes them (V2-21).
        case stopped
    }

    public var state: State
    /// When the check passed or the task was done.
    public var at: Date?
    /// Done without a check: the plan has none for it. Kept under its old name, which saved specs use.
    public var byHand = false
    /// The end of the failing check's output, for the card and the fix run.
    public var output: String?
    /// HEAD when the run first started: the task is done only once git shows its commit since.
    public var base: String?
    /// Run in Mel (V2-17): its Claude Code session, what it said it did, and the tokens it used.
    public var session: String?
    public var report: BuildReport?
    public var tokens: Int?
    /// The question the run stopped on, until the user answers it (V2-18).
    public var question: BuildQuestion?
    /// GH-4: its commit is on GitHub. Nil without a GitHub repo.
    public var pushed: Bool?

    public init(state: State, at: Date? = nil, byHand: Bool = false, output: String? = nil, base: String? = nil) {
        self.state = state
        self.at = at
        self.byHand = byHand
        self.output = output
        self.base = base
    }
}

/// A task as Build shows it.
public enum TaskStatus: Hashable, Sendable {
    /// Its step hasn't opened yet, or the task before it in a one-after-the-other step isn't done.
    case waiting(String)
    case ready
    case running
    case failed(String)
    case done(TaskRun)
    /// Stopped in Mel, its changes not committed: Keep or Undo.
    case stopped
    /// A run in Mel stopped on a question for the user (V2-18).
    case asking(BuildQuestion)
}

extension Spec {
    /// Where `task` stands, given the runs so far.
    public func status(of task: SpecTask, in steps: [BuildStep]) -> TaskStatus {
        if let run = runs?[task.number] {
            switch run.state {
            case .running: return run.question.map { .asking($0) } ?? .running
            case .failed: return .failed(run.output ?? "")
            case .done: return .done(run)
            case .stopped: return .stopped
            }
        }
        guard let index = steps.firstIndex(where: { $0.tasks.contains(task) }) else { return .ready }
        if index > 0, !isDone(steps[index - 1]) { return .waiting("Starts after step \(index) is done.") }
        let step = steps[index]
        if step.kind == .inOrder, let position = step.tasks.firstIndex(of: task), position > 0 {
            let before = step.tasks[position - 1]
            if runs?[before.number]?.state != .done {
                let shared = Set(before.changes).intersection(task.changes).sorted()
                return .waiting("Starts after task \(before.number)." + (shared.isEmpty ? "" : " Both change \(shared.joined(separator: ", "))."))
            }
        }
        return .ready
    }

    public func isDone(_ step: BuildStep) -> Bool {
        step.tasks.allSatisfy { runs?[$0.number]?.state == .done }
    }

    /// V2-36 "n of m things work": the criteria the tasks cover, in task order, and those whose task is done.
    public func criteria(of tasks: [SpecTask]) -> (all: [String], working: Set<String>) {
        var seen = Set<String>()
        let all = tasks.flatMap(\.covers).filter { seen.insert($0).inserted }
        let working = Set(tasks.filter { runs?[$0.number]?.state == .done }.flatMap(\.covers))
        return (all, working)
    }

    /// Done tasks out of `tasks`.
    public func doneCount(_ tasks: [SpecTask]) -> Int {
        tasks.count { runs?[$0.number]?.state == .done }
    }

    /// A run started: Claude Code is on it. A run again keeps the first run's commit.
    public mutating func started(_ task: Int) {
        runs = (runs ?? [:]).merging([task: TaskRun(state: .running, base: runs?[task]?.base)]) { _, new in new }
        if build == nil || build == .done { build = .building }
    }

    /// The check's result, or done with no check (`byHand`). The last task done moves the spec to Done.
    public mutating func finished(_ task: Int, passed: Bool, output: String = "", byHand: Bool = false, at date: Date = .now, of tasks: [SpecTask]) {
        let old = runs?[task]
        var run = passed ? TaskRun(state: .done, at: date, byHand: byHand, base: old?.base)
                         : TaskRun(state: .failed, output: output, base: old?.base)
        (run.session, run.report, run.tokens, run.pushed) = (old?.session, old?.report, old?.tokens, old?.pushed)
        runs = (runs ?? [:]).merging([task: run]) { _, new in new }
        retasked(tasks)
    }

    /// TASKS.md changed while building: a task added to a finished build reopens it, and the reverse.
    public mutating func retasked(_ tasks: [SpecTask]) {
        taskCount = tasks.count
        build = !tasks.isEmpty && doneCount(tasks) == tasks.count ? .done : .building
    }

    /// The commit HEAD was on when `task`'s run first started.
    public mutating func based(_ task: Int, on commit: String) {
        guard runs?[task] != nil, runs?[task]?.base == nil else { return }
        runs?[task]?.base = commit
    }

    /// Run in Mel: the task's Claude Code session, kept for Run again.
    public mutating func opened(_ task: Int, session: String) {
        runs?[task]?.session = session
    }

    /// A build run's tokens, added to the task's.
    public mutating func spent(_ tokens: Int, on task: Int) {
        let total = (runs?[task]?.tokens ?? 0) + tokens
        runs?[task]?.tokens = total
    }

    /// GH-4: every done task's commit is on GitHub.
    public mutating func pushedDone() {
        for (task, run) in runs ?? [:] where run.state == .done { runs?[task]?.pushed = true }
    }

    /// Run again on a stopped, failed or asking task: the same session goes on, the question is gone.
    public mutating func resumed(_ task: Int) {
        runs?[task]?.state = .running
        runs?[task]?.question = nil
    }

    /// The run stopped on a question for the user (V2-18).
    public mutating func asked(_ task: Int, _ question: BuildQuestion?) {
        runs?[task]?.question = question
    }

    /// What the run said it did.
    public mutating func reported(_ task: Int, _ report: BuildReport) {
        runs?[task]?.report = report
    }

    /// A run in Mel was stopped; its changes wait for Keep or Undo (V2-21).
    public mutating func stopped(_ task: Int) {
        runs?[task]?.state = .stopped
    }

    /// The task's tests are written and committed (OQ #55).
    public mutating func tested(_ task: Int, files: [String]) {
        tests = (tests ?? [:]).merging([task: files]) { _, new in new }
    }

    /// V2-44 Looks right, and Change to undo it.
    public mutating func tried(_ id: String, _ checked: Bool) {
        var ids = tried ?? []
        ids.removeAll { $0 == id }
        if checked { ids.append(id) }
        tried = ids
    }

    /// The task's tests are committed: its build is judged from that commit.
    public mutating func rebased(_ task: Int, on commit: String) {
        runs?[task]?.base = commit
    }

    /// TASKS.md changed (Tell Mel, an edit): a task not yet done whose test items changed gets its tests
    /// written again on its next run, so a locked test never holds it to an item that is gone.
    public mutating func retested(from old: [SpecTask], to new: [SpecTask]) {
        for task in new where tests?[task.number] != nil && runs?[task.number]?.state != .done {
            guard let before = old.first(where: { $0.number == task.number }), before.testItems != task.testItems else { continue }
            tests?[task.number] = nil
        }
    }

    /// Every task's tests: no run may change them.
    public var lockedTests: [String] { (tests ?? [:]).values.flatMap { $0 }.sorted() }

    /// Reopen on a done task.
    public mutating func reopen(_ task: Int) {
        runs?[task] = nil
        tried?.removeAll { $0.prefix { $0.isNumber } == String(task) }
        if build == .done { build = .building }
    }

    /// "Start over" once everything is built.
    public mutating func startOver() {
        runs = nil
        tried = nil
        pullRequest = nil
        build = .building
    }
}

extension SpecTask {
    /// The line that ties a commit to this task; Mel looks for it in git after a run.
    public func trailer(slug: String) -> String { "Mel-Task: \(slug)/\(number)" }

    /// The task part of a run's prompt: short, naming only the passages the task needs; AGENTS.md says where the spec is.
    public func buildPrompt(slug: String, of total: Int) -> String {
        var lines = ["Task \(number) of \(total) in specs/\(slug).",
                     reads.isEmpty ? "Read AGENTS.md first." : "Read AGENTS.md first, then only: \(reads).",
                     "Build: \(title)" + (covers.isEmpty ? "." : " (requirements \(covers.joined(separator: ", "))).")]
        if !changes.isEmpty { lines.append("Change only \(changes.joined(separator: ", ")).") }
        if !items.isEmpty { lines.append("Done when:\n" + items.map { "- \($0.id). \($0.text)" }.joined(separator: "\n")) }
        if !verify.isEmpty { lines.append("Done when this passes: \(verify)") }
        lines.append("When it's done, commit with a Conventional Commits message (feat:, fix: …) whose last line is: \(trailer(slug: slug))")
        lines.append("If the plan doesn’t fit what you find, stop and say why instead of changing the plan.")
        return lines.joined(separator: "\n")
    }

    /// Where a run in Mel finds its check as one command: Claude Code allows a compound command
    /// (pipes, `&&`, `$(…)`) only part by part, so the Verify line goes into this script (real run 2026-11-27).
    public func checkScript(slug: String) -> String { "specs/\(slug)/.mel/checks/task-\(number).sh" }

    /// Run: the task's prompt plus when to ask and the report's shape (OQ #42: a few lines, no spec files).
    /// `tests`: the files written for its items before this run (OQ #55); `locked`: every task's, which no run may change.
    public func runPrompt(slug: String, of total: Int, tests: [String] = [], locked: [String] = []) -> String {
        let check = verify.isEmpty ? "" : "- Run the check only as `sh \(checkScript(slug: slug))` from the project folder; it runs the command above. Make scripts you write runnable with `chmod +x`. Run the check as its own command, never chained with `&&` or `;`.\n"
        let written = tests.isEmpty ? "" : "- Another agent wrote this task's tests from the items above: \(tests.joined(separator: ", ")). Build the task so they pass.\n"
        let lockedRule = locked.isEmpty ? "" : "- Never change these test files; Mel fails the task if one changes: \(locked.joined(separator: ", ")).\n"
        return buildPrompt(slug: slug, of: total) + "\n\nRules for this run:\n" + check + written + lockedRule + """
        - Before each step, write one line for someone who doesn't code: `Status: what you're doing, in a few words — what it means for users, one sentence`. Nothing else outside the tools until the end.
        - Don't ask how to build it: the spec and AGENTS.md decide. Where they are silent, pick the simplest choice that fits and list it under decisions.
        - Stop to ask only when the choice changes what users see or is hard to undo. Then end your reply with this instead, and nothing after it:
        {"question":{"title":"the question, in plain words","why":"why it matters","options":[{"label":"","means":"what it means for users","suggested":true}]}}
        - Read with Read, Grep and Glob, and write files with Edit and Write. Use the shell only for the check and git, from the project folder: no `cd`, no `git -C`, and a plain `-m` message to commit.
        - The task's folders, .gitignore, its check and the commit need no permission. When the task can't be finished without changing a file outside them, make that edit anyway and keep it small: Mel asks the user, and you go on if they allow it. Don't stop or report it as refused before you tried. Never change specs/ or .mel/.
        - Keep what tools make (node_modules, build output) out of git with .gitignore; unstage with `git restore --staged <path>`. Don't run other commands to try it out: the check is the test. List under refused only what the task needed and the user didn't allow.
        - In the report, one work per criterion the task covers (at most one more for anything else), and only decisions a user would notice or that are hard to undo; leave out how you wrote the code, its tests or the commit.
        - Otherwise end your reply with one JSON object and nothing after it, written for someone who doesn't code:
        {"works":[{"text":"what a user can do now, one plain sentence","id":"the criterion id it meets, or \"\""}],"decisions":[{"title":"what was decided, in a few words","why":"","options":["what you chose","one or two other ways, a few words each"]}],"notDone":[""],"refused":[""]}
        """
    }

    /// The answer to a question a run stopped on (V2-18); the run goes on in the same session.
    public func answerPrompt(_ answer: String) -> String {
        """
        My answer: \(answer)
        Go on with task \(number) from where you stopped. End with the JSON report (or another question), as before.
        """
    }

    /// A failed check on a task run in Mel: its session goes on with the output (OQ #42).
    public func fixRunPrompt(slug: String, output: String) -> String {
        """
        The check failed:
        \(output)
        Fix the code in the task's folders so the check passes. Don't change the tests or the plan. Commit the fix with a Conventional Commits message whose last line is: \(trailer(slug: slug))
        End with the JSON report, as before.
        """
    }
}

/// V2-23 "Let Claude Code resolve it": Mel has started merging the base branch into the spec branch, and
/// the conflicted files hold git's markers. The run resolves only those, commits the merge and reports.
public enum ConflictRun {
    public static func prompt(base: String, branch: String, files: [String]) -> String {
        """
        \(base) changed while this spec's tasks were built on \(branch). Mel started merging \(base) into \(branch), and these files have conflicts:
        \(files.map { "- \($0)" }.joined(separator: "\n"))

        Rules for this run:
        - Resolve every conflict so both sides keep working: what \(base) changed and what the tasks built. Leave no conflict markers.
        - Change only these files, with Edit or Write (not sed or other shell edits). Then run `git add <file>` and `git commit --no-edit`, each as its own command, never chained with `&&` or `;`. Don't run other commands.
        - End your reply with one JSON object and nothing after it, written for someone who doesn't code:
        {"works":["what works now that both are in, one plain sentence each"],"decisions":[{"title":"","why":"","instead":"the alternative and what it would mean"}],"notDone":[""],"refused":[""]}
        """
    }

    /// "about 6k tokens" on the button: the run's own overhead (a 600-byte file took 7.3k in a real run,
    /// 2026-11-28) plus the files read and written once.
    public static func tokens(fileBytes: Int) -> Int { 6_500 + fileBytes / 2 }
}

/// What a task run in Mel says it did (V2-37), from the JSON object at the end of its reply.
public struct BuildReport: Codable, Hashable, Sendable {
    public struct Decision: Codable, Hashable, Sendable {
        public var title: String
        public var why: String
        public var instead: String
        /// The chosen way first, then at most two others (OQ #52). Nil in reports from before it.
        public var options: [String]?

        public init(title: String, why: String, instead: String = "", options: [String]? = nil) {
            (self.title, self.why, self.instead, self.options) = (title, why, instead, options)
        }

        /// The ways it could go, the chosen one first: `options`, else the chosen title and `instead`.
        public var choices: [String] { options ?? [title] + (instead.isEmpty ? [] : [instead]) }
    }

    public var works: [String]
    /// The criterion id each of `works` meets, "" for none. Nil in reports from before it.
    public var ids: [String]?
    public var decisions: [Decision]
    public var notDone: [String]
    public var refused: [String]

    public init(works: [String] = [], ids: [String]? = nil, decisions: [Decision] = [], notDone: [String] = [], refused: [String] = []) {
        (self.works, self.ids, self.decisions, self.notDone, self.refused) = (works, ids, decisions, notDone, refused)
    }

    /// The criterion id `works[index]` meets, nil for none.
    public func id(of index: Int) -> String? {
        guard let ids, index < ids.count, !ids[index].isEmpty else { return nil }
        return ids[index]
    }

    /// The last `{"works"…}` object in the reply; prose and a code fence around it are ignored. Nil when there is none.
    public static func parse(_ reply: String) -> BuildReport? {
        guard let start = reply.range(of: #"{"works""#, options: .backwards) ?? reply.range(of: #"{ "works""#, options: .backwards),
              let data = try? jsonObject(in: String(reply[start.lowerBound...])),
              let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return nil }
        let clean = { (lines: [String]?) in (lines ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        let works = (raw.works ?? []).filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        let decisions = (raw.decisions ?? []).filter { !$0.title.isEmpty }.map { decision in
            let options = clean(decision.options).prefix(3)
            return Decision(title: decision.title, why: decision.why ?? "",
                            instead: options.count > 1 ? options.dropFirst().joined(separator: " / ") : decision.instead ?? "",
                            options: options.count > 1 ? Array(options) : nil)
        }
        return BuildReport(works: works.map { $0.text.trimmingCharacters(in: .whitespaces) },
                           ids: works.contains { !$0.id.isEmpty } ? works.map(\.id) : nil,
                           decisions: decisions, notDone: clean(raw.notDone), refused: clean(raw.refused))
    }

    private struct Raw: Decodable {
        /// A plain sentence, or `{"text", "id"}`.
        struct Work: Decodable {
            var text: String
            var id = ""

            init(from decoder: Decoder) throws {
                if let text = try? decoder.singleValueContainer().decode(String.self) {
                    self.text = text
                    return
                }
                struct Object: Decodable { var text: String; var id: String? }
                let object = try Object(from: decoder)
                (text, id) = (object.text, object.id?.trimmingCharacters(in: .whitespaces) ?? "")
            }
        }
        struct RawDecision: Decodable { var title: String; var why: String?; var instead: String?; var options: [String]? }
        var works: [Work]?
        var decisions: [RawDecision]?
        var notDone: [String]?
        var refused: [String]?
    }
}

/// The line a build run writes before each step (V2-36's live sentence, OQ #52):
/// `Status: Checking the booking — the test books a class for one credit.`
public struct BuildStatus: Hashable, Sendable {
    public var title: String
    public var line: String

    public init(title: String, line: String) {
        (self.title, self.line) = (title, line)
    }

    /// The last status line in the run's text so far; nil before the first.
    public static func last(in text: String) -> BuildStatus? {
        guard let start = text.range(of: "Status:", options: .backwards) else { return nil }
        let rest = text[start.upperBound...].prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        for dash in [" — ", " – ", " - "] {
            if let split = rest.range(of: dash) {
                return BuildStatus(title: String(rest[..<split.lowerBound]), line: String(rest[split.upperBound...]).capitalizedFirstLetter)
            }
        }
        return BuildStatus(title: rest, line: "")
    }
}

private extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
}

/// A question a task run in Mel stopped on, asked only about what users see or what is hard to undo (V2-18).
public struct BuildQuestion: Codable, Hashable, Sendable {
    public struct Option: Codable, Hashable, Sendable {
        public var label: String
        public var means: String
        public var suggested: Bool

        public init(label: String, means: String = "", suggested: Bool = false) {
            (self.label, self.means, self.suggested) = (label, means, suggested)
        }
    }

    public var title: String
    public var why: String
    public var options: [Option]

    public init(title: String, why: String = "", options: [Option] = []) {
        (self.title, self.why, self.options) = (title, why, options)
    }

    /// The last `{"question"…}` object in the reply; nil when the run ended with its report.
    public static func parse(_ reply: String) -> BuildQuestion? {
        guard let start = reply.range(of: #"{"question""#, options: .backwards) ?? reply.range(of: #"{ "question""#, options: .backwards),
              let data = try? jsonObject(in: String(reply[start.lowerBound...])),
              let raw = try? JSONDecoder().decode(Raw.self, from: data), !raw.question.title.isEmpty else { return nil }
        return BuildQuestion(title: raw.question.title, why: raw.question.why ?? "",
                             options: (raw.question.options ?? []).filter { !$0.label.isEmpty }.map { Option(label: $0.label, means: $0.means ?? "", suggested: $0.suggested ?? false) })
    }

    private struct Raw: Decodable {
        struct Question: Decodable { var title: String; var why: String?; var options: [RawOption]? }
        struct RawOption: Decodable { var label: String; var means: String?; var suggested: Bool? }
        var question: Question
    }
}
