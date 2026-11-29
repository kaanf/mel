import Testing
@testable import MelSpec

struct AskTests {
    @Test func replyReadsGoodWatchAndUse() {
        let reply = AskReply.parse("""
        A good fit: your app is Android, so both sides are Kotlin.

        Good: one language with the app.
        **Watch out:** heavier to host than Go.
        Use: 2, 5, 1
        """, options: 3)
        #expect(reply.text == "A good fit: your app is Android, so both sides are Kotlin.")
        #expect(reply.good == "one language with the app.")
        #expect(reply.watch == "heavier to host than Go.")
        #expect(reply.use == [1, 0])
    }

    @Test func plainReplyIsAllText() {
        let reply = AskReply.parse("It depends on who pays.\nAsk the studio first.", options: 2)
        #expect(reply == AskReply(text: "It depends on who pays.\nAsk the studio first."))
    }

    @Test func talkAndOptionsText() {
        let question = Question(id: "q1", title: "Which backend?", why: "", shapes: .architecture,
                                options: [Option(label: "Go", note: "Light"), Option(label: "Kotlin", note: "")])
        #expect(question.optionsText == "1. Go: Light\n2. Kotlin")
        #expect([AskMessage]().talkText == "(nothing yet)")
        #expect([AskMessage.user("Kotlin?"), .mel(AskReply(text: "Fits."))].talkText == "User: Kotlin?\nMel: Fits.")
    }
}
