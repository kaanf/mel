import Foundation
import Testing
@testable import MelSpec

struct TokensTests {
    @Test(arguments: [(0, "0"), (850, "850"), (1_000, "1.0k"), (1_820, "1.8k"), (9_949, "9.9k"), (9_950, "10k"), (41_300, "41k"), (141_600, "142k")])
    func text(_ tokens: Int, _ expected: String) {
        #expect(TokenStep.text(tokens) == expected)
    }

    @Test func tokensSumPerStepInPopoverOrder() {
        var spec = Spec(name: "Yoga", idea: "x", size: .feature, folder: URL(filePath: "/tmp/yoga/specs/yoga"))
        #expect(spec.tokenTotal == 0)
        #expect(spec.tokenSteps.isEmpty)
        spec.addTokens(1_800, to: .changes)
        spec.addTokens(4_000, to: TokenStep(file: .requirements))
        spec.addTokens(200, to: .changes)
        spec.addTokens(900, to: .questions)
        #expect(spec.tokenTotal == 6_900)
        #expect(spec.tokenSteps.map(\.step) == [.questions, .requirements, .changes])
        #expect(spec.tokenSteps.map(\.tokens) == [900, 4_000, 2_000])
        #expect(spec.tokenSteps.map(\.step.title) == ["Questions", "REQUIREMENTS.md", "Changes"])
    }

    @Test func stateWithoutTokensDecodes() throws {
        let spec = Spec(name: "Yoga", idea: "x", folder: URL(filePath: "/tmp/yoga/specs/yoga"))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(spec)) as? [String: Any])
        #expect(object["tokens"] == nil)
        object["tokens"] = ["changes": 1_800, "requirements": 4_000]
        let decoded = try JSONDecoder().decode(Spec.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.tokens == [.changes: 1_800, .requirements: 4_000])
    }

    /// Kingdom and Dynasty's REQUIREMENTS.md draft, then the change run for its cards: the change
    /// writes the 23.9k-token draft to the cache, and that goes on the draft's own row.
    @Test func aDraftsReadBackGoesOnItsOwnRow() {
        var spec = Spec(name: "Kingdom", idea: "x", size: .feature, folder: URL(filePath: "/tmp/k/specs/k"))
        spec.conversation = Conversation(id: "s1")
        spec.addTurn(30_000, output: 23_900, cacheWrite: 6_000, to: TokenStep(file: .requirements))
        spec.addTurn(49_400, output: 4_600, cacheWrite: 44_800, to: .changes)
        #expect(spec.tokens == [.requirements: 53_900, .changes: 25_500])
        #expect(spec.tokenTotal == 79_400)

        // Never more than the turn wrote; a new conversation has no reply to read back.
        spec.addTurn(3_000, output: 900, cacheWrite: 2_000, to: .changes)
        #expect(spec.tokens?[.changes] == 25_500 + 1_000 + 2_000)
        spec.conversation = Conversation(id: "s2")
        spec.addTurn(5_000, output: 1_000, cacheWrite: 4_000, to: .changes)
        #expect(spec.tokens?[.changes] == 28_500 + 5_000)
    }
}
