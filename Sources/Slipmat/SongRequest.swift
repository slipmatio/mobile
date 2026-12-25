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
    /// The same for all requests for a song, whichever version they name. Empty for an artist and for a shout-out.
    let songID: String
    /// `nil` if any will do.
    let version: Version?
    /// If Slipmat has turned the song from Spotify into one that the artist has.
    let spotifyID: String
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
        case id, status, target, song, version, type, requesterPid, guestName, addedBy, upvoteCount, hasUpvoted, createdAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Slipmat leaves out what is empty or the default.
        func text(_ key: CodingKeys) throws -> String { try values.decodeIfPresent(String.self, forKey: key) ?? "" }
        id = try values.decode(String.self, forKey: .id)
        status = try values.decodeIfPresent(Status.self, forKey: .status) ?? .pending
        struct Named: Decodable {
            let id: String
            let title: String
            let credit: String?
        }
        struct Asked: Decodable {
            let id: String
            let name: String?
            let durationSeconds: Int?
            let bpm: Int?
        }
        struct Pick: Decodable {
            let spotifyId: String?
        }
        let pictured = try values.decodeIfPresent(Pictured<RequestTarget>.self, forKey: .target)
        let song = try values.decodeIfPresent(Named.self, forKey: .song)
        let asked = pictured?.value ?? RequestTarget(kind: .none, title: "")
        // The target has the title of a version.
        target = song.map { RequestTarget(kind: asked.kind, id: asked.id, title: $0.title, credit: $0.credit ?? "") } ?? asked
        songID = song?.id ?? ""
        version = try values.decodeIfPresent(Asked.self, forKey: .version)
            .map { Version(id: $0.id, name: $0.name ?? "", seconds: $0.durationSeconds, bpm: $0.bpm) }
        spotifyID = try values.decodeIfPresent(Pick.self, forKey: .target)?.spotifyId ?? ""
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

/// The requests for one song, which are one row in the queue.
struct QueueItem: Identifiable, Equatable {
    let id: String
    /// The oldest first.
    private(set) var requests: [SongRequest]
    private(set) var own: [SongRequest] = []

    /// The one for the song itself, or else the oldest.
    var lead: SongRequest { requests.first { $0.version == nil } ?? requests[0] }

    var isOpen: Bool { requests[0].isOpen }

    var status: SongRequest.Status { requests.contains { $0.status == .queued } ? .queued : requests[0].status }

    /// How many people want the song: those who asked for it and those who voted for it.
    var wants: Int {
        Set(requests.map { "\($0.requesterPID)\u{1}\($0.guestName)\u{1}\($0.isFromArtist)" }).count
            + requests.reduce(0) { $0 + $1.votes }
    }

    /// The one with the vote of the user, or any other: a vote for one is a vote for the song.
    var voted: SongRequest { requests.first(where: \.hasVoted) ?? requests[0] }

    var hasVoted: Bool { voted.hasVoted }

    /// Those that the user can take back.
    var withdrawable: [SongRequest] { own.filter { $0.status == .pending } }

    /// The versions that someone has asked for.
    var versions: String {
        var names: [String] = []
        for name in requests.compactMap(\.version?.summary) where !name.isEmpty && !names.contains(name) { names.append(name) }
        return names.joined(separator: ", ")
    }

    /// What it answers in a list of songs: the song, each version that someone has asked for, and what they picked.
    var keys: Set<String> {
        var keys: Set<String> = []
        for request in requests {
            if !request.songID.isEmpty { keys.insert("song:\(request.songID)") }
            if let version = request.version { keys.insert("version:\(version.id)") }
            if !request.spotifyID.isEmpty { keys.insert("spotify:\(request.spotifyID)") }
            if [.artist, .freeform, .spotify].contains(request.target.kind) { keys.insert(request.target.key) }
        }
        return keys
    }

    /// Open requests for a song are together. A song that someone asks for after the artist has handled it is new.
    static func items(of requests: [SongRequest], isOwn: (SongRequest) -> Bool) -> [QueueItem] {
        var items: [QueueItem] = []
        var places: [String: Int] = [:]
        for request in requests.sorted(by: { $0.createdAt < $1.createdAt }) {
            let state = request.isOpen ? "open" : request.status.rawValue
            let id = "\(request.songID.isEmpty ? request.id : request.songID)/\(state)"
            let place = places[id] ?? items.count
            if place == items.count {
                places[id] = place
                items.append(QueueItem(id: id, requests: []))
            }
            items[place].requests.append(request)
            if isOwn(request) { items[place].own.append(request) }
        }
        return items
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
