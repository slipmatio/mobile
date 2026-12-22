import Foundation

/// The API leaves out null and default values, so those fields are optional.
struct ChatMessage: Decodable, Identifiable {
    struct Photo: Decodable {
        let url: String?
        let width: Int?
        let height: Int?
    }

    struct Meta: Decodable {
        let eventType: String?
        let mentions: [String]?
        let imagePreviews: [Photo]?
        let markdownPost: MarkdownPost?
        let songPreviews: [SongPreview]?
        let releasePreviews: [ReleasePreview]?
        let artistPreviews: [ArtistPreview]?
        let communityPreviews: [MemberPreview]?
        let urlPreviews: [PagePreview]?
    }

    /// How far a message of this device has come. A message from the server has none.
    enum Delivery: Equatable {
        case sending
        case failed(String)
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
    /// The reaction of each person, by PID. Only the history has them, not the messages from the socket.
    var reactions: [String: String]?
    var delivery: Delivery?

    private enum CodingKeys: String, CodingKey {
        case id, type, pid, nick, content, createdAt, lastModifiedAt, isHidden, meta, reactions
    }

    var isSystem: Bool { type == "SYSTEM" }
    /// A "/me" message, such as "Uninen waves".
    var isAction: Bool { type == "ACTION" }
    /// A message that a member posts as an artist has the PID of the member and the name of the artist.
    var isArtist: Bool { type == "ARTIST" }

    /// The other notices belong to live events, which show them in their own way.
    var isEventNotice: Bool {
        guard isSystem, let event = meta?.eventType else { return false }
        return !event.hasPrefix("USER_") && event != "CHANNEL_UPDATED"
    }

    var text: String { runs.map(\.text).joined() }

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

extension ChatMessage {
    /// A message that this device sends. The server keeps the ID, so a retry cannot post the message twice.
    init(sending text: String, isAction: Bool, from account: Account) {
        id = Self.newID()
        type = isAction ? "ACTION" : nil
        pid = account.pid
        nick = account.username
        content = text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
        createdAt = .now
        lastModifiedAt = nil
        isHidden = nil
        meta = nil
        delivery = .sending
    }

    /// A ULID: 48 bits of time and 80 random bits, in Crockford's Base32.
    private static func newID() -> String {
        let digits = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        let time = UInt64(Date.now.timeIntervalSince1970 * 1000)
        let timeDigits = (0..<10).reversed().map { digits[Int(time >> (UInt64($0) * 5) & 31)] }
        return String(timeDigits + (0..<16).map { _ in digits.randomElement()! })
    }
}
