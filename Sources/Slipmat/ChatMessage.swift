import Foundation

struct ChatMessage: Identifiable, Equatable {
    struct Quote: Codable, Equatable {
        let id: String
        var pid: String?
        var nick: String?
        var summary: String?
    }

    var quote: Quote { Quote(id: id, pid: pid, nick: nick, summary: summary) }

    struct Photo: Decodable, Equatable {
        /// `nil` until Slipmat has the photo.
        var url: String?
        var thumbnailUrl: String?
        let width: Int?
        let height: Int?
        /// The name of the file in `UploadFiles`, if this device sent the photo.
        var file: String?

        /// Where the app gets the photo.
        var source: URL? { file.map(UploadFiles.url) ?? URL(web: url) }
    }

    /// An MP3 file or a voice message.
    struct Audio: Codable, Equatable {
        /// `nil` until Slipmat has the file.
        var url: String?
        let originalFilename: String
        /// In bytes.
        let fileSize: Int
        var durationSeconds: Double?
        /// The name of the file in `UploadFiles`, until Slipmat has it.
        var file: String?

        /// The user can choose an MP3 file with any name, but a voice message always gets its name from the app.
        var mimeType: String { originalFilename.lowercased().hasSuffix(".m4a") ? "audio/mp4" : "audio/mpeg" }
    }

    /// What only event notices and the messages of ElvisBot have.
    struct Details: Codable, Equatable {
        struct Context: Codable, Equatable {
            struct Poll: Codable, Equatable {
                struct Option: Codable, Equatable {
                    let label: String
                    let votes: Int?
                }

                let options: [Option]?
            }

            let nick: String?
            let count: Int?
            let amountCents: Int?
            let currency: String?
            let message: String?
            let poll: Poll?
        }

        struct Source: Codable, Equatable {
            let title: String
            let url: String?
            let iconUrl: String?
        }

        var context: Context?
        /// ElvisBot still writes the answer, which then comes under the same ID.
        var pending: Bool?
        var sources: [Source]?
        var abuseNotice: Bool?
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
    var isHidden = false
    var eventType: String?
    var mentions: Set<String> = []
    var photo: Photo?
    var post: MarkdownPost?
    var cards: [LinkCard] = []
    /// The reaction of each person, by PID. Only the history has them, not the messages from the socket.
    var reactions: [String: String]?
    var delivery: Delivery?
    /// Whether a member posted the message as the artist. It then has the PID of the member and the name of the artist.
    /// `nil` if the server did not send it. Then only the type can tell it.
    var asArtist: Bool?
    var details: Details?
    var audio: Audio?
    var replyTo: Quote?

    var isSystem: Bool { type == "SYSTEM" }
    /// A "/me" message, such as "Uninen waves".
    var isAction: Bool { type == "ACTION" }

    /// The other notices belong to live events, which show them in their own way.
    var isEventNotice: Bool {
        guard isSystem, let event = eventType else { return false }
        return !event.hasPrefix("USER_") && event != "CHANNEL_UPDATED"
    }

    var text: String { runs.map(\.text).joined() }

    /// The message in one line, for the chat list.
    var summary: String {
        if let post { return post.isSnippet ? "Code: \(post.name)" : post.name }
        var line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // The list of chats has no details of a post, only a text such as "[document] Title".
        if type == "MARKDOWN", let match = line.wholeMatch(of: /\[(.+?)\] ?(.*)/) {
            return match.2.isEmpty ? match.1.prefix(1).uppercased() + match.1.dropFirst() : String(match.2)
        }
        if let audio, line.isEmpty { return audio.mimeType == "audio/mp4" ? "Voice message" : audio.originalFilename }
        // The list of chats has no `audio`, only the link to the file at the end of the text.
        if audio == nil, let link = runs.last, let url = link.url, ["mp3", "m4a"].contains(url.pathExtension),
           !url.absoluteString.hasSuffix(link.text), line.count > link.text.count, line.hasSuffix(link.text) {
            line = line.dropLast(link.text.count).trimmingCharacters(in: .whitespaces)
        }
        if let photo, line.isEmpty || line == photo.url { return "Photo" }
        for card in cards { if let url = card.url { line = line.replacing(url.absoluteString, with: card.caption) } }
        return isAction ? "\(nick) \(line)" : line
    }

    static func < (a: ChatMessage, b: ChatMessage) -> Bool {
        (a.createdAt, a.id) < (b.createdAt, b.id)
    }
}

extension ChatMessage {
    /// A message that this device sends. The server keeps the ID, so a retry cannot post the message twice.
    /// - Parameter artist: The artist who speaks, or `nil` if it is the user.
    init(
        sending text: String, isAction: Bool = false, photo: Photo? = nil, audio: Audio? = nil, from account: Account,
        as artist: ChatArtist?
    ) {
        id = Self.newID()
        type = isAction ? "ACTION" : artist == nil ? nil : "ARTIST"
        pid = account.pid
        nick = artist?.name ?? account.username
        asArtist = artist != nil
        content = text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
        createdAt = .now
        lastModifiedAt = nil
        self.photo = photo
        self.audio = audio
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

/// The API leaves out null and default values, so those fields are optional.
extension ChatMessage: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, type, pid, nick, content, createdAt, lastModifiedAt, isHidden, asArtist, meta, reactions, replyTo
    }

    private struct Meta: Decodable {
        let eventType: String?
        let mentions: Set<String>?
        let imagePreviews: [Photo]?
        let markdownPost: MarkdownPost?
        let audio: Audio?
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        type = try values.decodeIfPresent(String.self, forKey: .type)
        pid = try values.decode(String.self, forKey: .pid)
        nick = try values.decode(String.self, forKey: .nick)
        let meta = try values.decodeIfPresent(Meta.self, forKey: .meta)
        audio = meta?.audio
        let content = try values.decode(String.self, forKey: .content)
        if audio != nil, let link = content.ranges(of: "<a ").last {
            // Slipmat adds a link to the file, for apps that do not know `audio`.
            self.content = content[..<link.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            self.content = content
        }
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        lastModifiedAt = try values.decodeIfPresent(Date.self, forKey: .lastModifiedAt)
        isHidden = try values.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
        asArtist = try values.decodeIfPresent(Bool.self, forKey: .asArtist)
        replyTo = try values.decodeIfPresent(Quote.self, forKey: .replyTo)
        reactions = try values.decodeIfPresent([String: String].self, forKey: .reactions)
        eventType = meta?.eventType
        mentions = meta?.mentions ?? []
        post = meta?.markdownPost
        // A link in the text of an audio message can have previews too, but the message shows only its file.
        if audio == nil {
            photo = meta?.imagePreviews?.first
            cards = try values.decodeIfPresent(LinkPreviews.self, forKey: .meta)?.cards ?? []
        }
        // Details of an unknown shape must not lose the message, which always has a text.
        let details = try? values.decodeIfPresent(Details.self, forKey: .meta)
        self.details = details == Details() ? nil : details
    }
}
