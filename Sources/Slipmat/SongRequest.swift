import Foundation

/// How an artist takes requests at one event.
struct RequestSession: Decodable, Equatable {
    let id: String
    var isOpen: Bool
    var modes: String
    var allowSpotifySearch: Bool
    /// 0 if there is no limit.
    var maxRequestsPerUser: Int
    /// Those without a song. 0 if there is no limit.
    var maxShoutoutsPerUser: Int
    var allowAudioShoutouts: Bool
    /// Each version of a song is a song of its own.
    let showVersions: Bool
    /// Changes when the songs or the artists of the collection change.
    let catalogVersion: String

    var takesSongs: Bool { isOpen && modes != "shoutouts" }
    var takesShoutouts: Bool { modes != "requests" }
}

/// What a listener asks for.
struct RequestTarget: Hashable, Sendable {
    enum Kind: String {
        case song, track, spotify, freeform, none
        /// Any song by the artist. Slipmat sends only `artist`. The others tell which ID a new request has.
        case artist, musicArtist, spotifyArtist
    }

    let kind: Kind
    var id = ""
    /// The name, if it is an artist.
    let title: String
    var credit = ""

    /// The same for two requests that ask for the same thing.
    var key: String {
        switch kind {
        case .artist, .musicArtist, .spotifyArtist: "artist:\(title.lowercased())"
        case .freeform: "freeform:\(title.lowercased())"
        case .song, .track, .spotify, .none: "\(kind.rawValue):\(id)"
        }
    }

    var isArtist: Bool { kind == .artist || kind == .musicArtist || kind == .spotifyArtist }
}

extension RequestTarget: Decodable {
    private enum CodingKeys: CodingKey {
        case kind, id, title, credit
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Slipmat leaves out what is empty.
        kind = Kind(rawValue: try values.decode(String.self, forKey: .kind)) ?? .none
        id = try values.decodeIfPresent(String.self, forKey: .id) ?? ""
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? ""
        credit = try values.decodeIfPresent(String.self, forKey: .credit) ?? ""
    }
}

/// A request in the queue of the artist.
struct SongRequest: Identifiable, Equatable {
    enum Status: String, Decodable {
        case pending, queued, completed, dismissed, unavailable
    }

    let id: String
    let status: Status
    let target: RequestTarget
    let artwork: Artwork?
    /// The request has no song.
    let isOnlyShoutout: Bool
    /// Empty for a guest.
    let requesterPID: String
    let guestName: String
    /// The artist added it for someone.
    let isFromArtist: Bool
    var votes: Int
    var hasVoted: Bool
    let createdAt: Date

    /// The artist has not handled it yet.
    var isOpen: Bool { status == .pending || status == .queued }
}

extension SongRequest: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, status, target, type, requesterPid, guestName, addedBy, upvoteCount, hasUpvoted, createdAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Slipmat leaves out what is empty or the default.
        func text(_ key: CodingKeys) throws -> String { try values.decodeIfPresent(String.self, forKey: key) ?? "" }
        id = try values.decode(String.self, forKey: .id)
        status = try values.decodeIfPresent(Status.self, forKey: .status) ?? .pending
        let pictured = try values.decodeIfPresent(Pictured<RequestTarget>.self, forKey: .target)
        target = pictured?.value ?? RequestTarget(kind: .none, title: "")
        artwork = pictured?.artwork
        isOnlyShoutout = try text(.type) == "shoutout"
        requesterPID = try text(.requesterPid)
        guestName = try text(.guestName)
        isFromArtist = try !text(.addedBy).isEmpty
        votes = try values.decodeIfPresent(Int.self, forKey: .upvoteCount) ?? 0
        hasVoted = try values.decodeIfPresent(Bool.self, forKey: .hasUpvoted) ?? false
        createdAt = try values.decode(Date.self, forKey: .createdAt)
    }
}

/// The one message of a new request.
enum RequestNote {
    case text(String, isShoutout: Bool)
    /// The last recording of the `RequestRoom`, which is always a shout-out.
    case recording
}

/// A new request, or a shout-out without a song.
struct RequestBody: Encodable {
    struct Message: Encodable {
        var kind = "text"
        var text: String?
        var isShoutout: Bool?
        var audioUrl: String?
    }

    let songId: String?
    let trackId: String?
    let spotifyId: String?
    let artistName: String?
    let musicArtistId: String?
    let spotifyArtistId: String?
    let freeformText: String?
    let message: Message?

    init(_ target: RequestTarget, _ message: Message?) {
        func value(_ kind: RequestTarget.Kind, _ value: String) -> String? { target.kind == kind ? value : nil }
        songId = value(.song, target.id)
        trackId = value(.track, target.id)
        spotifyId = value(.spotify, target.id)
        artistName = value(.artist, target.title)
        musicArtistId = value(.musicArtist, target.id)
        spotifyArtistId = value(.spotifyArtist, target.id)
        freeformText = value(.freeform, target.title)
        self.message = message
    }
}
