#if !os(Android)
import ImageIO
#endif
import SwiftUI

#if os(Android)
/// A photo from the web. It is empty until the photo loads.
struct RemotePhoto: View {
    let url: URL
    let maxPixels: Int
    var contentMode = ContentMode.fill

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: contentMode)
        } placeholder: {
            Color.clear
        }
    }
}
#else
/// A photo from the web. It is empty until the photo loads.
///
/// `AsyncImage` loads the photo again each time its list row comes back on screen, and the photo flickers.
struct RemotePhoto: View {
    let url: URL
    let maxPixels: Int
    var contentMode = ContentMode.fill
    @State private var loaded: CGImage?
    private static let cache = NSCache<NSString, CGImage>()

    var body: some View {
        ZStack {
            if let image = loaded ?? Self.cache.object(forKey: Self.key(url, maxPixels)) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            }
        }
        .task {
            guard Self.cache.object(forKey: Self.key(url, maxPixels)) == nil else { return }
            await Self.prepare(url, maxPixels: maxPixels)
            withAnimation(.easeOut(duration: 0.15)) { loaded = Self.cache.object(forKey: Self.key(url, maxPixels)) }
        }
    }

    /// Loads the photo, so that the view shows it at once.
    static func prepare(_ url: URL, maxPixels: Int) async {
        guard cache.object(forKey: key(url, maxPixels)) == nil, let image = await load(url, maxPixels: maxPixels)
        else { return }
        cache.setObject(image, forKey: key(url, maxPixels))
    }

    private static func key(_ url: URL, _ maxPixels: Int) -> NSString { "\(maxPixels) \(url)" as NSString }

    @concurrent private static func load(_ url: URL, maxPixels: Int) async -> CGImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
#endif
