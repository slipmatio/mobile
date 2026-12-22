import Foundation

/// The API leaves out null and default values, so those fields are optional.
struct ChatMessage: Decodable, Identifiable {
    struct Meta: Decodable {
        struct Photo: Decodable {
            let url: String?
        }

        let mentions: [String]?
        let imagePreviews: [Photo]?
    }

    let id: String
    let type: String?
    let pid: String
    let nick: String
    let content: String
    let createdAt: Date
    let lastModifiedAt: Date?
    let isHidden: Bool?
    let meta: Meta?

    var isSystem: Bool { type == "SYSTEM" }
    /// A "/me" message, such as "Uninen waves".
    var isAction: Bool { type == "ACTION" }

    /// The content is escaped text with links and mentions in HTML tags.
    var text: String {
        content.replacing(/<[^>]*>/, with: "").replacing(/&(?:#x([0-9A-Fa-f]+)|#([0-9]+)|([a-z]+));/) { match in
            let named = ["lt": "<", "gt": ">", "quot": "\"", "apos": "'", "amp": "&"]
            let code = match.1.flatMap { UInt32($0, radix: 16) } ?? match.2.flatMap { UInt32($0) }
            return code.flatMap(Unicode.Scalar.init).map(String.init)
                ?? match.3.flatMap { named[String($0)] } ?? String(match.0)
        }
    }

    /// The message in one line, for the chat list.
    var summary: String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let photo = meta?.imagePreviews?.first, line.isEmpty || line == photo.url { return "Photo" }
        return isAction ? "\(nick) \(line)" : line
    }

    func mentions(_ pid: String) -> Bool {
        meta?.mentions?.contains(pid) == true
    }

    static func < (a: ChatMessage, b: ChatMessage) -> Bool {
        (a.createdAt, a.id) < (b.createdAt, b.id)
    }
}
