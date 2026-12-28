import Foundation

/// A message to the people who make Slipmat. They answer in the user's inbox on the website.
struct Report: Identifiable {
    enum Kind { case bug, feedback }

    static let maxPhotos = 5
    static let maxTitleLength = 80

    let id = UUID()
    let kind: Kind
    var text = ""
    var photos: [DraftPhoto] = []
    /// The chat that was open when the user started to write.
    var chatSlug: String?

    /// Slipmat wants a title, but nobody should have to write one on a phone.
    var title: String {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix { !$0.isNewline }
        return String(String.UnicodeScalarView(line.unicodeScalars.prefix(Self.maxTitleLength)))
    }
}

extension ChatSession {
    func submit(_ report: Report) async throws {
        struct Payload: Encodable {
            let title: String
            let description: String
            let fromPath: String
            let metadata: [String: String]
        }
        let payload = Payload(
            title: report.title, description: report.text.trimmingCharacters(in: .whitespacesAndNewlines),
            fromPath: report.chatSlug.map { "/chat/\($0)/" } ?? "",
            metadata: [
                "app": "Slipmat \(AppVersion.text)", "system": Device.system, "device": Device.model,
                "language": Device.language, "timezone": Device.timeZone,
            ])
        let time = BackgroundTime()
        defer { time.end() }
        _ = try await api.upload(
            report.kind == .bug ? "account/bugreport/" : "account/feedback/",
            fields: ["payload": String(decoding: JSONEncoder().encode(payload), as: UTF8.self)],
            files: report.photos.compactMap { $0.photo?.source }.map { .photo($0, field: "screenshots") })
    }
}
