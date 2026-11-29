import SwiftUI
import MelSpec

/// V2-42 Ask Mel (design/v2 V2-42-Ask-Center): the talk about the intake question on screen takes the
/// center column; the sidebar and the question card stay. A Use chip under a reply answers the card.
struct BoardAsk: View {
    let session: SpecSession

    @State private var draft = ""
    @FocusState private var focused: Bool

    private static let examples = ["Which one fits my project best, and why?", "Compare the options in two lines each.", "What changes later if I pick wrong?"]

    private var card: Card? { session.spec.intakeCard }
    private var number: Int {
        let asked = session.spec.questions.filter { $0.round == .intake }
        return (asked.firstIndex { $0.id == card?.id } ?? 0) + 1
    }
    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !session.isRunning }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.x16) {
                        if session.askThread.isEmpty, !session.isAskingMel { intro }
                        ForEach(Array(session.askThread.enumerated()), id: \.offset) { _, message in
                            if message.fromUser { bubble(message.reply.text) } else { reply(message.reply) }
                        }
                        if session.isAskingMel { replying }
                        if let problem = session.problems[.ask] {
                            Text(problem).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.cautionText)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .frame(maxWidth: Theme.Size.askColumn)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Space.x20)
                    .padding(.horizontal, Theme.Space.x24)
                }
                .onChange(of: session.askThread.count) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: session.askLive) { proxy.scrollTo("end", anchor: .bottom) }
            }
            composer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Theme.Colors.label)
        .animation(.board, value: session.askThread.count)
        .onAppear { focused = true }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.x12) {
            Button { close() } label: {
                HStack(spacing: Theme.Space.x4) {
                    DesignIcon(glyph: .chevronLeft, size: 12, weight: 1.8)
                    Text("Plan").textStyle(Theme.Text.body)
                }
                .foregroundStyle(Theme.Colors.link)
                .padding(.leading, Theme.Space.x4)
                .padding(.trailing, Theme.Space.x8)
                .frame(height: Theme.Size.askControl)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 0) {
                Text("Ask Mel").textStyle(Theme.Text.toolbarTitle).accessibilityAddTraits(.isHeader)
                Text("About question \(number): \(card?.text ?? "")")
                    .textStyle(Theme.Text.callout)
                    .foregroundStyle(Theme.Colors.secondaryLabel)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { close() } label: {
                DesignIcon(glyph: .close, size: 10, weight: 2.2)
                    .foregroundStyle(Theme.Colors.bodyLabel)
                    .frame(width: Theme.Size.askControl, height: Theme.Size.askControl)
                    .background(Theme.Colors.badgeFill, in: Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
        }
        .padding(EdgeInsets(top: Theme.Space.x8, leading: Theme.Space.x20, bottom: Theme.Space.x8, trailing: Theme.Space.x16))
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Colors.separatorLight).frame(height: 0.5) }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            Text("Not sure which to pick? Ask anything about this question. Mel answers from your idea and your answers so far.")
                .textStyle(Theme.Text.bodyLoose)
                .foregroundStyle(Theme.Colors.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
            Text("For example").textStyle(Theme.Text.captionBold).foregroundStyle(Theme.Colors.secondaryLabel)
            VStack(alignment: .leading, spacing: Theme.Space.x6) {
                ForEach(Self.examples, id: \.self) { example in
                    Button { send(example) } label: {
                        Text(example)
                            .textStyle(Theme.Text.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Theme.Space.x12)
                            .frame(minHeight: 36)
                            .surface(.clear, .answerRow, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
                            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.box))
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isRunning)
                }
            }
        }
    }

    private func bubble(_ text: String) -> some View {
        Text(text)
            .textStyle(Theme.Text.body)
            .foregroundStyle(Theme.Colors.onAccent)
            .textSelection(.enabled)
            .padding(.vertical, Theme.Space.x8)
            .padding(.horizontal, Theme.Space.x12)
            .background(Theme.Colors.accent, in: UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.askBubble, bottomLeadingRadius: Theme.Radius.askBubble,
                                                                       bottomTrailingRadius: Theme.Radius.askBubbleTail, topTrailingRadius: Theme.Radius.askBubble))
            .frame(maxWidth: Theme.Size.askColumn * 0.78, alignment: .trailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func reply(_ reply: AskReply) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.x10) {
            MelMark(size: Theme.Size.askMark)
            VStack(alignment: .leading, spacing: Theme.Space.x8) {
                Text(reply.text).textStyle(Theme.Text.bodyLoose).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if reply.good != nil || reply.watch != nil {
                    HStack(alignment: .top, spacing: Theme.Space.x8) {
                        if let good = reply.good { note("Good", good, label: Theme.Colors.successBadgeText, fill: Theme.Colors.askGoodFill) }
                        if let watch = reply.watch { note("Watch out", watch, label: Theme.Colors.warningBadgeText, fill: Theme.Colors.askWatchFill) }
                    }
                }
                if let card, !reply.use.isEmpty {
                    HStack(spacing: Theme.Space.x6) {
                        ForEach(reply.use, id: \.self) { index in
                            if card.options.indices.contains(index) { useChip(card.options[index], index: index) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func note(_ title: String, _ text: String, label: Color, fill: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(title).textStyle(Theme.Text.captionBold).foregroundStyle(label)
            Text(text).textStyle(Theme.Text.calloutLoose).foregroundStyle(Theme.Colors.bodyLabel).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Theme.Space.x10)
        .padding(.horizontal, Theme.Space.x12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.box))
    }

    private func useChip(_ option: Option, index: Int) -> some View {
        Button { Task { await session.answerIntake(.option(index, note: nil)) } } label: {
            Text("Use “\(option.label)”")
                .textStyle(Theme.Text.calloutMedium)
                .foregroundStyle(option.suggested ? Theme.Colors.likely : Theme.Colors.label)
                .lineLimit(1)
                .padding(.horizontal, Theme.Space.x12)
                .frame(height: Theme.Size.askControl)
                .surface(option.suggested ? Theme.Colors.askButton : Theme.Colors.background, option.suggested ? .askChipLikely : .answerRow, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Answers the question with this and closes Ask Mel")
    }

    private var replying: some View {
        HStack(alignment: .top, spacing: Theme.Space.x10) {
            MelMark(size: Theme.Size.askMark)
            if session.askLive.isEmpty {
                HStack(spacing: Theme.Space.x8) {
                    ProgressView().controlSize(.mini)
                    Text("Mel is thinking…").textStyle(Theme.Text.callout).foregroundStyle(Theme.Colors.secondaryLabel)
                }
                .frame(minHeight: Theme.Size.askMark)
            } else {
                Text(session.askLive).textStyle(Theme.Text.bodyLoose).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x6) {
            HStack(alignment: .bottom, spacing: Theme.Space.x8) {
                TextField("Ask anything about this question, in your own words.", text: $draft, axis: .vertical)
                    .lineLimit(2...6)
                    .textFieldStyle(.plain)
                    .textStyle(Theme.Text.body)
                    .focused($focused)
                    .onSubmit { send(draft) }
                    .padding(.vertical, Theme.Space.x2)
                    .accessibilityLabel("Ask about this question")
                if session.isAskingMel {
                    Button { Task { await session.stop() } } label: {
                        DesignIcon(glyph: .stop, size: 12).foregroundStyle(Theme.Colors.onAccent)
                            .frame(width: Theme.Size.askControl, height: Theme.Size.askControl)
                            .background(Theme.Colors.label, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop")
                } else {
                    Button { send(draft) } label: {
                        DesignIcon(glyph: .arrowUp, size: 12).foregroundStyle(Theme.Colors.onAccent)
                            .frame(width: Theme.Size.askControl, height: Theme.Size.askControl)
                            .background(canSend ? Theme.Colors.accent : Theme.Colors.askSendOff, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityLabel("Send")
                }
            }
            .padding(EdgeInsets(top: Theme.Space.x10, leading: Theme.Space.x14, bottom: Theme.Space.x10, trailing: Theme.Space.x10))
            .surface(Theme.Colors.freeAnswerFill, .composer, in: RoundedRectangle(cornerRadius: Theme.Radius.panel))
            Text("This talk stays out of the spec; only the answer you pick is used. About 2k tokens a reply.")
                .textStyle(Theme.Text.caption)
                .foregroundStyle(Theme.Colors.secondaryLabel)
        }
        .frame(maxWidth: Theme.Size.askColumn)
        .frame(maxWidth: .infinity)
        .padding(EdgeInsets(top: Theme.Space.x12, leading: Theme.Space.x24, bottom: Theme.Space.x16, trailing: Theme.Space.x24))
        .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.separatorLight).frame(height: 0.5) }
    }

    private func send(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !session.isRunning else { return }
        draft = ""
        Task { await session.ask(text) }
    }

    private func close() {
        Task { await session.closeAsk() }
    }
}

#Preview("V2-42 Ask Mel, a talk") {
    BoardAsk(session: PreviewData.askSession).frame(width: 660, height: 744)
}

#Preview("V2-42 Ask Mel, replying") {
    BoardAsk(session: PreviewData.askReplyingSession).frame(width: 660, height: 744)
}

#Preview("V2-42 Ask Mel, just opened") {
    BoardAsk(session: PreviewData.askEmptySession).frame(width: 660, height: 744)
}
