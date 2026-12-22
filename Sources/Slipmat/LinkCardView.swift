import SwiftUI

/// The last line of a card, with the time of the message at its end.
struct CardFooter: View {
    let text: String
    let color: Color
    let stamp: Stamp?

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(color)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            stamp
        }
    }
}

/// A web page, a video or a person. For music, see `MusicCard`.
struct LinkCardView: View {
    @Environment(\.openURL) private var openURL
    let card: LinkCard
    let isOwn: Bool
    let width: CGFloat
    let stamp: Stamp?
    let isBelowText: Bool
    /// Opens the person in the app, or returns `false` if the app does not know them.
    let openPerson: () -> Bool

    var body: some View {
        Button(action: open) {
            Group {
                switch card.style {
                case .person: person
                case .page, .video, .music:
                    if card.image == nil { plainPage } else { page }
                }
            }
            .multilineTextAlignment(.leading)
            .frame(width: width, alignment: .leading)
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(HighlightButtonStyle())
        #if !os(Android)
        .accessibilityElement(children: .combine)
        #endif
    }

    private func open() {
        if card.style == .person, openPerson() { return }
        if let url = card.url { openURL(url) }
    }

    private var faint: Color { isOwn ? Theme.ownMuted : Theme.muted }

    private var person: some View {
        HStack(spacing: 12) {
            Avatar(photoURL: card.image, initials: Avatar.initials(of: card.title), colorKey: card.title, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(card.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Symbol("chevron.right", size: 12)
                        .foregroundStyle(faint)
                }
                CardFooter(text: card.detail, color: faint, stamp: stamp)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .cardPadding(isBelowText: isBelowText)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let image = card.image {
                RemotePhoto(url: image, maxPixels: 900)
                    // The sizes that YouTube and most other sites make their pictures for.
                    .frame(width: width, height: width / (card.style == .video ? 16 / 9 : 1.91))
                    .background(Theme.photoPlaceholder)
                    .clipped()
                    .overlay {
                        if card.style == .video { playButton }
                    }
            }
            VStack(alignment: .leading, spacing: 3) {
                title
                if card.style == .page, !card.detail.isEmpty {
                    Text(card.detail)
                        .font(.system(size: 14))
                        .foregroundStyle(isOwn ? Color(hex: 0xDCEBFF) : Theme.preview)
                        .lineLimit(3)
                }
                footer
                    .padding(.top, 3)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 9)
        }
    }

    private var plainPage: some View {
        HStack(alignment: .top, spacing: 12) {
            Symbol(card.style == .video ? "play.fill" : "globe", size: 20)
                .cardIcon(isOwn: isOwn)
            VStack(alignment: .leading, spacing: 2) {
                title
                footer
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .cardPadding(isBelowText: isBelowText)
    }

    private var title: some View {
        Text(card.title)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(3)
    }

    private var footer: some View {
        HStack(spacing: 5) {
            if card.style == .video {
                MusicService.youtube.logo(size: 15)
                    .foregroundStyle(isOwn ? .white : Color(hex: 0xFF4E45))
            }
            CardFooter(
                text: card.style == .video && !card.detail.isEmpty ? card.detail : card.site ?? "",
                color: isOwn ? Theme.ownMuted : Theme.link, stamp: stamp)
        }
    }

    private var playButton: some View {
        Symbol("play.fill", size: 24)
            .foregroundStyle(.white)
            .padding(.leading, 3)
            .frame(width: 60, height: 60)
            .darkGlass()
    }
}

/// A longer text that a person shared.
struct DocumentCard: View {
    let post: MarkdownPost
    let isOwn: Bool
    let width: CGFloat
    let stamp: Stamp?
    let isBelowText: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Symbol("doc.text.fill", size: 22)
                    .cardIcon(isOwn: isOwn)
                VStack(alignment: .leading, spacing: 2) {
                    Text(post.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    CardFooter(
                        text: ["Document", post.length].compactMap { $0 }.joined(separator: " · "),
                        color: isOwn ? Theme.ownMuted : Theme.muted, stamp: stamp)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .cardPadding(isBelowText: isBelowText)
            .frame(width: width)
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(HighlightButtonStyle())
    }
}

/// A piece of code that a person shared. It shows the first lines.
struct SnippetCard: View {
    @Environment(ChatSession.self) private var chats
    let message: ChatMessage
    let post: MarkdownPost
    let isOwn: Bool
    let width: CGFloat
    let stamp: Stamp?
    let open: () -> Void
    @State private var hasFailed = false

    private static let maxLines = 10

    var body: some View {
        let count = post.lines ?? 1
        let content = chats.posts[message.id]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Symbol("curlybraces", size: 13)
                    .foregroundStyle(isOwn ? Theme.ownMuted : Theme.link)
                    .accessibilityHidden(true)
                Text(post.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let content { CopyButton(text: content.code, color: isOwn ? Theme.ownMuted : Theme.link) }
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(height: 38)
            Button(action: open) {
                VStack(spacing: 0) {
                    code(content, lines: min(count, Self.maxLines))
                    CardFooter(
                        text: count > Self.maxLines ? "Show all \(count) lines" : post.length ?? "",
                        color: isOwn ? Theme.ownMuted : count > Self.maxLines ? Theme.link : Theme.muted, stamp: stamp)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 9)
                }
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(HighlightButtonStyle())
            .accessibilityLabel("Show the code")
        }
        .frame(width: width)
        .task {
            guard content == nil else { return }
            do {
                _ = try await chats.post(of: message)
            } catch {
                hasFailed = true
            }
        }
    }

    /// The number of lines is known before the code loads, so the row never changes its height.
    private func code(_ content: Post?, lines: Int) -> some View {
        ZStack(alignment: .topLeading) {
            if let content {
                CodeLines(code: content.code, lang: content.lang, limit: Self.maxLines)
                    .padding(12)
            } else if hasFailed {
                Text("Tap to load the code")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
                    .padding(12)
            }
        }
        .frame(width: width, height: CodeLines.height(lines) + 24, alignment: .topLeading)
        .background(Theme.codeBackground)
        .clipped()
        .overlay(alignment: .trailing) {
            // Shows that long lines go on.
            LinearGradient(
                colors: [Theme.codeBackground.opacity(0), Theme.codeBackground], startPoint: .leading,
                endPoint: .trailing)
                .frame(width: 28)
        }
    }
}

struct CopyButton: View {
    let text: String
    let color: Color
    @State private var hasCopied = false

    var body: some View {
        Button {
            Clipboard.copy(text)
            hasCopied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                hasCopied = false
            }
        } label: {
            Symbol(hasCopied ? "checkmark" : "doc.on.doc", size: 14)
                .foregroundStyle(color)
                .frame(width: 38, height: 38)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: hasCopied) { !$0 && $1 }
        .accessibilityLabel(Text(hasCopied ? "Copied" : "Copy"))
    }
}

/// Lights up a card while the finger is on it.
struct HighlightButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.09 : 0))
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

private extension View {
    /// The place of a photo, for a card that has none.
    func cardIcon(isOwn: Bool) -> some View {
        foregroundStyle(isOwn ? .white : Theme.link)
            .frame(width: 48, height: 48)
            .background(isOwn ? Color.white.opacity(0.18) : Theme.accent.opacity(0.2))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// The text above has a margin of its own.
    func cardPadding(isBelowText: Bool) -> some View {
        padding(EdgeInsets(top: isBelowText ? 7 : 12, leading: 12, bottom: 12, trailing: 12))
    }

    @ViewBuilder func darkGlass() -> some View {
        #if os(Android)
        background(Color.black.opacity(0.55)).clipShape(Circle())
        #else
        background(.ultraThinMaterial, in: Circle())
            .environment(\.colorScheme, .dark)
        #endif
    }
}
