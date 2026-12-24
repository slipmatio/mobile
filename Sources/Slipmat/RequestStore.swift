import Foundation
import Observation
import SkipFuse

/// The song requests of the events that the user has seen.
@MainActor @Observable final class RequestStore {
    private var rooms: [String: RequestRoom] = [:]
    /// Follows only the event on screen, over the socket.
    @ObservationIgnored private var followedID: String?
    /// Sends a frame over the socket, if there is a connection.
    @ObservationIgnored var send: (String) -> Void = { _ in }
    private let api: API
    /// The user.
    private let pid: String
    private let catalogs = CatalogStore()

    init(api: API, pid: String) {
        self.api = api
        self.pid = pid
    }

    /// `nil` if the artist takes nothing from the user now, or the user cannot send anything yet.
    func openRoom(of event: Event) -> RequestRoom? {
        guard event.takesRequestsFromUser, let room = rooms[event.id], room.session.takesSongs || room.canShoutout
        else { return nil }
        return room
    }

    /// Loads the requests of an event, and follows them until the user goes to another one.
    func follow(_ event: Event) async {
        guard event.takesRequestsFromUser else { return }
        struct Page: Decodable {
            struct Payload: Decodable {
                struct Event: Decodable {
                    let requestSession: RequestSession?
                }

                let event: Event
            }

            let payload: Payload
        }
        do {
            let page: Page = try await API.decode(api.get(EventPage.path(of: event.absoluteUrl)))
            guard let session = page.payload.event.requestSession else {
                rooms[event.id] = nil
                return
            }
            let room = rooms[event.id] ?? RequestRoom(event, session, pid: pid, api: api, catalogs: catalogs)
            room.session = session
            rooms[event.id] = room
            if followedID != event.id {
                if let followedID, let old = rooms[followedID] {
                    subscribe(to: old, false)
                    // A large collection needs much memory, and reading it again is fast.
                    old.forgetCatalog()
                }
                followedID = event.id
            }
            subscribe(to: room)
            await room.loadQueue()
            if session.takesSongs { await room.loadCatalog() }
        } catch {
            Log.error("Could not load the requests of \(event.title): \(error)")
        }
    }

    /// The socket is new, so it follows nothing and can have missed some changes.
    func reconnected() {
        guard let followedID, let room = rooms[followedID] else { return }
        subscribe(to: room)
        Task {
            await room.loadQueue()
            if room.session.takesSongs { await room.loadCatalog() }
        }
    }

    private func subscribe(to room: RequestRoom, _ isOn: Bool = true) {
        send(#"{"event":"songrequests.\#(isOn ? "subscribe" : "unsubscribe")","requestSessionId":"\#(room.session.id)"}"#)
    }

    func receive(_ event: String, _ json: Data) throws {
        struct Update: Decodable {
            let requestSessionId: String
            let request: SongRequest?
            let requestId: String?
            let userPid: String?
            let upvoted: Bool?
            let upvoteCount: Int?
            let isOpen: Bool?
            let modes: String?
            let maxRequestsPerUser: Int?
            let maxShoutoutsPerUser: Int?
            let allowAudioShoutouts: Bool?
            let allowSpotifySearch: Bool?
        }
        let update: Update = try API.decode(json)
        guard let room = rooms.values.first(where: { $0.session.id == update.requestSessionId }) else { return }
        switch event {
        case "songrequest.created", "songrequest.updated":
            if let request = update.request { room.receive(request) }
        case "songrequest.deleted":
            if let id = update.requestId { room.remove(id) }
        case "songrequest.voted":
            if let id = update.requestId, let votes = update.upvoteCount {
                room.receive(votes: votes, of: id, own: update.userPid == pid ? update.upvoted : nil)
            }
        case "songrequest.session_toggled":
            if let isOpen = update.isOpen { room.session.isOpen = isOpen }
            if let modes = update.modes { room.session.modes = modes }
            if let limit = update.maxRequestsPerUser { room.session.maxRequestsPerUser = limit }
            if let limit = update.maxShoutoutsPerUser { room.session.maxShoutoutsPerUser = limit }
            if let allowed = update.allowAudioShoutouts { room.session.allowAudioShoutouts = allowed }
            if let allowed = update.allowSpotifySearch { room.session.allowSpotifySearch = allowed }
            if room.session.takesSongs { Task { await room.loadCatalog() } }
        default:
            break
        }
    }
}

private extension Event {
    /// Listeners must answer the invitation before they can ask for songs at an event that has not started.
    var takesRequestsFromUser: Bool { isOnAir || interest?.myStatus != nil }
}
