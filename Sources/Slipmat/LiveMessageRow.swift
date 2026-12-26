import SwiftUI

/// A message in the live page. It has the look of the web chat: a line such as `<nick> text`, without a bubble.
struct LiveMessageRow: View {
    @Environment(ChatSession.self) private var chats
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.openURL) private var openURL
    @AppStorage("showImages") private var showsImages = true
    @AppStorage("showLinkPreviews") private var showsLinkPreviews = true
    let row: MessageRow.Item
    let chat: Chat
    let openPhoto: (URL) -> Void
    let openProfile: (_ pid: String) -> Void
    let openPost: () -> Void

    static let margin: CGFloat = 14
    private static let textSize: CGFloat = 16
    /// The nick is a link with this scheme, because a `Text` has no other buttons.
    private static let profileScheme = "slipmat-profile"

    private var message: ChatMessage { row.message }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if message.isSystem {
                LiveNotice(message: message)
            } else if message.details?.abuseNotice == true {
                AbuseNotice(nick: message.nick)
            } else {
                line
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var line: some View {
        let runs = message.visibleRuns(showsCards: showsLinkPreviews)
        let sources = message.details?.sources ?? []
        let look = look
        return VStack(alignment: .leading, spacing: 0) {
            if message.details?.pending == true {
                PendingAnswer(name: name(look), text: text(runs, look), createdAt: message.createdAt)
            } else {
                Text(name(look) + text(runs, look))
            }
            media(isBelowText: !runs.isEmpty)
            if !sources.isEmpty, message.details?.pending != true {
                AnswerSources(sources: sources)
                    .padding(.top, 4)
            }
            if case .failed(let reason) = message.delivery {
                SendFailure(reason: reason, message: message, chat: chat)
                    .padding(.top, 2)
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == Self.profileScheme else { return .systemAction }
            openProfile(message.pid)
            return .handled
        })
        .opacity(message.delivery == .sending ? 0.6 : 1)
        .padding(.horizontal, Self.margin)
        .padding(.vertical, look.edge == nil ? 3 : 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.background)
        .overlay(alignment: .leading) {
            if let edge = look.edge { edge.frame(width: 3) }
        }
        #if !os(Android)
        .contentShape(Rectangle())
        #endif
        .contextMenu {
            ForEach(chats.actions(for: message, in: chat, openURL: openURL)) { action in
                Button(role: action.isDestructive ? .destructive : nil, action: action.perform) {
                    SymbolLabel(action.title, symbol: action.symbol)
                }
            }
        }
    }

    // MARK: Text

    private struct Look {
        let nick: Color
        var edge: Color?
        var background = Color.clear
    }

    private var look: Look {
        if chat.isFromArtist(message) {
            return Look(nick: Color(hex: 0xC084FC), edge: Color(hex: 0xC084FC), background: Color(hex: 0x3B0764).opacity(0.5))
        }
        if row.isOwn { return Look(nick: Color(hex: 0x60A5FA)) }
        if message.mentions.contains(chats.account.pid) {
            return Look(nick: Color(hex: 0xFBBF24), edge: Color(hex: 0xF59E0B), background: Color(hex: 0x451A03).opacity(0.5))
        }
        return Look(nick: Color(hex: 0xA1A1AA))
    }

    private func name(_ look: Look) -> AttributedString {
        let font = Font.system(size: Self.textSize)
        func part(_ text: String) -> AttributedString {
            var part = AttributedString(text)
            part.font = message.isAction ? font.italic() : font
            part.foregroundColor = look.nick.opacity(0.7)
            return part
        }
        var nick = part(message.nick)
        nick.font = message.isAction ? font.weight(.semibold).italic() : font.weight(.semibold)
        nick.foregroundColor = look.nick
        if chat.leadsToProfile(message) { nick.link = URL(string: "\(Self.profileScheme):profile") }
        return message.isAction ? part("* ") + nick + part(" ") : part("<") + nick + part("> ")
    }

    private func text(_ runs: [TextRun], _ look: Look) -> AttributedString {
        if let emoji = message.largeEmoji(runs) {
            var large = AttributedString(emoji)
            large.font = .system(size: [40, 30, 25][emoji.count - 1])
            return large
        }
        let font = Font.system(size: Self.textSize)
        var result = AttributedString()
        for run in runs {
            var part = AttributedString(run.text)
            part.font = run.isMention ? font.weight(.semibold) : message.isAction ? font.italic() : font
            part.foregroundColor = message.isAction ? look.nick.opacity(0.85) : Color(hex: 0xE4E4E7)
            if let url = run.url {
                part.link = url
                part.foregroundColor = Color(hex: 0x60A5FA)
            } else if run.isMention {
                part.foregroundColor = .white
            }
            result += part
        }
        return result
    }

    // MARK: Photo and cards

    @ViewBuilder private func media(isBelowText: Bool) -> some View {
        let width = min(300, windowWidth - 2 * Self.margin)
        if let photo = message.photoLayout(width: width, maxHeight: 260) {
            VStack(spacing: 0) {
                if showsImages {
                    MessagePhoto(message: message, chat: chat, photo: photo, showsTime: false, open: openPhoto)
                } else {
                    AttachmentCard(
                        symbol: "photo.on.rectangle", title: "Photo", detail: "Tap to view", isOwn: false, width: width,
                        stamp: nil, isBelowText: false
                    ) {
                        openPhoto(photo.url)
                    }
                }
            }
            .liveCard()
        }
        let links = showsLinkPreviews ? message.cards : []
        if message.audio != nil || message.post != nil || !links.isEmpty {
            MessageCards(
                message: message, chat: chat, links: links, isOwn: false, width: width, stamp: nil, isBelowText: false,
                hasSmallCovers: true, openProfile: openProfile, openPost: openPost)
                .liveCard()
        }
    }
}

private extension View {
    func liveCard() -> some View {
        background(Theme.bubble)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.vertical, 5)
    }
}

/// ElvisBot writes an answer. His placeholder text shows only if the answer does not come.
struct PendingAnswer: View {
    let name: AttributedString
    let text: AttributedString
    let createdAt: Date
    @State private var isLate = false

    var body: some View {
        HStack(spacing: 0) {
            Text(isLate ? name + text : name)
            if !isLate { ThinkingDots() }
        }
        .task(id: createdAt) {
            try? await Task.sleep(for: .seconds(max(0, 120 + createdAt.timeIntervalSinceNow)))
            if !Task.isCancelled { isLate = true }
        }
    }
}

struct ThinkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUp = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Color(hex: 0xA1A1AA))
                    .frame(width: 6, height: 6)
                    .offset(y: isUp ? -3 : 3)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 0.45).repeatForever(autoreverses: true).delay(Double(index) * 0.15),
                        value: isUp)
            }
        }
        .frame(height: 14)
        #if !os(Android)
        .geometryGroup()
        #endif
        .onAppear { isUp = true }
        #if !os(Android)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Writes an answer")
        #endif
    }
}

/// What an answer of ElvisBot is based on.
struct AnswerSources: View {
    @Environment(\.openURL) private var openURL
    let sources: [ChatMessage.Details.Source]
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.25)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(sources.count == 1 ? "Source" : "Sources")
                        .font(.system(size: 13, weight: .medium))
                    HStack(spacing: -5) {
                        ForEach(sources.indices, id: \.self) { SourceIcon(source: sources[$0]) }
                    }
                    Symbol("chevron.down", size: 10)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .foregroundStyle(Color(hex: 0xA1A1AA))
                .padding(.leading, 11)
                .padding(.trailing, 9)
                .frame(height: 30)
                .background(Color.white.opacity(0.08))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(sources.indices, id: \.self) { index in
                        let source = sources[index]
                        if let url = URL(web: source.url) {
                            Button {
                                openURL(url)
                            } label: {
                                line(source, site: url.host()?.replacing(/^www\./, with: ""))
                            }
                            .buttonStyle(HighlightButtonStyle())
                        } else {
                            line(source, site: nil)
                        }
                    }
                }
                .background(Color.black.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func line(_ source: ChatMessage.Details.Source, site: String?) -> some View {
        HStack(spacing: 9) {
            SourceIcon(source: source)
            Text(source.title)
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let site {
                Text(site)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 42)
        #if !os(Android)
        .contentShape(Rectangle())
        #endif
    }
}

struct SourceIcon: View {
    let source: ChatMessage.Details.Source
    @State private var hasFailed = false

    var body: some View {
        ZStack {
            // Only a source from Slipmat has no link.
            if source.url == nil {
                Image("SlipmatLogo", bundle: .module)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 13, height: 13)
            } else if let url = URL(web: source.iconUrl), !hasFailed {
                RemotePhoto(url: url, maxPixels: 64) { hasFailed = true }
                    .frame(width: 13, height: 13)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            } else {
                Symbol("globe", size: 12)
                    .foregroundStyle(Color(hex: 0xA1A1AA))
            }
        }
        .frame(width: 21, height: 21)
        .background(Color(hex: 0x27272A))
        .clipShape(Circle())
        .overlay { Circle().stroke(Color(hex: 0x09090B), lineWidth: 1.5) }
        .accessibilityHidden(true)
    }
}
