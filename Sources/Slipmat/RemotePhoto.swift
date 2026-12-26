#if !os(Android)
import ImageIO
import Photos
#endif
import SwiftUI

#if os(Android)
/// A photo from the web. It is empty until the photo loads.
struct RemotePhoto: View {
    let url: URL
    let maxPixels: Int
    var contentMode = ContentMode.fill
    var onFailure: () -> Void = {}

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: contentMode)
            case .failure:
                Color.clear.onAppear(perform: onFailure)
            default:
                Color.clear
            }
        }
    }

    static func save(_ url: URL) async throws {
        guard AndroidFiles.download(url.absoluteString, name: url.lastPathComponent, type: nil) else {
            throw Failure(errorDescription: "Could not start the download.")
        }
    }

    /// Whether the view shows the photo at once.
    static func isLoaded(_ url: URL, maxPixels: Int) -> Bool { PhotoCache.has(url.absoluteString) }

    /// Loads the photo before a view needs it.
    static func prefetch(_ url: URL, maxPixels: Int) async {
        await withCheckedContinuation { done in
            PhotoCache.load(url.absoluteString) { done.resume() }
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
    var onFailure: () -> Void = {}
    @State private var loaded: CGImage?
    private static let cache = {
        let cache = NSCache<NSString, CGImage>()
        // In bytes. The covers of a large collection would fill the memory.
        cache.totalCostLimit = 200_000_000
        return cache
    }()
    private static var prefetches: [NSString: Task<Void, Never>] = [:]
    /// The shared session has too little space on the disk for the covers of a large collection.
    nonisolated private static let session = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(
            memoryCapacity: 4_000_000, diskCapacity: 500_000_000, directory: .cachesDirectory.appending(path: "photos"))
        return URLSession(configuration: configuration)
    }()

    var body: some View {
        ZStack {
            if let image = loaded ?? Self.image(url, maxPixels: maxPixels) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            }
        }
        .task {
            guard !Self.isLoaded(url, maxPixels: maxPixels) else { return }
            await Self.prepare(url, maxPixels: maxPixels)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.15)) { loaded = Self.image(url, maxPixels: maxPixels) }
            if loaded == nil { onFailure() }
        }
    }

    /// Whether the view shows the photo at once.
    static func isLoaded(_ url: URL, maxPixels: Int) -> Bool { image(url, maxPixels: maxPixels) != nil }

    /// The photo, if it is in memory.
    static func image(_ url: URL, maxPixels: Int) -> CGImage? { cache.object(forKey: key(url, maxPixels)) }

    /// Loads the photo, so that the view shows it at once.
    static func prepare(_ url: URL, maxPixels: Int) async {
        if let prefetch = prefetches[key(url, maxPixels)] { return await prefetch.value }
        await download(url, maxPixels: maxPixels)
    }

    /// Loads the photo before a view needs it. A view that appears meanwhile does not load it again.
    static func prefetch(_ url: URL, maxPixels: Int) async {
        let key = key(url, maxPixels)
        let task = Task { await download(url, maxPixels: maxPixels) }
        prefetches[key] = task
        await task.value
        prefetches[key] = nil
    }

    private static func download(_ url: URL, maxPixels: Int) async {
        guard !isLoaded(url, maxPixels: maxPixels), let image = await load(url, maxPixels: maxPixels) else { return }
        cache.setObject(image, forKey: key(url, maxPixels), cost: image.bytesPerRow * image.height)
    }

    private static func key(_ url: URL, _ maxPixels: Int) -> NSString { "\(maxPixels) \(url)" as NSString }

    @concurrent static func save(_ url: URL) async throws {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            throw Failure(errorDescription: "Allow Slipmat to add photos in Settings.")
        }
        let (data, _) = try await session.data(from: url)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }

    @concurrent private static func load(_ url: URL, maxPixels: Int) async -> CGImage? {
        guard let (data, _) = try? await session.data(from: url),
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

#if SKIP
import coil3.SingletonImageLoader
import coil3.memory.MemoryCache
import coil3.request.ImageRequest

/// The memory of the image loader behind `AsyncImage`.
final class PhotoCache {
    private static var context: android.content.Context { ProcessInfo.processInfo.androidContext }

    /// The key that Skip gives a photo. With another one, `AsyncImage` would not find it.
    private static func key(_ url: String) -> String { return "\(url)#layout" }

    static func has(_ url: String) -> Bool {
        return SingletonImageLoader.get(context).memoryCache?.get(MemoryCache.Key(key(url))) != nil
    }

    /// Not `async`. For the reason, see "an `async` function crashes" in `learnings.md`.
    static func load(_ url: String, onEnd: @escaping () -> Void) {
        // In its full size, so that it is large enough for each view.
        let request = ImageRequest.Builder(context)
            .data(url)
            .size(coil3.size.Size.ORIGINAL)
            .memoryCacheKey(key(url))
            .diskCacheKey(key(url))
            .build()
        Task {
            SingletonImageLoader.get(context).execute(request)
            onEnd()
        }
    }
}
#endif
