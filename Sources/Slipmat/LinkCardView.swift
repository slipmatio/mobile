import SwiftUI

struct LinkCardView: View {
    @Environment(\.openURL) private var openURL
    let card: LinkCard
    let isOwn: Bool

    var body: some View {
        if !card.links.isEmpty {
            Menu {
                ForEach(card.links, id: \.self) { link in
                    if let url = URL(string: link.url) {
                        Button(link.name) { openURL(url) }
                    }
                }
            } label: {
                content
            }
            .buttonStyle(.plain)
        } else if let url = card.url {
            Button { openURL(url) } label: { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    private var content: some View {
        Group {
            switch card.style {
            case .music, .person: compact
            case .page, .video: page
            }
        }
        .multilineTextAlignment(.leading)
        .background(cardColor(isOwn: isOwn))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private var compact: some View {
        HStack(spacing: 10) {
            if let image = card.image {
                RemotePhoto(url: image, maxPixels: 150)
                    .frame(width: 50, height: 50)
                    .background(Theme.photoPlaceholder)
                    .clipShape(RoundedRectangle(cornerRadius: card.style == .person ? 25 : 7))
            }
            VStack(alignment: .leading, spacing: 2) {
                title
                detail
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !card.links.isEmpty {
                Symbol("chevron.down", size: 13)
                    .foregroundStyle(isOwn ? Theme.ownMuted : Theme.muted)
            }
        }
        .padding(9)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let image = card.image {
                RemotePhoto(url: image, maxPixels: 800)
                    .frame(width: 256, height: 144)
                    .background(Theme.photoPlaceholder)
                    .clipped()
                    .overlay {
                        if card.style == .video { playButton }
                    }
            }
            VStack(alignment: .leading, spacing: 2) {
                if let site = card.site {
                    Text(site)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isOwn ? Theme.ownMuted : Theme.link)
                        .lineLimit(1)
                }
                title
                detail
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var title: some View {
        Text(card.title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(2)
    }

    @ViewBuilder private var detail: some View {
        if !card.detail.isEmpty {
            Text(card.detail)
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: 0xD0DBEA))
                .lineLimit(2)
        }
    }

    private var playButton: some View {
        Symbol("play.fill", size: 19)
            .foregroundStyle(.white)
            .frame(width: 46, height: 46)
            .background(Color.black.opacity(0.5))
            .clipShape(Circle())
    }
}

/// The name and length of a longer text that a person shared.
struct PostCard: View {
    let post: MarkdownPost
    let isOwn: Bool

    var body: some View {
        HStack(spacing: 10) {
            Symbol(isSnippet ? "curlybraces" : "doc.text.fill", size: 18)
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(isOwn ? Color.white.opacity(0.2) : Theme.accent)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let lines = post.lines {
                    Text("\(lines) \(lines == 1 ? "line" : "lines")")
                        .font(.system(size: 13))
                        .foregroundStyle(isOwn ? Theme.ownMuted : Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(4)
    }

    private var isSnippet: Bool { post.kind == "snippet" }

    private var title: String {
        if isSnippet { return post.lang.map { "Code: \($0.capitalized)" } ?? "Code" }
        return post.title ?? "Document"
    }
}

private func cardColor(isOwn: Bool) -> Color {
    isOwn ? Color(hex: 0x001745).opacity(0.3) : .black.opacity(0.2)
}
