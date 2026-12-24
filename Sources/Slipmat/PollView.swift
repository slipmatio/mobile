import SwiftUI

/// Lays the poll of a live event over the page: a card, or a bar after the user makes it small.
struct PollLayer: View {
    let polls: PollStore
    /// Shows the bar in place of the card.
    let isSmall: Bool
    /// Another layer shows the other one.
    var hasBar = true
    var hasCard = true
    @Binding var problem: ActionProblem?

    var body: some View {
        // For the reason, see "content runs over the screen edges and ignores its padding" in `learnings.md`.
        GeometryReader { space in
            ZStack(alignment: .top) {
                if let poll = polls.visible {
                    if isSmall {
                        if hasBar {
                            PollBar(poll: poll, polls: polls)
                                .transition(.opacity.combined(with: .offset(y: -12)))
                                .id("bar")
                        }
                    } else if hasCard {
                        PollCard(poll: poll, polls: polls, maxHeight: space.size.height, problem: $problem)
                            .transition(.opacity.combined(with: .offset(y: -24)))
                            .id(poll.id)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(.snappy(duration: 0.3), value: isSmall)
            .animation(.snappy(duration: 0.3), value: polls.visible?.id)
        }
    }
}

/// The poll while it is small. A tap opens it.
struct PollBar: View {
    static let height: CGFloat = 54
    let poll: Poll
    let polls: PollStore
    @State private var taps = 0

    var body: some View {
        HStack(spacing: 0) {
            Button {
                polls.isSmall = false
                taps += 1
            } label: {
                HStack(spacing: 11) {
                    Symbol("chart.bar.fill", size: 17)
                        .foregroundStyle(Theme.link)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(poll.question)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(polls.showsResults ? "\(poll.status(polls)) · \(poll.voteCount)" : "Tap to vote")
                            .font(.system(size: 12.5))
                            .foregroundStyle(polls.showsResults ? Theme.preview : Theme.link)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 16)
                .frame(height: Self.height)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Show poll: \(poll.question)"))
            PollButton(symbol: "xmark", label: "Dismiss poll") { polls.dismiss() }
                .padding(.trailing, 6)
        }
        .floatingPanel()
        // While the user types, there is no room for the card.
        .closesKeyboard(trigger: taps)
    }
}

struct PollCard: View {
    private static let headerHeight: CGFloat = 46
    private static let footerHeight: CGFloat = 60
    let poll: Poll
    let polls: PollStore
    let maxHeight: CGFloat
    @Binding var problem: ActionProblem?
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(poll.question)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 4)
                    ForEach(poll.options) { option in
                        PollRow(poll: poll, option: option, polls: polls)
                    }
                }
                .padding(.horizontal, 16)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
            }
            #if !os(Android)
            .scrollBounceBehavior(.basedOnSize)
            #endif
            .frame(height: max(0, min(contentHeight, maxHeight - Self.headerHeight - Self.footerHeight)))
            footer
        }
        #if !os(Android)
        .contentShape(Rectangle())
        #endif
        // Otherwise a tap between the buttons goes to the chat behind the card.
        .onTapGesture {}
        .floatingPanel()
        .animation(.easeOut(duration: 0.35), value: poll)
        .animation(.snappy(duration: 0.3), value: polls.showsResults)
        .sensoryFeedback(.selection, trigger: polls.selection)
        .sensoryFeedback(.success, trigger: polls.ownVotes.isEmpty) { $0 && !$1 }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Symbol("chart.bar.fill", size: 13)
                Text("Poll · \(poll.status(polls))")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.link)
            .frame(maxWidth: .infinity, alignment: .leading)
            PollButton(symbol: "chevron.down", isFlipped: true, label: "Make poll small") { polls.isSmall = true }
            PollButton(symbol: "xmark", label: "Dismiss poll") { polls.dismiss() }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(height: Self.headerHeight)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text(polls.showsResults ? poll.voteCount : "Vote to see the results")
                .font(.system(size: 13))
                .foregroundStyle(Theme.preview)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !polls.showsResults {
                Button {
                    $problem.attempt(orSay: "Could not save your vote") { try await polls.vote() }
                } label: {
                    Text(polls.isVoting ? "Voting…" : "Vote")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .eventButton(isWide: false, minWidth: 92, color: Theme.accent)
                }
                .buttonStyle(PressableButtonStyle())
                .opacity(canVote ? 1 : 0.4)
                .disabled(!canVote)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: Self.footerHeight)
    }

    private var canVote: Bool { !polls.selection.isEmpty && !polls.isVoting }
}

/// An option, and after the vote its result.
struct PollRow: View {
    let poll: Poll
    let option: Poll.Option
    let polls: PollStore

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        Button {
            polls.toggle(option)
        } label: {
            HStack(spacing: 10) {
                if !polls.showsResults {
                    mark
                } else if isOwn {
                    Symbol("checkmark", size: 13)
                        .foregroundStyle(Theme.link)
                        .frame(width: 20)
                }
                Text(option.label)
                    .font(.system(size: 16, weight: isOwn || isSelected ? .semibold : .regular))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if polls.showsResults {
                    Text("\(Int((share * 100).rounded()))%")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isOwn ? .white : Theme.preview)
                        .fixedSize()
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .background {
                ZStack {
                    Color.white.opacity(isSelected ? 0.14 : 0.07)
                    (isOwn ? Theme.accent.opacity(0.5) : Color.white.opacity(0.13))
                        .scaleEffect(x: polls.showsResults ? share : 0, y: 1, anchor: .leading)
                }
            }
            .clipShape(shape)
            .overlay { shape.stroke(isSelected ? Theme.link : Color.white.opacity(0.1), lineWidth: 1) }
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(polls.showsResults || polls.isVoting)
        .accessibilityAddTraits(isOwn || isSelected ? .isSelected : [])
    }

    private var share: Double { poll.share(of: option) }
    private var isOwn: Bool { polls.ownVotes.contains(option.id) }
    private var isSelected: Bool { !polls.showsResults && polls.selection.contains(option.id) }

    /// Round if the user can pick only one.
    private var mark: some View {
        let shape = RoundedRectangle(cornerRadius: poll.takesMany ? 6 : 10)
        return ZStack {
            if isSelected {
                shape.fill(Theme.accent)
                Symbol("checkmark", size: 10)
            } else {
                shape.stroke(Color.white.opacity(0.45), lineWidth: 1.5)
            }
        }
        .frame(width: 20, height: 20)
    }
}

struct PollButton: View {
    let symbol: String
    var isFlipped = false
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Symbol(symbol, size: 14)
                .foregroundStyle(Theme.preview)
                .rotationEffect(.degrees(isFlipped ? 180 : 0))
                .frame(width: 40, height: 44)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

@MainActor private extension Poll {
    func status(_ polls: PollStore) -> String {
        if isClosed { return "Final results" }
        if polls.showsResults { return "Live results" }
        return takesMany ? "Pick any" : "Pick one"
    }

    var voteCount: String { totalVotes == 1 ? "1 vote" : "\((totalVotes ?? 0).formatted()) votes" }
}
