import SwiftUI

extension LinkCard {
    @MainActor func musicActions(
        preferred: MusicService?, showTitle: Bool = false, openURL: OpenURLAction
    ) -> [MessageAction] {
        // In the order of the buttons on the card.
        let players = MusicService.allCases.flatMap { service in links.filter { $0.player == service } }
        return (players + links.filter { $0.player == nil }).compactMap { link in
            guard let url = URL(web: link.url), link.player == nil || link.player != preferred else { return nil }
            let label = showTitle ? "\(title) · \(link.name)" : "Open in \(link.name)"
            return MessageAction(title: label, symbol: "link", service: link.player) { openURL(url) }
        }
    }
}

struct MusicCard: View {
    private typealias Player = (service: MusicService, url: URL)

    @Environment(\.openURL) private var openURL
    @Environment(ChatSession.self) private var chats
    @State private var choice: Player?
    @State private var problem: ActionProblem?
    let card: LinkCard
    let width: CGFloat
    var isCompact = false

    private static let margin: CGFloat = 14

    var body: some View {
        let players = players
        let preferred = players.first { $0.service == chats.account.musicService }
        let showChoices = preferred == nil && !players.isEmpty
        VStack(spacing: 0) {
            Button {
                if let player = preferred ?? players.first(where: { $0.url.site == card.url?.site }) {
                    choose(player)
                } else if let url = card.url {
                    openURL(url)
                } else if let player = players.first {
                    choose(player)
                } else if let url = URL(web: card.links.first?.url) {
                    openURL(url)
                }
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    if isCompact {
                        HStack(spacing: 14) {
                            cover(side: 84)
                            credits
                        }
                    } else {
                        cover(side: width - 2 * Self.margin)
                        credits
                    }
                    if !card.note.isEmpty || card.durationSeconds?.length != nil { metadata }
                }
                .padding(Self.margin)
                .frame(width: width)
            }
            .buttonStyle(PressableButtonStyle())
            #if !os(Android)
            .accessibilityElement(children: .combine)
            #endif
            if showChoices {
                Color.white.opacity(0.12).frame(height: 1).padding(.horizontal, Self.margin)
                choices(players)
            }
        }
        .frame(width: width)
        .background {
            ZStack {
                Theme.coverColor(card.artwork, key: card.title)
                LinearGradient(
                    colors: [Theme.background.opacity(0.62), Theme.background.opacity(0.88)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipped()
        .alert("Use \(choice?.service.name ?? "") for music links?", isPresented: asksToSave, presenting: choice) { player in
            Button("Always") {
                $problem.attempt(orSay: "Could not save your music service") {
                    try await chats.setMusicService(player.service)
                }
                openURL(player.url)
            }
            Button("Just Once") { openURL(player.url) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You can change your preference in You → Music.")
        }
        .problemAlert($problem)
    }

    private var players: [Player] {
        MusicService.allCases.compactMap { service in
            card.links.first { $0.player == service }.flatMap { URL(web: $0.url) }.map { (service, $0) }
        }
    }

    private var asksToSave: Binding<Bool> {
        Binding(get: { choice != nil }, set: { if !$0 { choice = nil } })
    }

    private func choose(_ player: Player) {
        if chats.account.musicService == nil && chats.account.meta != nil && !chats.isSavingMusicService {
            choice = player
        } else {
            openURL(player.url)
        }
    }

    private func cover(side: CGFloat) -> some View {
        let radius: CGFloat = isCompact ? 9 : 11
        return SongCover(
            artwork: card.artwork, key: card.title, size: isCompact ? .card : .hero, side: side, radius: radius
        )
        .allowsHitTesting(false)
        // On a plain shape, because Android draws a view again as its shadow.
        .background {
            RoundedRectangle(cornerRadius: radius)
                .fill(Color.black)
                .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
        }
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(card.title)
                .font(.system(size: isCompact ? 17.5 : 22, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            if !card.detail.isEmpty {
                Text(card.detail)
                    .font(.system(size: isCompact ? 14.5 : 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.77))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var metadata: some View {
        HStack(spacing: 8) {
            Text(card.note)
                .foregroundStyle(.white.opacity(0.67))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let length = card.durationSeconds?.length {
                HStack(spacing: 5) {
                    Symbol("waveform", size: 12).accessibilityHidden(true)
                    Text(length)
                }
                .fixedSize()
                .foregroundStyle(.white.opacity(0.86))
            }
        }
        .font(.system(size: 13, weight: .medium))
        .lineLimit(1)
    }

    private func choices(_ players: [Player]) -> some View {
        let side = (width - 2 * Self.margin) / CGFloat(players.count)
        return HStack(spacing: 0) {
            ForEach(players, id: \.service) { player in
                Button {
                    choose(player)
                } label: {
                    player.service.logo(size: 23)
                        .foregroundStyle(.white.opacity(0.94))
                        .frame(width: side, height: 48)
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel(Text("Open in \(player.service.name)"))
            }
        }
    }
}

private extension URL {
    /// The last two parts of the host, such as `youtube.com` for `music.youtube.com`.
    var site: [Substring]? { host()?.split(separator: ".").suffix(2).map { $0 } }
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
