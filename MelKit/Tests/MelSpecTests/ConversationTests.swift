import Testing
@testable import MelSpec

struct ConversationTests {
    @Test func onlyFilesChangedSinceTheConversationSawThemAreSentAgain() {
        var conversation = Conversation(id: "s1")
        var documents: [DocKind: String] = [.requirements: "# Requirements\n", .tasks: "# Tasks\n"]
        #expect(conversation.unseen([.requirements, .tasks], in: documents) == [.requirements, .tasks])

        conversation.saw(documents)
        #expect(conversation.unseen([.requirements, .tasks], in: documents).isEmpty)

        documents[.tasks] = "# Tasks\n\n- [ ] 1. Store\n"   // an edit by hand, an Undo or a scope move
        #expect(conversation.unseen([.requirements, .tasks], in: documents) == [.tasks])

        conversation.forget([.requirements])   // edits it sent that weren't placed
        #expect(conversation.unseen([.requirements, .tasks], in: documents) == [.requirements, .tasks])
    }

    @Test func fingerprintsAreStable() {
        #expect(Conversation.fingerprint("") == 14_695_981_039_346_656_037)
        #expect(Conversation.fingerprint("a") == 12_638_187_200_555_641_996)
    }
}

struct ConversationEditTests {
    private let requirements = """
    # Requirements

    ## 1. Booking

    - [First version] 1.1 THE APP SHALL book a spot.
    - [First version] 1.2 THE APP SHALL cancel a booking.

    ## 2. Waitlist

    - [First version] 2.1 THE APP SHALL keep a waitlist.

    ## 3. Packs

    - [Later] 3.1 THE APP SHALL sell class packs.
    - [First version] 3.2 THE APP SHALL show a pack's balance.

    """

    /// What the conversation holds once it applies the told edits is the file on disk (OQ #36).
    @Test(arguments: [
        ("- [First version] 2.1", "- [Later] 2.1"),                                      // a scope move
        ("## 2. Waitlist\n\n- [First version] 2.1 THE APP SHALL keep a waitlist.\n\n", ""), // Remove
        ("- [First version] 1.2 THE APP SHALL cancel a booking.\n", ""),                 // a line out
        ("## 3. Packs\n", "## 3. Packs\n\n- [First version] 3.0 THE APP SHALL list packs.\n"), // a line in
        ("\n- [First version] 3.2 THE APP SHALL show a pack's balance.\n", "\n"),        // at the end
        ("# Requirements\n", "# Requirements (kept)\n"),                                 // at the start
    ])
    func toldEditsRebuildTheFile(_ old: String, _ new: String) throws {
        let edited = requirements.replacingOccurrences(of: old, with: new)
        #expect(edited != requirements)
        var conversation = Conversation(id: "s1")
        conversation.saw([.requirements: requirements])
        conversation.edited(.requirements, from: requirements, to: edited)

        let pending = try #require(conversation.pending)
        #expect(Change(edits: pending).apply(to: [.requirements: requirements])?[.requirements] == edited)
        #expect(pending.allSatisfy { $0.old.count + $0.new.count < 250 })   // a few lines, not the file
        #expect(conversation.unseen([.requirements], in: [.requirements: edited]).isEmpty)
        #expect(conversation.pendingNote?.contains(#""file":"requirements""#) == true)
    }

    @Test func editsInARowApplyInOrder() throws {
        let moved = requirements.replacingOccurrences(of: "- [First version] 2.1", with: "- [Later] 2.1")
        let back = moved.replacingOccurrences(of: "- [Later] 2.1", with: "- [First version] 2.1")
        let other = back.replacingOccurrences(of: "- [Later] 3.1", with: "- [First version] 3.1")
        var conversation = Conversation(id: "s1")
        conversation.saw([.requirements: requirements])
        conversation.edited(.requirements, from: requirements, to: moved)
        conversation.edited(.requirements, from: moved, to: back)
        conversation.edited(.requirements, from: back, to: other)
        #expect(Change(edits: try #require(conversation.pending)).apply(to: [.requirements: requirements])?[.requirements] == other)
    }

    /// A file the conversation doesn't hold as it was, or an edit longer than the file, goes whole.
    @Test func otherwiseTheFileGoesWhole() {
        var conversation = Conversation(id: "s1")
        conversation.edited(.requirements, from: requirements, to: requirements + "x")
        #expect(conversation.pending == nil)
        #expect(conversation.unseen([.requirements], in: [.requirements: requirements + "x"]) == [.requirements])

        conversation.saw([.requirements: requirements])
        conversation.edited(.requirements, from: requirements, to: "# Requirements\n\nShort now.\n")
        #expect(conversation.pending == nil)
        #expect(conversation.unseen([.requirements], in: [.requirements: "# Requirements\n\nShort now.\n"]) == [.requirements])
    }

    @Test func forgettingAFileDropsItsEdits() {
        var conversation = Conversation(id: "s1")
        conversation.saw([.requirements: requirements])
        conversation.edited(.requirements, from: requirements, to: requirements.replacingOccurrences(of: "[Later] 3.1", with: "[First version] 3.1"))
        conversation.forget([.requirements])
        #expect(conversation.pending == [])
        #expect(conversation.pendingNote == nil)
    }
}
