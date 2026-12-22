import SwiftUI

/// The members to choose from while the user types a mention, best match first.
struct MentionList: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    @Binding var caret: Int?

    private static let rowHeight: CGFloat = 48

    var body: some View {
        let typed = chat.isDirect ? nil : caret.flatMap { TypedMention(in: chat.draft, caret: $0) }
        let people = typed.map { chats.mentionMatches($0.query, in: chat) } ?? []
        ZStack(alignment: .bottom) {
            if let typed, !people.isEmpty {
                list(people) { caret = typed.complete(with: $0.nick, in: &chat.draft) }
                    // For this and the ID, see "a view appears without its transition" in `learnings.md`.
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity.combined(with: .offset(y: 16)))
                    .id("members")
            }
        }
        .animation(.snappy(duration: 0.22), value: people.map(\.pid))
    }

    private func list(_ people: [Profile], choose: @escaping (Profile) -> Void) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(people, id: \.pid) { person in
                        Button {
                            choose(person)
                        } label: {
                            row(person, isLast: person.pid == people.last?.pid)
                        }
                        .buttonStyle(MentionButtonStyle())
                    }
                }
                // Only the height of the list moves. Rows that move too would cross each other.
                .animation(nil, value: people.map(\.pid))
            }
            #if !os(Android)
            .scrollBounceBehavior(.basedOnSize)
            #endif
            .onChange(of: people.first?.pid) {
                if let best = people.first { proxy.scrollTo(best.pid, anchor: .top) }
            }
        }
        // Half a row shows that there are more.
        .frame(maxHeight: Self.rowHeight * min(CGFloat(people.count), 4.5))
        .mentionPanel()
        .padding(.horizontal, 12)
        #if !os(Android)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Members")
        #endif
    }

    private func row(_ person: Profile, isLast: Bool) -> some View {
        HStack(spacing: 12) {
            Avatar(person, size: 32)
                #if !os(Android)
                // Without this, the initials show through the photo while the list fades. `compositingGroup` has no effect.
                .drawingGroup()
                #endif
            HStack(spacing: 7) {
                Text(person.nick)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    #if !os(Android)
                    // Android gives the first text its full width without this.
                    .layoutPriority(1)
                    #endif
                if let name = person.name, !name.isEmpty, name != person.nick {
                    Text(name)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.muted)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if chats.isOnline(person.pid) {
                Text("online")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.link)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: Self.rowHeight)
        .overlay(alignment: .bottom) {
            if !isLast {
                Color.white.opacity(0.08)
                    .frame(height: 0.5)
                    .padding(.leading, 58)
            }
        }
        #if !os(Android)
        .contentShape(Rectangle())
        #endif
    }
}

private struct MentionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.12 : 0))
    }
}

private extension View {
    @ViewBuilder func mentionPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 21)
        #if os(Android)
        background(Theme.panel).clipShape(shape)
        #else
        if #available(iOS 26, macOS 26, *) {
            // The tint keeps the colors of the messages behind the names faint.
            clipShape(shape).glassEffect(.regular.tint(Theme.panel.opacity(0.7)), in: shape)
        } else {
            background(Theme.panel).clipShape(shape).shadow(color: .black.opacity(0.35), radius: 14, y: 4)
        }
        #endif
    }
}
