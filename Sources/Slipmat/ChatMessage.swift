import Foundation

/// The API leaves out null and default values, so those fields are optional.
struct ChatMessage: Decodable, Identifiable {
    let id: String
    let channelSlug: String
    let type: String?
    let nick: String
    let content: String
    let createdAt: Date
    let isHidden: Bool?

    var isSystem: Bool { type == "SYSTEM" }

    /// The content is escaped text with links and mentions in HTML tags.
    var text: String {
        content.replacing(/<[^>]*>/, with: "")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
