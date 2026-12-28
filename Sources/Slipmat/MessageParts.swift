import SwiftUI

/// The photo of a message, which shows how far it is sent.
struct MessagePhoto: View {
    @Environment(ChatSession.self) private var chats
    let message: ChatMessage
    let chat: Chat
    /// See `ChatMessage.photoLayout`.
    let photo: (url: URL, size: CGSize)
    let showsTime: Bool
    let open: (URL) -> Void

    var body: some View {
        Button {
            open(photo.url)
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
                if showsTime { time.padding(7) }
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
    }

    private var time: some View {
        Text(Stamp.time(of: message))
            .font(.system(size: 12))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.black.opacity(0.45))
            .clipShape(Capsule())
    }
}

/// The audio file, the post and the links of a message, from edge to edge.
struct MessageCards: View {
    @Environment(ChatSession.self) private var chats
    let message: ChatMessage
    let chat: Chat
    let links: [LinkCard]
    let isOwn: Bool
    let width: CGFloat
    /// The time, for the end of the last card.
    let stamp: Stamp?
    let isBelowText: Bool
    var hasSmallCovers = false
    /// See `AudioCard`.
    var showsPlayer = false
    let openProfile: (_ pid: String) -> Void
    let openPost: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let audio = message.audio {
                AudioCard(
                    message: message, audio: audio, chat: chat, isOwn: isOwn, width: width, stamp: stamp,
                    isBelowText: isBelowText, showsPlayer: showsPlayer)
            }
            if let post = message.post {
                if post.isSnippet {
                    SnippetCard(message: message, post: post, isOwn: isOwn, width: width, stamp: stamp, open: openPost)
                } else {
                    AttachmentCard(
                        symbol: "doc.text.fill", title: post.name,
                        detail: ["Document", post.length].compactMap { $0 }.joined(separator: " · "), isOwn: isOwn,
                        width: width, stamp: stamp, isBelowText: isBelowText, open: openPost)
                }
            }
            ForEach(links.indices, id: \.self) { index in
                let card = links[index]
                let isLast = index == links.count - 1
                if card.style == .music {
                    MusicCard(card: card, width: width, isCompact: hasSmallCovers)
                } else {
                    LinkCardView(
                        card: card, isOwn: isOwn, width: width, stamp: isLast ? stamp : nil,
                        isBelowText: index == 0 && isBelowText
                    ) {
                        openPerson(card)
                    }
                }
                if !isLast { Color.black.opacity(0.25).frame(height: 1) }
            }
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
}

/// Why a message is not sent. A tap tries it again.
struct SendFailure: View {
    @Environment(ChatSession.self) private var chats
    let reason: String
    let message: ChatMessage
    let chat: Chat

    var body: some View {
        Button {
            chats.deliver(message, in: chat)
        } label: {
            Text("Not sent. \(reason)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: 0xFF8392))
        }
        .buttonStyle(.plain)
    }
}

extension ChatMessage {
    /// The photo, with the size to show it in. A photo of unknown size gets a common one, so that the list does not
    /// jump when it loads.
    func photoLayout(width maxWidth: CGFloat, maxHeight: CGFloat = 380) -> (url: URL, size: CGSize)? {
        guard let photo, let url = photo.source else { return nil }
        guard let width = photo.width, let height = photo.height, width > 0, height > 0 else {
            return (url, CGSize(width: maxWidth, height: min(maxWidth * 0.75, maxHeight)))
        }
        let scale = min(maxWidth / Double(width), maxHeight / Double(height))
        // A very narrow or wide photo is cropped, or it would be a thin line.
        return (url, CGSize(width: max(Double(width) * scale, 160), height: max(Double(height) * scale, 100)))
    }

    /// The text of a message of one to three emoji, which shows them large.
    func largeEmoji(_ runs: [TextRun]) -> String? {
        guard photo == nil, audio == nil, replyTo == nil, !isAction, runs.count == 1 else { return nil }
        let text = runs[0].text.filter { !$0.isWhitespace }
        let isEmoji = text.allSatisfy { character in
            let scalars = character.unicodeScalars
            return scalars.first?.properties.isEmojiPresentation == true || scalars.contains { $0.value == 0xFE0F }
        }
        return 1...3 ~= text.count && isEmoji ? text : nil
    }
}

extension ChatSession {
    /// What the user can do with a message, besides reactions.
    func actions(for message: ChatMessage, in chat: Chat, openURL: OpenURLAction) -> [MessageAction] {
        let music = message.cards.filter { $0.style == .music }
        var actions = music.flatMap {
            $0.musicActions(preferred: account.musicService, showTitle: music.count > 1, openURL: openURL)
        }
        // A post has its own copy button, because its text is only a summary.
        if message.post == nil, !message.text.isEmpty {
            actions.append(MessageAction(title: "Copy", symbol: "doc.on.doc") { Clipboard.copy(message.text) })
        }
        if let url = message.cards.first?.url, message.text != url.absoluteString {
            actions.append(MessageAction(title: "Copy link", symbol: "link") { Clipboard.copy(url.absoluteString) })
        }
        if let audio = message.audio, message.delivery == nil {
            actions.append(MessageAction(title: "Download", symbol: "arrow.down.to.line") {
                AudioDownload.shared.start(audio)
            })
        }
        let isUploading = message.audio != nil && chat.uploadProgress[message.id] ?? 0 < 1
        if message.delivery == .sending, message.photo != nil || isUploading {
            actions.append(MessageAction(title: "Cancel sending", symbol: "xmark", isDestructive: true) {
                self.cancel(message, in: chat)
            })
        }
        if case .failed = message.delivery {
            actions.append(MessageAction(title: "Try again", symbol: "arrow.clockwise") {
                self.deliver(message, in: chat)
            })
            actions.append(MessageAction(title: "Delete", symbol: "trash", isDestructive: true) { chat.remove(message) })
        }
        return actions
    }
}
