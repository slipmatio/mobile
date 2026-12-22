import SwiftUI

/// The members to choose from while the user types a mention.
struct MentionList: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    @Binding var caret: Int?

    var body: some View {
        let typed = chat.isDirect ? nil : caret.flatMap { TypedMention(in: chat.draft, caret: $0) }
        CompletionList(
            label: "Members", items: typed.map { chats.mentionMatches($0.query, in: chat) } ?? [], rowHeight: 48,
            lineInset: 58
        ) { person in
            if let typed { caret = typed.complete(with: person.nick, in: &chat.draft) }
        } row: { person in
            row(person)
        }
    }

    private func row(_ person: Profile) -> some View {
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
    }
}
