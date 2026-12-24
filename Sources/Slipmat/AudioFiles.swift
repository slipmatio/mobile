import Foundation
import Observation
import SkipFuse
import SwiftUI

/// Copies an MP3 file that the user chose, and refuses what Slipmat does not take.
enum AudioFiles {
    static let maxBytes = 20 * 1024 * 1024
    private static let unreadable = Failure(errorDescription: "Could not open the file.")
    private static let tooLarge = Failure(errorDescription: "The MP3 must not exceed 20 MB.")
    private static let wrongType = Failure(errorDescription: "Only photos and MP3 files can be uploaded.")

    #if os(Android)
    /// Takes the content URI of the file.
    @concurrent static func audio(from uri: String) async throws -> ChatMessage.Audio {
        let file = try UploadFiles.new("mp3")
        guard let name = AndroidFiles.copy(uri, to: file.url.path, maxBytes: maxBytes) else { throw unreadable }
        return try check(file, name: name)
    }
    #else
    @concurrent static func audio(from url: URL) async throws -> ChatMessage.Audio {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes { throw tooLarge }
        let file = try UploadFiles.new("mp3")
        try FileManager.default.copyItem(at: url, to: file.url)
        return try check(file, name: url.lastPathComponent)
    }
    #endif

    /// Looks at the first bytes in the same way as Slipmat, because any file can have the name of an MP3.
    private static func check(_ file: (name: String, url: URL), name: String) throws -> ChatMessage.Audio {
        do {
            let data = try Data(contentsOf: file.url)
            guard data.count <= maxBytes else { throw tooLarge }
            let start = [UInt8](data.prefix(3))
            let isFrame = start.count == 3 && start[0] == 0xFF && start[1] & 0xE0 == 0xE0
            guard isFrame || start == Array("ID3".utf8) else { throw wrongType }
            return ChatMessage.Audio(originalFilename: name, fileSize: data.count, file: file.name)
        } catch {
            try? FileManager.default.removeItem(at: file.url)
            throw error
        }
    }
}

extension ChatMessage.Audio {
    /// The size as the website shows it.
    var size: String {
        let isSmall = fileSize < 1024 * 1024
        return String(format: isSmall ? "%.0f kB" : "%.2f MB", Double(fileSize) / (isSmall ? 1024 : 1024 * 1024))
    }

    /// The name without the characters that would make a folder.
    fileprivate var safeName: String { originalFilename.replacing("/", with: "-") }
}

/// Saves the files of audio messages: with the share sheet on iOS, and in the Downloads folder on Android.
@MainActor @Observable final class AudioDownload {
    static let shared = AudioDownload()

    /// The addresses of the files on their way to the share sheet.
    private(set) var loading: Set<String> = []
    private(set) var failed: Set<String> = []

    func start(_ audio: ChatMessage.Audio) {
        guard let address = audio.url, let url = URL(web: address), !loading.contains(address) else { return }
        #if os(Android)
        // The browser saves the file too.
        if !AndroidFiles.download(address, name: audio.safeName, type: audio.mimeType) {
            Task { await UIApplication.shared.open(url) }
        }
        #else
        loading.insert(address)
        failed.remove(address)
        Task {
            do {
                try await share(Self.load(url, name: audio.safeName))
            } catch {
                Log.error("Could not download a file: \(error)")
                failed.insert(address)
            }
            loading.remove(address)
        }
        #endif
    }

    #if os(iOS)
    /// The share sheet shows the name of the file, so the file gets its own name in a folder of its own.
    private static func load(_ url: URL, name: String) async throws -> URL {
        let (download, response) = try await URLSession.shared.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: name)
        try FileManager.default.moveItem(at: download, to: file)
        return file
    }

    private func share(_ file: URL) {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard var top = windows.first?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        // An iPad shows the sheet beside a view, and crashes without one.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY, width: 0, height: 0)
        sheet.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
        top.present(sheet, animated: true)
    }
    #endif
}
