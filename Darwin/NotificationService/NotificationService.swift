import ImageIO
import UniformTypeIdentifiers
import UserNotifications

/// Adds the photo of the sender to a chat notification before iOS shows it. iOS runs this outside the app.
final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(
        _ request: UNNotificationRequest, withContentHandler show: @escaping (UNNotificationContent) -> Void
    ) {
        // Only one thread at a time uses these.
        nonisolated(unsafe) let show = show
        nonisolated(unsafe) let content = request.content.mutableCopy() as! UNMutableNotificationContent
        guard let url = (content.userInfo["icon"] as? String).flatMap({ URL(string: $0) }) else { return show(content) }
        // iOS stops the extension after 30 seconds, and the notification must not wait long for its photo.
        let download = URLRequest(url: url, timeoutInterval: 8)
        URLSession.shared.dataTask(with: download) { data, _, _ in
            if let photo = data.flatMap(Self.attachment) { content.attachments = [photo] }
            show(content)
        }.resume()
    }

    /// Writes the photo as a JPEG, because iOS does not take WebP here.
    private static func attachment(_ data: Data) -> UNNotificationAttachment? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 600,
        ]
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let output = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { return nil }
        // iOS moves the file to its own storage.
        return try? UNNotificationAttachment(identifier: "photo", url: file)
    }
}
