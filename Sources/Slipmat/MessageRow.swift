import SwiftUI

struct MessageRow: View {
    struct Item: Identifiable {
        let message: ChatMessage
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
    @Environment(\.windowWidth) private var windowWidth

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
            MessageBubble(
                row: row, chat: chat, showsName: !chat.isDirect && row.startsGroup, mediaWidth: mediaWidth,
                openPhoto: openPhoto, openProfile: openProfile, openPost: { openPost(message) })
            .contextMenu { menu }
            .frame(maxWidth: .infinity, alignment: row.isOwn ? .trailing : .leading)
        }
        // Padding keeps the other side free. With a `Spacer`, a new row on Android first gets the full width, and its
        // height changes after the list has scrolled to it.
        .padding(.leading, row.isOwn ? 64 : 8)
        .padding(.trailing, row.isOwn ? 8 : chat.isDirect ? 64 : 44)
    }

    /// The avatar and the padding of `bubbleLine` take the rest of the window.
    private var mediaWidth: CGFloat {
        min(300, windowWidth - (row.isOwn || chat.isDirect ? 72 : 92))
    }

    @ViewBuilder private var avatar: some View {
        if message.isArtist {
            Avatar(photoURL: chat.photoURL, initials: Avatar.initials(of: message.nick), colorKey: message.nick, size: 34)
        } else {
            Button {
                openProfile(message.pid)
            } label: {
                Avatar(
                    photoURL: chats.profiles[message.pid]?.photo, initials: Avatar.initials(of: message.nick),
                    colorKey: message.pid, size: 34)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(message.leadsToProfile)
            .accessibilityLabel(Text(message.nick))
        }
    }

    @ViewBuilder private var menu: some View {
        // A post has its own copy button, because its text is only a summary.
        if message.post == nil, !message.text.isEmpty {
            Button("Copy") { Clipboard.copy(message.text) }
        }
        if let url = message.cards.first?.url, message.text != url.absoluteString {
            Button("Copy link") { Clipboard.copy(url.absoluteString) }
        }
        if message.delivery == .sending, message.photo != nil {
            Button("Cancel sending", role: .destructive) { chats.cancel(message, in: chat) }
        }
        if case .failed = message.delivery {
            Button("Try again") { chats.deliver(message, in: chat) }
            Button("Delete", role: .destructive) { chat.remove(message) }
        }
    }
}

extension MessageRow.Item {
    static func items(_ messages: [ChatMessage], firstUnreadID: String?, ownPID: String) -> [Self] {
        let calendar = Calendar.current
        var items: [Self] = []
        for message in messages {
            var item = Self(message: message, isOwn: message.pid == ownPID && !message.isSystem)
            item.isFirstUnread = message.id == firstUnreadID
            let previous = items.last?.message
            if previous.map({ calendar.isDate($0.createdAt, inSameDayAs: message.createdAt) }) != true {
                item.day = dayName(message.createdAt)
            }
            if let previous, item.day == nil, !item.isFirstUnread, !previous.isSystem, !message.isSystem,
               previous.pid == message.pid, previous.isArtist == message.isArtist,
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
