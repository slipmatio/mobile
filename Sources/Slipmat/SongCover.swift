import SwiftUI

/// The cover of a song or the photo of an artist, or a placeholder if there is none.
struct SongCover: View {
    enum Size {
        case row, card, hero
    }

    let artwork: Artwork?
    let key: String
    let size: Size
    let side: CGFloat
    var isRound = false
    @State private var hasFailed = false

    init(_ song: Song, size: Size, side: CGFloat) {
        artwork = song.artwork
        key = song.colorKey
        self.size = size
        self.side = side
        isRound = song.target.isArtist
    }

    init(_ artist: SongArtist, size: Size, side: CGFloat) {
        artwork = artist.artwork
        key = artist.name
        self.size = size
        self.side = side
        isRound = true
    }

    var body: some View {
        ZStack {
            if let url, !hasFailed {
                Theme.photoPlaceholder
                RemotePhoto(url: url, maxPixels: maxPixels) { hasFailed = true }
                    .id(url)
            } else {
                CoverPlaceholder(key: key, side: side)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay { RoundedRectangle(cornerRadius: radius).stroke(Color.white.opacity(0.1), lineWidth: 1) }
        .accessibilityHidden(true)
    }

    private var radius: CGFloat {
        if isRound { return side / 2 }
        return switch size {
        case .row: 6
        case .card: 10
        case .hero: 16
        }
    }

    private var maxPixels: Int {
        switch size {
        case .row: 180
        case .card: 480
        case .hero: 900
        }
    }

    private var url: URL? { artwork?.url(size) }
}

extension Artwork {
    /// Each size has a URL of its own. For the reason, see "a small photo has rough edges" in `learnings.md`.
    func url(_ size: SongCover.Size) -> URL? {
        switch size {
        case .row: URL(string: thumbnail.isEmpty ? full : thumbnail)
        case .card: URL(string: "\(full)#card")
        case .hero: URL(string: "\(full)#hero")
        }
    }
}

extension Song {
    /// The same key has the same color.
    var colorKey: String { target.isArtist ? title : target.credit + title }
}

/// A record in the color of the song or the artist.
struct CoverPlaceholder: View {
    let key: String
    let side: CGFloat

    var body: some View {
        ZStack {
            Theme.avatarColor(key)
            LinearGradient(
                colors: [.clear, Color(hex: 0x0D113C).opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
            // Partly outside the cover, like a record that slides out of its sleeve.
            ZStack {
                ForEach([1.0, 0.8, 0.6], id: \.self) { ring in
                    Circle()
                        .stroke(Color.white.opacity(0.14), lineWidth: max(1, side / 110))
                        .frame(width: side * 1.1 * ring, height: side * 1.1 * ring)
                }
                Circle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: side * 0.4, height: side * 0.4)
            }
            .offset(x: side * 0.24, y: side * 0.24)
            Symbol("music.note", size: side * 0.34)
                .foregroundStyle(.white.opacity(0.92))
        }
        .frame(width: side, height: side)
        .clipped()
    }
}
