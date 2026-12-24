import Foundation
#if !os(Android)
import ImageIO
import UniformTypeIdentifiers
#endif

/// The photos, MP3 files and recordings that this device sends. A message shows the file of its photo, so that the app
/// does not load its own photos. The store deletes the files that no message or draft needs.
enum UploadFiles {
    static let folder = URL.applicationSupportDirectory.appending(path: "photos")

    static func url(_ name: String) -> URL { folder.appending(path: name) }

    static func new(_ type: String) throws -> (name: String, url: URL) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString).\(type)"
        return (name, url(name))
    }

    /// In bytes, or 0 if there is no such file.
    static func size(of file: URL) -> Int {
        // The attributes of a file have another type of number on Android, and a `URL` keeps an old size.
        Int((try? FileHandle(forReadingFrom: file).seekToEnd()) ?? 0)
    }
}

/// Makes the files to send: JPEG, because not every browser shows HEIC, and without metadata, because it can tell where
/// the user lives. A GIF stays as it is, because it can move.
///
/// An actor makes one photo at a time. The pixels of a large photo need a lot of memory.
actor PhotoMaker {
    static let shared = PhotoMaker()
    private static let maxPixels = 2560
    private static let maxBytes = 50 * 1024 * 1024
    private static let unreadable = Failure(errorDescription: "Could not open the photo.")
    private static let tooLarge = Failure(errorDescription: "A photo can be up to 50 MB.")

    #if os(Android)
    /// Takes the content URI of a photo.
    func photo(from uri: String) throws -> ChatMessage.Photo {
        let isGIF = AndroidPhotos.isGIF(uri)
        let file = try UploadFiles.new(isGIF ? "gif" : "jpg")
        let size = isGIF
            ? AndroidPhotos.copy(uri, to: file.url.path, maxBytes: Self.maxBytes)
            : AndroidPhotos.writeJPEG(uri, to: file.url.path, maxPixels: Self.maxPixels)
        guard size.count == 2 else { throw isGIF ? Self.tooLarge : Self.unreadable }
        return ChatMessage.Photo(width: size[0], height: size[1], file: file.name)
    }
    #else
    func photo(from data: Data) throws -> ChatMessage.Photo {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw Self.unreadable }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: Self.maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Self.unreadable
        }
        if CGImageSourceGetType(source) as String? == UTType.gif.identifier {
            guard data.count <= Self.maxBytes else { throw Self.tooLarge }
            let file = try UploadFiles.new("gif")
            try data.write(to: file.url)
            return ChatMessage.Photo(width: image.width, height: image.height, file: file.name)
        }
        let file = try UploadFiles.new("jpg")
        guard let target = CGImageDestinationCreateWithURL(file.url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Self.unreadable }
        CGImageDestinationAddImage(
            target, Self.onWhite(image), [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Self.unreadable }
        return ChatMessage.Photo(width: image.width, height: image.height, file: file.name)
    }

    /// JPEG makes transparent parts black, but the thumbnails of Slipmat are white there.
    private static func onWhite(_ image: CGImage) -> CGImage {
        guard ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo),
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return image }
        let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(area)
        context.draw(image, in: area)
        return context.makeImage() ?? image
    }
    #endif
}
