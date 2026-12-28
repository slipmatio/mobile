import SwiftUI

struct DraftPreview: Decodable {
    let title: String?
    let description: String?
    let thumbnailUrl: String?
    let services: [String]?

    var players: [MusicService] {
        let matches = services?.compactMap(MusicService.init(service:)) ?? []
        return MusicService.allCases.filter(matches.contains)
    }
}

struct DraftLink: View {
    @Environment(ChatSession.self) private var chats
    let url: URL
    @State private var preview: DraftPreview?

    var body: some View {
        VStack(spacing: 0) {
            if let preview { card(preview) }
        }
        .task(id: url) {
            preview = nil
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            try? await chats.api.preview(url) { card in
                withAnimation(.snappy(duration: 0.2)) { preview = card }
            }
        }
    }

    private func card(_ preview: DraftPreview) -> some View {
        let players = preview.players
        let site = url.host() ?? url.absoluteString
        return HStack(spacing: 10) {
            ZStack {
                Theme.accent.opacity(0.18)
                Symbol(players.isEmpty ? "link" : "music.note", size: 19).foregroundStyle(Theme.link)
                if let image = URL(web: preview.thumbnailUrl) {
                    RemotePhoto(url: image, maxPixels: 180).id(image)
                }
            }
            .frame(width: 54, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 3) {
                Text(preview.title ?? site)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                if let detail = preview.description {
                    Text(detail).font(.system(size: 13)).foregroundStyle(Theme.preview)
                }
                if !players.isEmpty {
                    HStack(spacing: 7) {
                        ForEach(players, id: \.self) { player in
                            player.logo(size: 15).transition(.scale.combined(with: .opacity))
                        }
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    #if !os(Android)
                    .accessibilityElement(children: .ignore)
                    #endif
                    .accessibilityLabel(Text(players.map(\.name).joined(separator: ", ")))
                } else if preview.title != nil {
                    Text(site).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.link)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(6)
        .background(Color.black.opacity(0.18))
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .padding(.horizontal, 6)
        .padding(.top, 6)
    }
}
