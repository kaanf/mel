import Foundation
import MelSpec

/// V2-42 Ask Mel: the user talks about the intake question on screen before answering it. Each reply
/// is one short run without tools on the questions' model; the talk stays out of the spec.
extension SpecSession {
    var isAskingMel: Bool { work == .askingMel }

    /// The talk of the question Ask Mel is open for.
    var askThread: [AskMessage] { askQuestion.map { askThreads[$0] ?? [] } ?? [] }

    func openAsk() {
        askQuestion = spec.intakeCard?.id
    }

    /// Closing stops a reply that is still coming.
    func closeAsk() async {
        if isAskingMel { await stop() }
        askQuestion = nil
    }

    func ask(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, work == .idle, let id = askQuestion, id == spec.intakeCard?.id,
              let question = spec.questions.first(where: { $0.id == id }) else { return }
        var values = await promptValues(drafting: spec.size.files[0])
        values["question"] = question.title
        values["options"] = question.optionsText
        values["talk"] = askThreads[id, default: []].talkText
        values["ask"] = text
        askThreads[id, default: []].append(.user(text))
        problems[.ask] = nil
        askReply = ""
        askLive = ""
        let end = await doing(.askingMel) { await quickRun(Prompt.ask.build(values), step: .questions, effort: .low, tools: false) }
        askLive = ""
        switch end {
        case .done(let reply):
            askThreads[id, default: []].append(.mel(AskReply.parse(reply, options: question.options.count)))
        case .stopped(.user), .refused:
            break
        case .stopped(let reason):
            problems[.ask] = Self.message(reason)
        }
    }
}
