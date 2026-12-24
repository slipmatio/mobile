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
        /// Someone else has asked for it.
        case wanted(votes: Int, hasVoted: Bool)
    }

    let event: Event
    var session: RequestSession
    private(set) var requests: [SongRequest] = []
    private(set) var hasQueue = false
    /// Why the queue on screen is not up to date.
    private(set) var queueProblem: String?
    /// `nil` until the first download is complete.
    private(set) var catalog: Catalog?
    private(set) var catalogProblem: String?
    /// The requests that the artist has not handled yet, by the ID of the song.
    private(set) var openRequests: [String: SongRequest] = [:]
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
        guard let saved = try await catalogs.catalog(of: event.artist.slug, showsVersions: session.showVersions)
        else { return }
        version = saved.version
        catalog = saved.catalog
        sortRequests()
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
            sortRequests()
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
        sortRequests()
    }

    func remove(_ id: String) {
        requests.removeAll { $0.id == id }
        ownShoutouts.remove(id)
        sortRequests()
    }

    /// `own` tells whether the user has voted, if the vote is theirs.
    func receive(votes: Int, of id: String, own: Bool?) {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return }
        requests[index].votes = votes
        if let own { requests[index].hasVoted = own }
        sortRequests()
    }

    /// What the artist plays soon first, then the most votes, then the oldest.
    private func sortRequests() {
        requests.sort {
            if ($0.status == .queued) != ($1.status == .queued) { return $0.status == .queued }
            return $0.votes == $1.votes ? $0.createdAt < $1.createdAt : $0.votes > $1.votes
        }
        var open: [String: SongRequest] = [:]
        for request in requests where request.isOpen {
            let id = song(of: request).id
            // Two people can ask for a song at the same moment. The user needs their own request to withdraw it.
            if open[id] == nil || isOwn(request) { open[id] = request }
        }
        openRequests = open
    }

    /// The song from the collection, with its cover, or else only what the request tells.
    func song(of request: SongRequest) -> Song {
        if let song = catalog?.song(for: request.target) { return song }
        let artwork = catalog?.artist(named: request.target.isArtist ? request.target.title : request.target.credit)?.artwork
        return Song(request.target, artwork: artwork)
    }

    func isOwn(_ request: SongRequest) -> Bool { request.requesterPID == pid && !request.isFromArtist }

    func request(for song: Song) -> SongRequest? { openRequests[song.id] }

    func state(of song: Song) -> SongState {
        guard let request = request(for: song) else { return .available }
        return isOwn(request) ? .requested : .wanted(votes: request.votes, hasVoted: request.hasVoted)
    }

    /// The requests that the user can still send, or `nil` if there is no limit.
    var requestsLeft: Int? {
        guard session.maxRequestsPerUser > 0 else { return nil }
        // Also those that the artist has handled.
        return max(0, session.maxRequestsPerUser - requests.filter(isOwn).count)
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

    func withdraw(_ request: SongRequest) async -> Bool {
        do {
            _ = try await api.delete("requests/submissions/\(request.id)/")
            remove(request.id)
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
            let artworkUrl: String?
            let thumbnailUrl: String?
            let durationSeconds: Int?
        }
        struct Artist: Decodable {
            let spotifyId: String
            let name: String
            let imageUrl: String?
            let thumbnailUrl: String?
        }
        let path = "requests/\(session.id)/spotify/"
        async let foundArtists = api.get("\(path)artists/", query: ["query": query])
        let tracks: [Track] = try await API.decode(api.get("\(path)search/", query: ["query": query]))
        let artists: [Artist] = try await API.decode(foundArtists)
        func artwork(_ full: String?, _ thumbnail: String?) -> Artwork? {
            guard let full, !full.isEmpty else { return nil }
            return Artwork(full: full, thumbnail: thumbnail.flatMap { $0.isEmpty ? nil : $0 } ?? full)
        }
        return (
            artists.map {
                Song(
                    RequestTarget(kind: .spotifyArtist, id: $0.spotifyId, title: $0.name),
                    artwork: artwork($0.imageUrl, $0.thumbnailUrl))
            },
            tracks.map {
                Song(
                    RequestTarget(kind: .spotify, id: $0.spotifyId, title: $0.title, credit: $0.credit),
                    seconds: $0.durationSeconds, artwork: artwork($0.artworkUrl, $0.thumbnailUrl))
            }
        )
    }
}
