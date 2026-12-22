import SwiftUI

/// A song, a release or an artist, with a button for each service that has it.
struct MusicCard: View {
    @Environment(\.openURL) private var openURL
    /// The service that the user chose last. The cover opens it, so that one tap is enough from then on.
    @AppStorage("musicService") private var favorite = ""
    let card: LinkCard
    let width: CGFloat
    /// A message with many songs shows small covers.
    let isCompact: Bool
    let stamp: Stamp?

    private static let margin: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: openMain) {
                if isCompact {
                    HStack(spacing: 12) {
                        cover(size: 76)
                        texts
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        cover(size: width - 2 * Self.margin)
                        texts
                    }
                }
            }
            .buttonStyle(PressableButtonStyle())
            #if !os(Android)
            .accessibilityElement(children: .combine)
            #endif
            if !players.isEmpty || !otherLinks.isEmpty { buttons }
        }
        .padding(Self.margin)
        .frame(width: width)
        .background { backdrop }
        .clipped()
    }

    // MARK: Links

    private var players: [(service: MusicService, url: URL)] {
        MusicService.allCases.compactMap { service in
            card.links.first { $0.player == service }.flatMap { URL(web: $0.url) }.map { (service, $0) }
        }
    }

    private var otherLinks: [ServiceLink] { card.links.filter { $0.player == nil && URL(web: $0.url) != nil } }

    /// The service that the cover opens: the favorite of the user, or else the one that the sender used.
    private var main: MusicService? {
        let sent = players.first { $0.url.site == card.url?.site }?.service
        return players.first { $0.service.rawValue == favorite }?.service ?? sent
            ?? (card.url == nil ? players.first?.service : nil)
    }

    private func openMain() {
        guard let url = players.first(where: { $0.service == main })?.url ?? card.url ?? URL(web: otherLinks.first?.url)
        else { return }
        openURL(url)
    }

    private func choose(_ player: (service: MusicService, url: URL)) {
        favorite = player.service.rawValue
        openURL(player.url)
    }

    /// The first services, and always the main one.
    private func shownPlayers(_ limit: Int) -> [(service: MusicService, url: URL)] {
        var shown = Array(players.prefix(limit))
        if let player = players.first(where: { $0.service == main }), !shown.contains(where: { $0.service == main }) {
            shown[shown.count - 1] = player
        }
        return shown
    }

    // MARK: Cover and texts

    private func cover(size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: isCompact ? 8 : 10)
        return ZStack {
            Theme.avatarColor(card.title)
            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
            Symbol("music.note", size: size * 0.32)
                .foregroundStyle(Color.white.opacity(0.9))
            if let image = card.image { RemotePhoto(url: image, maxPixels: isCompact ? 240 : 840) }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.stroke(Color.white.opacity(0.14), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.35), radius: isCompact ? 5 : 12, y: isCompact ? 2 : 6)
        .accessibilityHidden(true)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(card.title)
                .font(.system(size: isCompact ? 16 : 19, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
            if !card.detail.isEmpty {
                Text(card.detail)
                    .font(.system(size: isCompact ? 14 : 16, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .lineLimit(isCompact ? 1 : 2)
            }
            if !card.note.isEmpty || stamp != nil {
                CardFooter(text: card.note, color: .white.opacity(0.62), stamp: stamp)
                    .padding(.top, 1)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The cover, blurred until only its colors are left.
    ///
    /// It must be smaller than the cover before it is scaled. Android keeps only one size of a photo in memory, and a
    /// larger one makes the edges in the cover rough.
    private var backdrop: some View {
        let scale: CGFloat = 8
        // The card is higher than it is wide.
        let size = width * 1.6 / scale
        return ZStack {
            Theme.avatarColor(card.title)
            if let image = card.image {
                RemotePhoto(url: image, maxPixels: 64)
                    .frame(width: size, height: size)
                    .saturation(1.5)
                    .blur(radius: 36 / scale, opaque: true)
                    .scaleEffect(scale)
            }
            // Not black, because a card with a dark cover must stand out from the background of the chat.
            Theme.bubble.opacity(0.6)
        }
        // It is larger than the card, and `clipped` does not stop it from taking the touches of the views around it.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Buttons

    private var buttons: some View {
        let limit = otherLinks.isEmpty && players.count <= 4 ? 4 : 3
        let shown = shownPlayers(limit)
        let hidden = players.filter { player in !shown.contains { $0.service == player.service } }
        let hasMenu = !hidden.isEmpty || !otherLinks.isEmpty
        let count = CGFloat(shown.count + (hasMenu ? 1 : 0))
        let spacing: CGFloat = 6
        // With flexible widths, the first button sometimes takes the whole row on Android.
        let tileWidth = (width - 2 * Self.margin - spacing * (count - 1)) / count
        return HStack(spacing: spacing) {
            ForEach(shown, id: \.service) { player in
                Button {
                    choose(player)
                } label: {
                    tile(player.service, width: tileWidth) {
                        player.service.logo(size: 24)
                            .foregroundStyle(player.service == main ? player.service.color : .white)
                    }
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel(Text("Open in \(player.service.name)"))
            }
            if hasMenu {
                Menu {
                    ForEach(hidden, id: \.service) { player in
                        Button(player.service.name) { choose(player) }
                    }
                    ForEach(otherLinks, id: \.self) { link in
                        if let url = URL(web: link.url) { Button(link.name) { openURL(url) } }
                    }
                } label: {
                    tile(nil, width: tileWidth) {
                        Symbol("ellipsis", size: 20)
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// The button of a service, or of the menu with the other links.
    private func tile(_ service: MusicService?, width: CGFloat, @ViewBuilder logo: () -> some View) -> some View {
        let isMain = service != nil && service == main
        let isWide = service != nil && card.links.count == 1
        let menuName = players.isEmpty ? "Links" : "More"
        let text = Text(isWide ? "Listen on \(service?.name ?? "")" : service?.shortName ?? menuName)
            .font(.system(size: isWide ? 15 : 11, weight: .semibold))
            .foregroundStyle(isMain ? .black : .white)
            .lineLimit(1)
        return Group {
            if isWide {
                HStack(spacing: 8) {
                    logo()
                    text
                }
            } else {
                VStack(spacing: 5) {
                    logo()
                        .frame(height: 24)
                    text
                }
            }
        }
        .frame(width: width, height: isWide ? 48 : 58)
        .background(Color.white.opacity(isMain ? 1 : 0.16))
        .clipShape(RoundedRectangle(cornerRadius: 14))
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
