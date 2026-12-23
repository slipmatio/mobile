import SwiftUI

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

    var body: some View {
        let runs = runs
        VStack(alignment: row.isOwn ? .trailing : .leading, spacing: 4) {
            if let emoji = largeEmoji(runs) {
                largeEmojiBody(emoji)
            } else {
                let photo = message.photoLayout(width: mediaWidth)
                let isPhotoAlone = runs.isEmpty && !hasCards && !hasReactions
                VStack(alignment: .leading, spacing: 0) {
                    if hasName { name.padding(.horizontal, 12).padding(.top, 7) }
                    if let photo {
                        if showsImages {
                            photoBody(photo, isAlone: isPhotoAlone)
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
                        cards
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
            if case .failed(let reason) = message.delivery { failure(reason) }
        }
    }

    private var message: ChatMessage { row.message }

    private var runs: [TextRun] { message.visibleRuns(showsCards: showsLinkPreviews) }

    private var linkCards: [LinkCard] { showsLinkPreviews ? message.cards : [] }

    private var hasReactions: Bool { message.reactions?.isEmpty == false }

    private var hasCards: Bool { message.post != nil || !linkCards.isEmpty }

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

    /// The cards fill the bubble from edge to edge. The last one shows the time, unless the reactions do.
    @ViewBuilder private var cards: some View {
        let stamp = hasReactions ? nil : stamp
        let isBelowText = hasName || !runs.isEmpty
        if let post = message.post {
            if post.isSnippet {
                SnippetCard(
                    message: message, post: post, isOwn: row.isOwn, width: mediaWidth, stamp: stamp, open: openPost)
            } else {
                AttachmentCard(
                    symbol: "doc.text.fill", title: post.name,
                    detail: ["Document", post.length].compactMap { $0 }.joined(separator: " · "), isOwn: row.isOwn,
                    width: mediaWidth, stamp: stamp, isBelowText: isBelowText, open: openPost)
            }
        }
        let linkCards = linkCards
        ForEach(linkCards.indices, id: \.self) { index in
            let card = linkCards[index]
            let isLast = index == linkCards.count - 1
            if card.style == .music {
                MusicCard(
                    card: card, width: mediaWidth, isCompact: linkCards.count > 1,
                    stamp: isLast ? stamp?.colored(.white.opacity(0.62)) : nil)
            } else {
                LinkCardView(
                    card: card, isOwn: row.isOwn, width: mediaWidth, stamp: isLast ? stamp : nil,
                    isBelowText: index == 0 && isBelowText
                ) {
                    openPerson(card)
                }
            }
            if !isLast { Color.black.opacity(0.25).frame(height: 1) }
        }
    }

    /// The card of a person has no PID. The link can also lead to one of their photos, which only the website shows.
    private func openPerson(_ card: LinkCard) -> Bool {
        guard card.url?.pathComponents.count == 3,
              let person = chats.profiles.values.first(where: { $0.nick == card.title })
        else { return false }
        openProfile(person.pid)
        return true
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

    private var time: String { Stamp.time(of: message) }

    private var stamp: Stamp {
        Stamp(message: message, color: row.isOwn && !isLargeEmoji ? Theme.ownMuted : Theme.muted)
    }

    // MARK: Photo

    private func photoBody(_ photo: (url: URL, size: CGSize), isAlone: Bool) -> some View {
        Button {
            openPhoto(photo.url)
        } label: {
            ZStack {
                // The thumbnail is a small file, so it fills the place of the photo at once.
                if message.photo?.file == nil, let url = URL(web: message.photo?.thumbnailUrl) {
                    RemotePhoto(url: url, maxPixels: 300)
                }
                RemotePhoto(url: photo.url, maxPixels: 1000)
            }
            .frame(width: photo.size.width, height: photo.size.height)
            .background(Theme.photoPlaceholder)
            .clipped()
            #if !os(Android)
            // For the reason, see "a button does nothing" in `learnings.md`.
            .contentShape(Rectangle())
            #endif
            .overlay(alignment: .bottomTrailing) {
                if isAlone { stampPill.padding(7) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo")
        .overlay {
            ZStack {
                switch message.delivery {
                case .sending:
                    UploadRing(chat: chat, id: message.id) { chats.cancel(message, in: chat) }
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                case .failed:
                    PhotoButton(symbol: "arrow.clockwise", label: "Try again") { chats.deliver(message, in: chat) }
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                case nil:
                    EmptyView()
                }
            }
            .animation(.snappy(duration: 0.25), value: message.delivery)
        }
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
    private var isLargeEmoji: Bool { largeEmoji(runs) != nil }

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

    // MARK: Reactions and failure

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

    private func failure(_ reason: String) -> some View {
        Button {
            chats.deliver(message, in: chat)
        } label: {
            Text("Not sent. \(reason)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: 0xFF8392))
                .multilineTextAlignment(.trailing)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
    }
}

private extension ChatMessage {
    /// The photo, with the size to show it in. A photo of unknown size gets a common one, so that the list does not
    /// jump when it loads.
    func photoLayout(width maxWidth: CGFloat) -> (url: URL, size: CGSize)? {
        guard let photo, let url = photo.source else { return nil }
        guard let width = photo.width, let height = photo.height, width > 0, height > 0 else {
            return (url, CGSize(width: maxWidth, height: maxWidth * 0.75))
        }
        let scale = min(maxWidth / Double(width), 380 / Double(height))
        // A very narrow or wide photo is cropped, or it would be a thin line.
        return (url, CGSize(width: max(Double(width) * scale, 160), height: max(Double(height) * scale, 100)))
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

    func colored(_ color: Color) -> Stamp { Stamp(message: message, color: color) }

    static func time(of message: ChatMessage) -> String {
        message.createdAt.formatted(date: .omitted, time: .shortened)
    }
}
