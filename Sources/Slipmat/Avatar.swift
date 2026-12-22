#if !os(Android)
import ImageIO
#endif
import SwiftUI

/// The photo of a person or a channel. Initials, or a wave for a channel, show until the photo loads.
struct Avatar: View {
    let photoURL: URL?
    /// `nil` for a channel.
    let initials: String?
    let colorKey: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Theme.avatarColor(colorKey)
            LinearGradient(
                colors: [.clear, Color(hex: 0x0D113C).opacity(0.52)], startPoint: .top, endPoint: .bottom)
            if let initials {
                Text(initials)
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            } else {
                Symbol("waveform", size: size * 0.44)
                    .foregroundStyle(.white)
            }
            if let photoURL {
                AvatarPhoto(url: photoURL)
                    .id(photoURL)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    static func initials(of name: String) -> String {
        let words = name.split(separator: " ")
        let letters = [words.first?.first, words.count > 1 ? words.last?.first : nil]
        return String(letters.compactMap { $0 }).uppercased()
    }
}

#if os(Android)
struct AvatarPhoto: View {
    let url: URL

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Color.clear
        }
    }
}
#else
/// `AsyncImage` loads the photo again each time its list row comes back on screen, and the photo flickers.
struct AvatarPhoto: View {
    let url: URL
    @State private var loaded: CGImage?
    private static let cache = NSCache<NSURL, CGImage>()

    var body: some View {
        ZStack {
            if let image = loaded ?? Self.cache.object(forKey: url as NSURL) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            }
        }
        .task {
            guard Self.cache.object(forKey: url as NSURL) == nil, let image = await Self.load(url) else { return }
            Self.cache.setObject(image, forKey: url as NSURL)
            withAnimation(.easeOut(duration: 0.15)) { loaded = image }
        }
    }

    @concurrent private static func load(_ url: URL) async -> CGImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        // Sharp at 64 points on a 3x screen.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 192,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
#endif
