import SwiftUI

/// The cover of a song or a release, or the photo of an artist. Without a picture, it is a record in the same color.
struct SongCover: View {
    let artwork: Artwork?
    /// The same key has the same color, if the picture has none.
    let key: String
    let size: Artwork.Size
    let side: CGFloat
    var radius: CGFloat?
    /// A URL and not a flag, because the row can show another song later.
    @State private var failed: URL?

    var body: some View {
        let url = artwork?.url(size)
        let color = Theme.coverColor(artwork, key: key)
        let shape = RoundedRectangle(cornerRadius: radius ?? defaultRadius)
        ZStack {
            if url == nil || url == failed {
                CoverPlaceholder(color: color, side: side)
            } else {
                color
            }
            if let artwork {
                ArtworkPhoto(artwork: artwork, size: size) { failed = url }
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay { shape.stroke(Color.white.opacity(0.1), lineWidth: 1) }
        .accessibilityHidden(true)
    }

    private var defaultRadius: CGFloat {
        switch size {
        case .row: 6
        case .card: 10
        case .hero: 16
        }
    }
}

extension SongCover {
    init(_ song: Song, size: Artwork.Size, side: CGFloat) {
        self.init(
            artwork: song.artwork, key: song.colorKey, size: size, side: side,
            radius: song.target.isArtist ? side / 2 : nil)
    }

    init(_ artist: SongArtist, size: Artwork.Size, side: CGFloat) {
        self.init(artwork: artist.artwork, key: artist.name, size: size, side: side, radius: side / 2)
    }

    init(_ track: NowPlaying.Track, side: CGFloat) {
        self.init(artwork: track.artwork, key: track.title, size: .row, side: side)
    }
}

/// Only the picture. While a large one loads, a smaller one shows if the app has it already.
struct ArtworkPhoto: View {
    let artwork: Artwork
    let size: Artwork.Size
    var onFailure: () -> Void = {}

    var body: some View {
        ZStack {
            if let smaller {
                RemotePhoto(url: smaller.url, maxPixels: smaller.pixels)
                    .id(smaller.url)
            }
            if let url = artwork.url(size) {
                RemotePhoto(url: url, maxPixels: size.pixels, onFailure: onFailure)
                    .id(url)
            }
        }
    }

    private var smaller: (url: URL, pixels: Int)? {
        for smaller in Artwork.Size.allCases.reversed() where smaller.pixels < size.pixels {
            if let url = artwork.url(smaller), RemotePhoto.isLoaded(url, maxPixels: smaller.pixels) {
                return (url, smaller.pixels)
            }
        }
        return nil
    }
}

extension Song {
    /// The same key has the same color.
    var colorKey: String { target.isArtist ? title : target.credit + title }
}

struct CoverPlaceholder: View {
    let color: Color
    let side: CGFloat

    var body: some View {
        ZStack {
            color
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
