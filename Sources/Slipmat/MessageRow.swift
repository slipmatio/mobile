import SwiftUI

struct MessageRow: View {
    struct Item: Identifiable {
        var message: ChatMessage
        let isOwn: Bool
        /// The day to name above the message, for the first message of each day.
        var day: String?
        var isFirstUnread = false
        /// The messages of one person within some minutes are a group. The first has the name and the last the avatar.
        var startsGroup = true
        var endsGroup = true

        var id: String { message.id }
    }

    @Environment(ChatSession.self) private var chats
    let row: Item
    let chat: Chat
    let openPhoto: (URL) -> Void
    let openProfile: (_ pid: String) -> Void
    let openPost: (ChatMessage) -> Void
    let react: (Reaction, ChatMessage) -> Void
    @Environment(\.windowWidth) private var windowWidth
    @Environment(MessageFocus.self) private var focus
    @State private var place = BubblePlace()

    private var message: ChatMessage { row.message }

    var body: some View {
        VStack(spacing: 0) {
            if let day = row.day {
                NoticePill(text: day)
                    .padding(.top, 14)
                    .padding(.bottom, 8)
            }
            if row.isFirstUnread {
                Text("Unread messages")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.link)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(Theme.panel)
                    .padding(.vertical, 8)
            }
            if message.isSystem {
                Text(message.text)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .padding(.vertical, 6)
            } else {
                bubbleLine
                    .padding(.top, row.startsGroup ? 8 : 2)
            }
        }
    }

    private var bubbleLine: some View {
        HStack(alignment: .bottom, spacing: 6) {
            if !row.isOwn, !chat.isDirect {
                if row.endsGroup {
                    avatar
                } else {
                    Color.clear
                        .frame(width: 34, height: 1)
                }
            }
            let isHeld = focus.item?.bubble.row.id == row.id
            let isHidden = isHeld && focus.isLifted
            bubble
                .opacity(isHidden ? 0 : 1)
                // The end of the touch must not tap a button in the bubble.
                .disabled(isHidden)
                .onHold(place, isHeld: isHeld) {
                    let actions = actions
                    // A post on its way has nothing to show.
                    guard message.delivery == nil || !actions.isEmpty else { return }
                    focus.show(.init(bubble: bubble, place: place, maxWidth: maxWidth, actions: actions))
                }
                .frame(maxWidth: .infinity, alignment: row.isOwn ? .trailing : .leading)
        }
        // Padding keeps the other side free. With a `Spacer`, a new row on Android first gets the full width, and its
        // height changes after the list has scrolled to it.
        .padding(.leading, row.isOwn ? 64 : 8)
        .padding(.trailing, row.isOwn ? 8 : chat.isDirect ? 64 : 44)
    }

    private var bubble: MessageBubble {
        MessageBubble(
            row: row, chat: chat, showsName: !chat.isDirect && row.startsGroup, mediaWidth: min(300, maxWidth),
            openPhoto: openPhoto, openProfile: openProfile, openPost: { openPost(message) },
            react: { react($0, message) })
    }

    /// The avatar and the padding of `bubbleLine` take the rest of the window.
    private var maxWidth: CGFloat { windowWidth - (row.isOwn || chat.isDirect ? 72 : 92) }

    @ViewBuilder private var avatar: some View {
        let avatar = Avatar(writerOf: message, in: chat, chats, size: 34)
        if chat.leadsToProfile(message) {
            Button {
                openProfile(message.pid)
            } label: {
                avatar
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(message.nick))
        } else {
            avatar
        }
    }

    private var actions: [MessageAction] {
        var actions: [MessageAction] = []
        // A post has its own copy button, because its text is only a summary.
        if message.post == nil, !message.text.isEmpty {
            actions.append(MessageAction(title: "Copy", symbol: "doc.on.doc") { Clipboard.copy(message.text) })
        }
        if let url = message.cards.first?.url, message.text != url.absoluteString {
            actions.append(MessageAction(title: "Copy link", symbol: "link") { Clipboard.copy(url.absoluteString) })
        }
        if message.delivery == .sending, message.photo != nil {
            actions.append(MessageAction(title: "Cancel sending", symbol: "xmark", isDestructive: true) {
                chats.cancel(message, in: chat)
            })
        }
        if case .failed = message.delivery {
            actions.append(MessageAction(title: "Try again", symbol: "arrow.clockwise") {
                chats.deliver(message, in: chat)
            })
            actions.append(MessageAction(title: "Delete", symbol: "trash", isDestructive: true) { chat.remove(message) })
        }
        return actions
    }
}

extension MessageRow.Item {
    @MainActor static func items(of chat: Chat, firstUnreadID: String?, ownPID: String) -> [Self] {
        let calendar = Calendar.current
        var items: [Self] = []
        for message in chat.messages {
            var item = Self(message: message, isOwn: message.pid == ownPID && !message.isSystem)
            item.isFirstUnread = message.id == firstUnreadID
            let previous = items.last?.message
            if previous.map({ calendar.isDate($0.createdAt, inSameDayAs: message.createdAt) }) != true {
                item.day = dayName(message.createdAt)
            }
            if let previous, item.day == nil, !item.isFirstUnread, !previous.isSystem, !message.isSystem,
               previous.pid == message.pid, chat.isFromArtist(previous) == chat.isFromArtist(message),
               // Below a "/me" message, which has no name above it, an artist's message would look like one of the member.
               !(previous.isAction && chat.isFromArtist(previous)),
               message.createdAt.timeIntervalSince(previous.createdAt) < 300 {
                item.startsGroup = false
                items[items.count - 1].endsGroup = false
            }
            items.append(item)
        }
        return items
    }

    private static func dayName(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return date.formatted(.dateTime.day().month(.wide))
        }
        return date.formatted(.dateTime.day().month(.wide).year())
    }
}

struct NoticePill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Theme.panel)
            .clipShape(Capsule())
    }
}
