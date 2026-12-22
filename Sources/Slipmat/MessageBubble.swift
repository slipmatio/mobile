import SwiftUI

struct MessageBubble: View {
    @Environment(ChatSession.self) private var chats
    let row: MessageRow.Item
    let showsName: Bool
    let openPhoto: (URL) -> Void
    let openProfile: (_ pid: String) -> Void
    let retry: () -> Void

    private static let cardWidth: CGFloat = 272

    var body: some View {
        let runs = message.visibleRuns
        VStack(alignment: row.isOwn ? .trailing : .leading, spacing: 4) {
            if let emoji = largeEmoji(runs) {
                largeEmojiBody(emoji)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    if hasName { name.padding(.horizontal, 12).padding(.top, 7) }
                    if let photo = message.photoLayout { photoBody(photo, isAlone: runs.isEmpty && !hasReactions) }
                    details(runs, message.cards)
                }
                .frame(width: message.hasFixedWidth ? message.photoLayout?.size.width ?? Self.cardWidth : nil, alignment: .leading)
                .background(row.isOwn ? Theme.ownBubble : Theme.bubble)
                .clipShape(shape)
                .menuPreviewShape(shape)
            }
            if case .failed(let reason) = message.delivery { failure(reason) }
        }
    }

    private var message: ChatMessage { row.message }

    private var hasReactions: Bool { message.reactions?.isEmpty == false }

    /// An action starts with the name of its actor, so it needs no name above it.
    private var hasName: Bool { showsName && !message.isAction && (!row.isOwn || message.isArtist) }

    private var name: some View {
        Button {
            openProfile(message.pid)
        } label: {
            Text(message.nick)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(nameColor)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(message.leadsToProfile)
    }

    private var nameColor: Color {
        if row.isOwn { return .white }
        return message.isArtist ? Theme.link : Theme.nameColor(message.pid)
    }

    private var shape: UnevenRoundedRectangle {
        let tail: CGFloat = row.endsGroup ? 5 : 18
        return UnevenRoundedRectangle(
            topLeadingRadius: 18, bottomLeadingRadius: row.isOwn ? 18 : tail,
            bottomTrailingRadius: row.isOwn ? tail : 18, topTrailingRadius: 18)
    }

    // MARK: Content

    @ViewBuilder private func details(_ runs: [TextRun], _ cards: [LinkCard]) -> some View {
        if let post = message.post {
            VStack(alignment: .leading, spacing: 4) {
                PostCard(post: post, isOwn: row.isOwn)
                if hasReactions { reactions }
            }
            .padding(8)
            .overlay(alignment: .bottomTrailing) {
                if !hasReactions { stamp.padding(.trailing, 12).padding(.bottom, 7) }
            }
        } else if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !runs.isEmpty {
                    Text(attributed(runs, reservesStamp: false))
                        .padding(.horizontal, 4)
                }
                ForEach(cards.indices, id: \.self) { LinkCardView(card: cards[$0], isOwn: row.isOwn) }
                HStack(alignment: .bottom, spacing: 0) {
                    if hasReactions {
                        reactions
                    } else {
                        Spacer(minLength: 0)
                        stamp
                    }
                }
                .padding(.trailing, 4)
            }
            .padding(8)
        } else if !runs.isEmpty || message.isAction {
            VStack(alignment: .leading, spacing: 5) {
                Text(attributed(runs, reservesStamp: !hasReactions))
                if hasReactions { reactions }
            }
            .frame(maxWidth: message.hasFixedWidth ? .infinity : nil, alignment: .leading)
            .overlay(alignment: .bottomTrailing) {
                if !hasReactions { stamp }
            }
            .padding(.horizontal, 12)
            .padding(.top, hasName && message.photo == nil ? 1 : 7)
            .padding(.bottom, 7)
        } else if hasReactions {
            reactions
                .padding(8)
        }
    }

    private func attributed(_ runs: [TextRun], reservesStamp: Bool) -> AttributedString {
        let font = Font.system(size: 17)
        var result = AttributedString()
        if message.isAction {
            var actor = AttributedString("\(message.nick) ")
            actor.font = font.bold().italic()
            result += actor
        }
        for run in runs {
            var part = AttributedString(run.text)
            part.font = run.isMention ? font.weight(.semibold) : message.isAction ? font.italic() : font
            part.foregroundColor = .white
            if let url = run.url {
                part.link = url
                part.foregroundColor = row.isOwn ? .white : Theme.link
                if row.isOwn { part.underlineStyle = .single }
            } else if run.isMention, !row.isOwn {
                part.foregroundColor = Theme.link
            }
            result += part
        }
        if reservesStamp {
            // The time stands beside the last line if there is room, or else below it.
            let icon = message.delivery == nil ? "" : "\u{00A0}\u{00A0}\u{00A0}\u{00A0}\u{00A0}"
            var space = AttributedString(" \u{00A0}\u{00A0}\(time)\(icon)".replacing(" ", with: "\u{00A0}"))
            space.font = .system(size: 12)
            space.foregroundColor = .clear
            result += AttributedString(" ") + space
        }
        return result
    }

    private var time: String { message.createdAt.formatted(date: .omitted, time: .shortened) }

    private var stamp: some View {
        HStack(spacing: 3) {
            Text(time)
                .font(.system(size: 12))
            switch message.delivery {
            case .sending: Symbol("clock", size: 11)
            case .failed: Symbol("exclamationmark.circle.fill", size: 12)
            case nil: EmptyView()
            }
        }
        .foregroundStyle(row.isOwn && !isLargeEmoji ? Theme.ownMuted : Theme.muted)
        .lineLimit(1)
        .fixedSize()
    }

    // MARK: Photo

    private func photoBody(_ photo: (url: URL, size: CGSize), isAlone: Bool) -> some View {
        Button {
            openPhoto(photo.url)
        } label: {
            RemotePhoto(url: photo.url, maxPixels: 1000)
                .frame(width: photo.size.width, height: photo.size.height)
                .background(Theme.photoPlaceholder)
                .clipped()
                .overlay(alignment: .bottomTrailing) {
                    if isAlone { stampPill.padding(7) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo")
        .padding(.top, hasName ? 6 : 0)
    }

    private var stampPill: some View {
        Text(time)
            .font(.system(size: 12))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.black.opacity(0.45))
            .clipShape(Capsule())
    }

    // MARK: Emoji

    /// The text of a message of one to three emoji, which has no bubble.
    private func largeEmoji(_ runs: [TextRun]) -> String? {
        guard message.photo == nil, !message.isAction, runs.count == 1 else { return nil }
        let text = runs[0].text.filter { !$0.isWhitespace }
        let isEmoji = text.allSatisfy { character in
            let scalars = character.unicodeScalars
            return scalars.first?.properties.isEmojiPresentation == true || scalars.contains { $0.value == 0xFE0F }
        }
        return 1...3 ~= text.count && isEmoji ? text : nil
    }

    /// The time of a large emoji is on the background of the screen, not on a bubble.
    private var isLargeEmoji: Bool { largeEmoji(message.visibleRuns) != nil }

    private func largeEmojiBody(_ emoji: String) -> some View {
        VStack(alignment: row.isOwn ? .trailing : .leading, spacing: 2) {
            if hasName { name.padding(.leading, 4) }
            Text(emoji)
                .font(.system(size: 50))
            HStack(spacing: 6) {
                if hasReactions { reactions } else { stamp.padding(.horizontal, 4) }
            }
        }
    }

    // MARK: Reactions and failure

    /// Reactions take the line of the time, so they show it too.
    private var reactions: some View {
        let mine = message.reactions?[chats.account.pid]
        let counts = Dictionary(grouping: (message.reactions ?? [:]).values, by: { $0 }).mapValues(\.count)
        let kinds = Reaction.allCases.filter { counts[$0.rawValue] != nil }
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(kinds, id: \.self) { kind in
                HStack(spacing: 4) {
                    Text(kind.emoji)
                        .font(.system(size: 15))
                    Text("\(counts[kind.rawValue] ?? 0)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(mine == kind.rawValue && row.isOwn ? Theme.ownBubble : .white)
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(reactionColor(isMine: mine == kind.rawValue))
                .clipShape(Capsule())
            }
            if message.hasFixedWidth { Spacer(minLength: 0) }
            stamp
                .padding(.leading, 5)
        }
    }

    private func reactionColor(isMine: Bool) -> Color {
        if row.isOwn { return .white.opacity(isMine ? 1 : 0.2) }
        return isMine ? Theme.accent : .white.opacity(0.1)
    }

    private func failure(_ reason: String) -> some View {
        Button(action: retry) {
            Text("Not sent. \(reason)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: 0xFF8392))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
    }
}

private extension View {
    /// The shape of the view while its context menu is open.
    @ViewBuilder func menuPreviewShape(_ shape: some Shape) -> some View {
        #if os(iOS)
        contentShape(.contextMenuPreview, shape)
        #else
        self
        #endif
    }
}

private enum Reaction: String, CaseIterable {
    case love, fire, laugh, cry
    case thumbsUp = "thumbs_up"
    case thumbsDown = "thumbs_down"
    case handsUp = "hands_up"

    var emoji: String {
        switch self {
        case .love: "❤️"
        case .fire: "🔥"
        case .laugh: "😂"
        case .cry: "😢"
        case .thumbsUp: "👍"
        case .thumbsDown: "👎"
        case .handsUp: "🙌"
        }
    }
}

private extension ChatMessage {
    /// Photos and cards set the width of the bubble, and the text adapts to it.
    var hasFixedWidth: Bool { photo != nil || post != nil || !cards.isEmpty }

    /// The photo, with the size to show it in. A photo of unknown size gets a common one, so that the list does not
    /// jump when it loads.
    var photoLayout: (url: URL, size: CGSize)? {
        guard let photo, let url = URL(string: photo.url) else { return nil }
        guard let width = photo.width, let height = photo.height, width > 0, height > 0 else {
            return (url, CGSize(width: 270, height: 202))
        }
        let scale = min(270 / Double(width), 340 / Double(height))
        // A very narrow or wide photo is cropped, or it would be a thin line.
        return (url, CGSize(width: max(Double(width) * scale, 160), height: max(Double(height) * scale, 100)))
    }
}
