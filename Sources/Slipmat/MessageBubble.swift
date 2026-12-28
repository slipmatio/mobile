import SwiftUI

struct ReplyPreview: View {
    let quote: ChatMessage.Quote

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let nick = quote.nick {
                Text(nick).font(.system(size: 13, weight: .semibold))
            }
            Text(quote.summary ?? "Message deleted")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.8))
        }
        .lineLimit(1)
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(Color.black.opacity(0.18))
        .overlay(alignment: .leading) { Color.white.opacity(0.65).frame(width: 3) }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct MessageBubble: View {
    @Environment(ChatSession.self) private var chats
    @AppStorage("showImages") private var showsImages = true
    @AppStorage("showLinkPreviews") private var showsLinkPreviews = true
    var row: MessageRow.Item
    let chat: Chat
    let showsName: Bool
    /// The width of the cards and of a wide photo.
    let mediaWidth: CGFloat
    let openPhoto: (URL) -> Void
    let openProfile: (_ pid: String) -> Void
    let openPost: () -> Void
    let react: (Reaction) -> Void
    let jump: (String) -> Void

    var body: some View {
        let runs = runs
        VStack(alignment: row.isOwn ? .trailing : .leading, spacing: 4) {
            if let emoji = message.largeEmoji(runs) {
                largeEmojiBody(emoji)
            } else {
                let photo = message.photoLayout(width: mediaWidth)
                let isPhotoAlone = runs.isEmpty && !hasCards && !hasReactions
                VStack(alignment: .leading, spacing: 0) {
                    if hasName { name.padding(.horizontal, 12).padding(.top, 7) }
                    if let quote = message.replyTo {
                        let ignored = quote.pid.map { chats.ignoredPIDs.contains($0) } ?? false
                        Button { jump(quote.id) } label: {
                            ReplyPreview(quote: ignored ? .init(id: quote.id, summary: "Message hidden") : quote)
                        }
                        .buttonStyle(.plain)
                        .disabled(ignored || quote.nick == nil)
                        .padding(.horizontal, 8)
                        .padding(.top, 7)
                        .padding(.bottom, hasName || photo != nil || hasCards ? 5 : 0)
                    }
                    if let photo {
                        if showsImages {
                            MessagePhoto(
                                message: message, chat: chat, photo: photo, showsTime: isPhotoAlone, open: openPhoto)
                                .padding(.top, hasName ? 6 : 0)
                        } else {
                            AttachmentCard(
                                symbol: "photo.on.rectangle", title: "Photo", detail: "Tap to view", isOwn: row.isOwn,
                                width: mediaWidth, stamp: isPhotoAlone ? stamp : nil, isBelowText: hasName
                            ) {
                                openPhoto(photo.url)
                            }
                        }
                    }
                    if !runs.isEmpty || message.isAction { textBody(runs) }
                    if hasCards {
                        MessageCards(
                            message: message, chat: chat, links: linkCards, isOwn: row.isOwn, width: mediaWidth,
                            stamp: hasReactions ? nil : stamp, isBelowText: hasName || !runs.isEmpty,
                            showsPlayer: true, openProfile: openProfile,
                            openPost: openPost)
                            .padding(.top, hasName && photo == nil && runs.isEmpty && startsWithPicture ? 7 : 0)
                    }
                    if hasReactions {
                        reactions(width: photo?.size.width ?? mediaWidth)
                            .padding(.horizontal, isTextOnly ? 12 : 10)
                            .padding(.top, isTextOnly ? 0 : 9)
                            .padding(.bottom, 8)
                    }
                }
                .frame(
                    width: hasCards || photo != nil && !showsImages ? mediaWidth : photo?.size.width,
                    alignment: .leading)
                .background(row.isOwn ? Theme.ownBubble : Theme.bubble)
                .clipShape(shape)
                .overlay {
                    // The colors of a cover can be close to those of the background.
                    if linkCards.contains(where: { $0.style == .music }) {
                        shape.stroke(Color.white.opacity(0.1), lineWidth: 1)
                    }
                }
            }
            if case .failed(let reason) = message.delivery {
                SendFailure(reason: reason, message: message, chat: chat)
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var message: ChatMessage { row.message }

    private var runs: [TextRun] { message.visibleRuns(showsCards: showsLinkPreviews) }

    private var linkCards: [LinkCard] { showsLinkPreviews ? message.cards : [] }

    private var hasReactions: Bool { message.reactions?.isEmpty == false }

    private var hasCards: Bool { message.audio != nil || message.post != nil || !linkCards.isEmpty }

    /// Whether the first card fills its whole width, and does not only have an icon.
    private var startsWithPicture: Bool {
        if let post = message.post { return post.isSnippet }
        guard let card = linkCards.first else { return false }
        return card.style == .music || card.style != .person && card.image != nil
    }

    private var isTextOnly: Bool { message.photo == nil && !hasCards }

    /// An action starts with the name of its actor, so it needs no name above it.
    private var hasName: Bool { showsName && !message.isAction && (!row.isOwn || chat.isFromArtist(message)) }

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
        .allowsHitTesting(chat.leadsToProfile(message))
    }

    private var nameColor: Color {
        if row.isOwn { return .white }
        return chat.isFromArtist(message) ? Theme.link : Theme.nameColor(message.pid)
    }

    private var shape: UnevenRoundedRectangle {
        let tail: CGFloat = row.endsGroup ? 5 : 18
        return UnevenRoundedRectangle(
            topLeadingRadius: 18, bottomLeadingRadius: row.isOwn ? 18 : tail,
            bottomTrailingRadius: row.isOwn ? tail : 18, topTrailingRadius: 18)
    }

    // MARK: Content

    private func textBody(_ runs: [TextRun]) -> some View {
        let showsStamp = !hasCards && !hasReactions
        return Text(attributed(runs, reservesStamp: showsStamp))
            .frame(maxWidth: isTextOnly ? nil : .infinity, alignment: .leading)
            .overlay(alignment: .bottomTrailing) {
                if showsStamp { stamp }
            }
            .padding(.horizontal, 12)
            .padding(.top, message.photo == nil ? hasName ? 1 : 7 : showsImages ? 7 : 0)
            .padding(.bottom, hasCards ? startsWithPicture ? 9 : 1 : hasReactions ? 5 : 7)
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
            let time = Stamp.time(of: message)
            var space = AttributedString(" \u{00A0}\u{00A0}\(time)\(icon)".replacing(" ", with: "\u{00A0}"))
            space.font = .system(size: 12)
            space.foregroundColor = .clear
            result += AttributedString(" ") + space
        }
        return result
    }

    private var stamp: Stamp {
        Stamp(message: message, color: row.isOwn && !isLargeEmoji ? Theme.ownMuted : Theme.muted)
    }

    // MARK: Emoji

    /// The time of a large emoji is on the background of the screen, not on a bubble.
    private var isLargeEmoji: Bool { message.largeEmoji(runs) != nil }

    private func largeEmojiBody(_ emoji: String) -> some View {
        VStack(alignment: row.isOwn ? .trailing : .leading, spacing: 2) {
            if hasName { name.padding(.leading, 4) }
            Text(emoji)
                .font(.system(size: 50))
            HStack(spacing: 6) {
                if hasReactions { reactions(width: mediaWidth) } else { stamp.padding(.horizontal, 4) }
            }
        }
    }

    // MARK: Reactions

    /// Reactions take the line of the time, so they show it too.
    /// - Parameter width: The largest width of the bubble.
    private func reactions(width: CGFloat) -> some View {
        let mine = message.reactions?[chats.account.pid]
        let counts = Dictionary(grouping: (message.reactions ?? [:]).values, by: { $0 }).mapValues(\.count)
        let kinds = Reaction.allCases.filter { counts[$0.rawValue] != nil }
        // The padding and the time need about 60 points, and each reaction 52.
        let perLine = max(1, Int((width - 60) / 52))
        let lines = stride(from: 0, to: kinds.count, by: perLine).map { Array(kinds[$0..<min($0 + perLine, kinds.count)]) }
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(line, id: \.self) { kind in
                        reactionButton(kind, count: counts[kind.rawValue] ?? 0, isMine: mine == kind.rawValue)
                    }
                    if line == lines.last {
                        if !isTextOnly { Spacer(minLength: 0) }
                        stamp
                            .padding(.leading, 5)
                    }
                }
            }
        }
    }

    private func reactionButton(_ kind: Reaction, count: Int, isMine: Bool) -> some View {
        Button {
            react(kind)
        } label: {
            HStack(spacing: 4) {
                Text(kind.emoji)
                    .font(.system(size: 15))
                Text("\(count)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isMine && row.isOwn ? Theme.ownBubble : .white)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(reactionColor(isMine: isMine))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isMine)
        .accessibilityLabel(Text("\(isMine ? "Remove reaction" : "React") \(kind.emoji), \(count)"))
    }

    private func reactionColor(isMine: Bool) -> Color {
        if row.isOwn { return .white.opacity(isMine ? 1 : 0.2) }
        return isMine ? Theme.accent : .white.opacity(0.1)
    }
}

/// A round button in the middle of a photo.
struct PhotoButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Symbol(symbol, size: symbol == "xmark" ? 14 : 18)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Color.black.opacity(0.55))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

/// Shows how much of a photo is sent. A tap cancels it.
struct UploadRing: View {
    let chat: Chat
    let id: String
    let cancel: () -> Void
    @State private var isTurning = false

    var body: some View {
        let progress = chat.uploadProgress[id] ?? 0
        PhotoButton(symbol: "xmark", label: "Cancel sending", action: cancel)
            .overlay {
                // The ring is never full, because Slipmat still has to store the photo after its last byte. The turning
                // gap shows that.
                Circle()
                    .trim(from: 0, to: 0.06 + 0.84 * progress)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .animation(.linear(duration: 0.2), value: progress)
                    .frame(width: 40, height: 40)
                    .rotationEffect(.degrees(isTurning ? 360 : 0))
                    .animation(.linear(duration: 1.4).repeatForever(autoreverses: false), value: isTurning)
                    .allowsHitTesting(false)
            }
            .onAppear { isTurning = true }
    }
}

/// The time of a message, and whether it is on its way.
struct Stamp: View {
    let message: ChatMessage
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            Text(Self.time(of: message))
                .font(.system(size: 12))
            switch message.delivery {
            case .sending: Symbol("clock", size: 11)
            case .failed: Symbol("exclamationmark.circle.fill", size: 12)
            case nil: EmptyView()
            }
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .fixedSize()
    }

    static func time(of message: ChatMessage) -> String {
        message.createdAt.formatted(date: .omitted, time: .shortened)
    }
}
