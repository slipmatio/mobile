import Foundation
import Observation
import SkipFuse

/// The song requests of one event: the collection of the artist, and the queue.
@MainActor @Observable final class RequestRoom: Identifiable {
    /// What a listener can do with a song.
    enum SongState: Equatable {
        case available
        /// The user has asked for it.
        case requested
        /// Only others have asked for it.
        case wanted(count: Int, hasVoted: Bool)
    }

    let event: Event
    var session: RequestSession
    private(set) var requests: [SongRequest] = []
    /// `requests` by song: what the artist plays soon first, then the most wanted, then the oldest.
    private(set) var queue: [QueueItem] = []
    private(set) var hasQueue = false
    /// Why the queue on screen is not up to date.
    private(set) var queueProblem: String?
    /// `nil` until the first download is complete.
    private(set) var catalog: Catalog?
    private(set) var catalogProblem: String?
    /// The songs that the artist has not handled yet, by `QueueItem.keys`.
    private(set) var openItems: [String: QueueItem] = [:]
    /// The requests of the user, also those that the artist has handled. Stored, because every song in a list needs it.
    private var ownCount = 0
    /// The IDs of the shout-outs without a song that the user has sent.
    private var ownShoutouts: Set<String> = []
    /// Here and not in the sheet, so that a closed sheet does not lose the recording.
    let recorder = Recorder(limit: 120)
    /// The requests whose vote is on its way.
    private(set) var savingIDs: Set<String> = []
    /// Why the last vote or withdrawal had no effect.
    var problem: ActionProblem?

    private let pid: String
    private let api: API
    private let catalogs: CatalogStore
    /// The version of `catalog`.
    @ObservationIgnored private var version: String?
    @ObservationIgnored private var loading: Task<Void, Never>?

    nonisolated var id: String { event.id }

    init(_ event: Event, _ session: RequestSession, pid: String, api: API, catalogs: CatalogStore) {
        self.event = event
        self.session = session
        self.pid = pid
        self.api = api
        self.catalogs = catalogs
    }

    // MARK: Collection

    /// Shows the collection from this device, then downloads what has changed.
    func loadCatalog() async {
        if let loading { return await loading.value }
        let task = Task {
            catalogProblem = nil
            do {
                if catalog == nil { try await readCatalog() }
                if version != session.catalogVersion {
                    try await catalogs.update(event.artist.slug, for: session, api)
                    try await readCatalog()
                }
            } catch {
                Log.error("Could not load the collection: \(error)")
                catalogProblem = error.localizedDescription
            }
            loading = nil
        }
        loading = task
        await task.value
    }

    private func readCatalog() async throws {
        guard let saved = try await catalogs.catalog(of: event.artist.slug) else { return }
        version = saved.version
        catalog = saved.catalog
    }

    func forgetCatalog() {
        catalog = nil
        version = nil
    }

    // MARK: Queue

    func loadQueue() async {
        struct Queue: Decodable {
            let isOpen: Bool?
            let maxRequestsPerUser: Int?
            let maxShoutoutsPerUser: Int?
            let submissions: [SongRequest]?
        }
        do {
            let queue: Queue = try await API.decode(api.get("requests/\(session.id)/submissions/"))
            session.isOpen = queue.isOpen ?? false
            session.maxRequestsPerUser = queue.maxRequestsPerUser ?? 0
            session.maxShoutoutsPerUser = queue.maxShoutoutsPerUser ?? 0
            let submissions = queue.submissions ?? []
            requests = submissions.filter { !$0.isOnlyShoutout }
            ownShoutouts = Set(submissions.filter { $0.isOnlyShoutout && isOwn($0) }.map(\.id))
            hasQueue = true
            queueProblem = nil
            updateQueue()
        } catch {
            queueProblem = error.localizedDescription
        }
    }

    func receive(_ request: SongRequest) {
        guard !request.isOnlyShoutout else {
            if isOwn(request) { ownShoutouts.insert(request.id) }
            return
        }
        if let index = requests.firstIndex(where: { $0.id == request.id }) {
            var request = request
            // The socket tells everyone the same, so it cannot know this.
            request.hasVoted = requests[index].hasVoted
            requests[index] = request
        } else {
            requests.append(request)
        }
        updateQueue()
    }

    func remove(_ id: String) {
        requests.removeAll { $0.id == id }
        ownShoutouts.remove(id)
        updateQueue()
    }

    /// `own` tells whether the user has voted, if the vote is theirs.
    func receive(votes: Int, of id: String, own: Bool?) {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return }
        requests[index].votes = votes
        if let own { requests[index].hasVoted = own }
        updateQueue()
    }

    private func updateQueue() {
        queue = QueueItem.items(of: requests, isOwn: isOwn).map { (item: $0, wants: $0.wants) }.sorted {
            if ($0.item.status == .queued) != ($1.item.status == .queued) { return $0.item.status == .queued }
            return $0.wants == $1.wants ? $0.item.requests[0].createdAt < $1.item.requests[0].createdAt : $0.wants > $1.wants
        }.map(\.item)
        var open: [String: QueueItem] = [:]
        for item in queue where item.isOpen {
            // Several people can ask for any song by an artist. The user needs their own request to withdraw it.
            for key in item.keys where open[key] == nil || open[key]?.own.isEmpty == true && !item.own.isEmpty { open[key] = item }
        }
        openItems = open
        let own = requests.filter(isOwn).count
        if own != ownCount { ownCount = own }
    }

    /// The song from the collection, with its cover, or else only what the requests tell.
    func song(of item: QueueItem) -> Song {
        let request = item.lead
        let known = catalog?.song(for: RequestTarget(kind: .song, id: request.songID, title: "")) ?? catalog?.song(for: request.target)
        var song = known ?? Song(request.target)
        song.artwork = song.artwork ?? request.artwork
            ?? catalog?.artist(named: request.target.isArtist ? request.target.title : request.target.credit)?.artwork
        return song
    }

    func isOwn(_ request: SongRequest) -> Bool { request.requesterPID == pid && !request.isFromArtist }

    func item(for song: Song) -> QueueItem? { openItems[song.version.map { "version:\($0.id)" } ?? song.id] }

    func state(of song: Song) -> SongState {
        guard let item = item(for: song) else { return .available }
        return item.own.isEmpty ? .wanted(count: item.wants, hasVoted: item.hasVoted) : .requested
    }

    /// The requests that the user can still send, or `nil` if there is no limit.
    var requestsLeft: Int? {
        session.maxRequestsPerUser > 0 ? max(0, session.maxRequestsPerUser - ownCount) : nil
    }

    var canRequest: Bool { session.takesSongs && requestsLeft != 0 }

    /// The shout-outs without a song that the user can still send, or `nil` if there is no limit.
    var shoutoutsLeft: Int? {
        session.maxShoutoutsPerUser > 0 ? max(0, session.maxShoutoutsPerUser - ownShoutouts.count) : nil
    }

    var canShoutout: Bool { session.isOpen && session.takesShoutouts && shoutoutsLeft != 0 }

    // MARK: Actions

    /// Without a song, the note must be a shout-out.
    func send(_ song: Song?, _ note: RequestNote?) async throws {
        do {
            let message: RequestBody.Message? = switch note {
            case .text(let text, let isShoutout): RequestBody.Message(text: text, isShoutout: isShoutout)
            case .recording: RequestBody.Message(kind: "audio", audioUrl: try await uploadRecording())
            case nil: nil
            }
            let body = RequestBody(song?.target ?? RequestTarget(kind: .none, title: ""), message)
            try await receive(API.decode(api.post("requests/\(session.id)/submissions/", body)))
            if case .recording = note { recorder.forget() }
        } catch let error as APIError where error.status == 409 || error.status == 400 {
            // The queue or the settings are not what the app thought.
            await loadQueue()
            throw error
        }
    }

    private func uploadRecording() async throws -> String {
        guard let take = recorder.take else { throw Failure(errorDescription: "Record your shout-out first.") }
        if let reference = take.reference { return reference }
        struct Reply: Decodable {
            let shoutoutAudioUrl: String
        }
        do {
            let reply: Reply = try await API.decode(
                api.upload(
                    "requests/\(session.id)/shoutout-audio/", fields: [:], file: take.file, name: "shoutout.m4a",
                    type: "audio/mp4", onProgress: { _ in }))
            recorder.take?.reference = reply.shoutoutAudioUrl
            return reply.shoutoutAudioUrl
        } catch let error as APIError {
            let reason: String
            switch error.status {
            // These have a reason for the user.
            case 401, 409: throw error
            case 400, 422: reason = "The recording could not be used. Record it again."
            case 403: reason = "You cannot send shout-outs to this event."
            case 404: reason = "Shout-outs are closed."
            case 413: reason = "The recording is too long."
            default: reason = "The recording could not be sent. Try again."
            }
            throw Failure(errorDescription: reason)
        }
    }

    /// Shows the vote at once, and takes it back if the server refuses it.
    func toggleVote(_ request: SongRequest) async {
        guard savingIDs.insert(request.id).inserted else { return }
        defer { savingIDs.remove(request.id) }
        let hasVoted = !request.hasVoted
        receive(votes: request.votes + (hasVoted ? 1 : -1), of: request.id, own: hasVoted)
        struct Reply: Decodable {
            let upvoted: Bool
            let upvoteCount: Int
        }
        do {
            let path = "requests/submissions/\(request.id)/upvote/"
            let reply: Reply = try await API.decode(
                hasVoted ? api.post(path, [String: String]()) : api.delete(path))
            receive(votes: reply.upvoteCount, of: request.id, own: reply.upvoted)
        } catch {
            receive(votes: request.votes, of: request.id, own: request.hasVoted)
            problem = ActionProblem(title: "Could not save your vote", reason: error.localizedDescription)
        }
    }

    /// Takes back all requests of the user for the song.
    func withdraw(_ item: QueueItem) async -> Bool {
        do {
            for request in item.withdrawable {
                _ = try await api.delete("requests/submissions/\(request.id)/")
                remove(request.id)
            }
            return true
        } catch {
            problem = ActionProblem(title: "Could not withdraw the request", reason: error.localizedDescription)
            await loadQueue()
            return false
        }
    }

    // MARK: Spotify

    func searchSpotify(_ query: String) async throws -> (artists: [Song], songs: [Song]) {
        struct Track: Decodable {
            let spotifyId: String
            let title: String
            let credit: String
            /// Its `imageUrl`.
            let artworkUrl: String?
            let durationSeconds: Int?
        }
        struct Artist: Decodable {
            let spotifyId: String
            let name: String
        }
        let path = "requests/\(session.id)/spotify/"
        async let foundArtists = api.get("\(path)artists/", query: ["query": query])
        let tracks: [Pictured<Track>] = try await API.decode(api.get("\(path)search/", query: ["query": query]))
        let artists: [Pictured<Artist>] = try await API.decode(foundArtists)
        return (
            artists.map {
                Song(RequestTarget(kind: .spotifyArtist, id: $0.spotifyId, title: $0.name), artwork: $0.artwork)
            },
            tracks.map {
                var artwork = $0.artwork
                artwork?.imageUrl = $0.artworkUrl
                return Song(
                    RequestTarget(kind: .spotify, id: $0.spotifyId, title: $0.title, credit: $0.credit),
                    seconds: $0.durationSeconds, artwork: artwork)
            }
        )
    }
}
