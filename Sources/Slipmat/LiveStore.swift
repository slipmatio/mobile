import Foundation
import Observation
import SkipFuse
import SwiftUI

/// The event that the user has joined, until they leave it. The live page and the mini player show it.
@MainActor @Observable final class LiveStore {
    enum Stage: Equatable {
        case joining, warmup, video, hold, ended
        case refused(Refusal)
        case failed(String)
    }

    enum Refusal {
        case ticket, unavailable, removed
    }

    private(set) var event: Event?
    var isPageOpen = false
    /// The chat of the event. It is also in the chat list if it is the channel of the artist.
    private(set) var chat: Chat?
    /// Why there is no chat.
    private(set) var chatProblem: String?
    let hype = HypeStore()
    let heartbeat = LiveHeartbeat()
    let nowPlaying: NowPlayingStore
    let polls: PollStore
    let drop = Drop()
    @ObservationIgnored var join: ((_ slug: String) async throws -> Chat)?
    @ObservationIgnored private var chatSlug = ""
    /// The chat that goes on after the event is archived.
    private(set) var nextChatSlug: String?
    /// Why the user is not in the event. `nil` when they are.
    private var obstacle: Stage?

    /// The path of the event on the website.
    @ObservationIgnored private var address = ""
    @ObservationIgnored private var entry: Task<Void, Never>?
    /// The event that the store follows over the socket.
    @ObservationIgnored private var followedID: String?
    /// Grows with each message about the event. A status that was on its way at that time is too old.
    @ObservationIgnored private var revision = 0
    private let api: API
    private let player = LivePlayer.shared

    init(api: API) {
        self.api = api
        nowPlaying = NowPlayingStore(api: api)
        polls = PollStore(api: api)
        player.onChange = { [heartbeat] in heartbeat.beat(reports: true) }
    }

    var stage: Stage {
        if let obstacle { return obstacle }
        guard let event else { return .joining }
        if event.isOver { return .ended }
        if event.technicalHold == true { return .hold }
        // The sound of the event before this one can still play.
        return event.isLive || player.event != nil ? .video : .warmup
    }

    /// Listeners can send hype.
    var takesHype: Bool { event?.isLive == true && stage == .video }

    /// The page of the event on the website.
    var page: URL { API.site.appending(path: address) }

    /// Opens the live page, or else the website.
    func open(_ event: Event, openURL: OpenURLAction) {
        guard event.opensInApp else {
            openURL(event.page)
            return
        }
        isPageOpen = true
        heartbeat.markActivity()
        if event.id == self.event?.id, obstacle == nil, self.event?.isOnAir == true {
            player.play()
        } else {
            self.event = event
            chat = nil
            followedID = nil
            obstacle = .joining
            updateFollowing()
            enter(event.absoluteUrl)
        }
    }

    func retry() {
        obstacle = .joining
        enter(address)
    }

    func leave() {
        entry?.cancel()
        followedID = nil
        event = nil
        chat = nil
        isPageOpen = false
        updateFollowing()
        player.close()
    }

    /// Leaves the event if it has nothing more to play. Otherwise the mini player keeps it.
    func pageClosed() {
        guard player.event == nil else { return }
        switch stage {
        case .ended, .refused, .failed: leave()
        case .joining, .warmup, .video, .hold: break
        }
    }

    /// The sound starts only after the server lets the user in.
    private func enter(_ address: String) {
        self.address = address
        nextChatSlug = nil
        entry?.cancel()
        entry = Task {
            do {
                let pollRevision = polls.revision
                let page: EventPage = try await API.decode(api.get(EventPage.path(of: address)))
                try Task.checkCancellation()
                if page.needsTicket {
                    refuse(.ticket)
                } else {
                    chatSlug = page.payload.event.chatChannelSlug
                    hype.total = page.payload.event.totalHype
                    heartbeat.interval = page.payload.event.pingInterval
                    heartbeat.idleThreshold = page.payload.event.idleThreshold
                    try await loadStatus(of: page.payload.event.id)
                    Task { await polls.load(page.payload.event.activePollId, since: pollRevision) }
                    await joinChat()
                }
            } catch let error as APIError where error.status == 404 {
                refuse(.unavailable)
            } catch {
                if !Task.isCancelled { obstacle = .failed(error.localizedDescription) }
            }
        }
    }

    func joinChat() async {
        chatProblem = nil
        do {
            let chat = try await join?(chatSlug)
            if !Task.isCancelled { self.chat = chat }
        } catch {
            guard !Task.isCancelled else { return }
            if (error as? APIError)?.status == 403, event?.isOver == false {
                refuse(.unavailable)
            } else {
                chat = nil
                chatProblem = error.localizedDescription
            }
        }
    }

    private func refuse(_ refusal: Refusal) {
        obstacle = .refused(refusal)
        followedID = nil
        chat = nil
        updateFollowing()
        player.close()
    }

    private func loadStatus(of id: String) async throws {
        followedID = id
        let revision = revision
        let status: Event = try await API.decode(api.get("public/events/\(id)/status/"))
        try Task.checkCancellation()
        if id == followedID, revision == self.revision { show(status) }
    }

    private func show(_ update: Event) {
        obstacle = nil
        event = update
        if update.artist.slug == player.event?.artist.slug {
            player.follow(update)
        } else if update.isLive {
            player.start(update)
        } else {
            player.close()
        }
        if player.event != nil { player.isOver = update.isOver }
        updateFollowing()
    }

    private func updateFollowing() {
        let id = event?.isOnAir == true ? followedID : nil
        hype.follow(id)
        heartbeat.follow(id)
        nowPlaying.follow(id)
        polls.follow(id)
    }
}

/// What comes over the socket.
extension LiveStore {
    /// The socket is new, so it can have missed some messages.
    func reconnected() {
        hype.subscribe()
        heartbeat.beat()
        Task { await nowPlaying.load() }
        Task { await reloadPoll() }
        if case .failed = obstacle {
            retry()
        } else if let followedID {
            Task {
                try? await loadStatus(of: followedID)
                if chat == nil { await joinChat() }
            }
        }
    }

    /// Only the page tells which poll is active now.
    private func reloadPoll() async {
        guard let id = followedID else { return }
        let revision = polls.revision
        do {
            let page: EventPage = try await API.decode(api.get(EventPage.path(of: address)))
            if id == followedID { await polls.load(page.payload.event.activePollId, since: revision) }
        } catch {
            Log.error("Could not find the active poll: \(error)")
        }
    }

    /// The user is no longer in the chat.
    func chatRemoved() {
        guard let id = followedID else { return }
        Task {
            // Slipmat also removes the chat of an event that is over, and the app can have missed the end.
            try? await loadStatus(of: id)
            if id == followedID, event?.isOver == false { refuse(.removed) }
        }
    }

    func receive(_ update: Event) {
        guard update.id == followedID else { return }
        revision += 1
        // `redirect` comes next, and an end screen between the two events would only flash.
        // Only for "ended": a cancelled event can have the address too, but no redirect follows.
        if update.status == "ended", update.redirectUrl?.isEmpty == false { return }
        show(update)
    }

    /// The artist has pressed the button of the drop. The listener hears that moment later.
    func receiveDrop(pressedAt time: Date) {
        guard let id = followedID else { return }
        let start = time + player.streamDelay - Drop.buildUp
        Task {
            try? await Task.sleep(for: .seconds(max(0, start.timeIntervalSinceNow)))
            if id == followedID, player.isOn { drop.play() }
        }
    }

    func redirect(from id: String, to address: String) {
        if id == followedID { enter(address) }
    }

    func archive(_ id: String, chatSlug: String?) {
        if id == followedID { nextChatSlug = chatSlug }
    }
}

/// Who is in a live event. The socket leaves out the profiles that it has already sent.
struct LiveAudience: Decodable, Equatable {
    let channelSlug: String
    var profiles: [String: Profile]?
    /// ElvisBot is never a member of a chat, and not in `active`, but he answers in the chats of some events.
    let elvisbot: Bool?
    let active: [String]?
    /// They listen too, but have not touched the page for a while.
    let idling: [String]?
    let offline: [String]?
    /// The listeners without an account.
    let lurkerCount: Int?

    var listeningPIDs: [String] { (active ?? []) + (idling ?? []) }
    var listenerCount: Int { listeningPIDs.count + (lurkerCount ?? 0) }
}

/// The page of an event, for the user who asks.
struct EventPage: Decodable {
    struct Payload: Decodable {
        struct Event: Decodable {
            struct Tickets: Decodable {
                let required: Bool
            }

            let id: String
            let chatChannelSlug: String
            let totalHype: Int
            /// In seconds, like `idleThreshold`.
            let pingInterval: Int
            let idleThreshold: Int
            let tickets: Tickets?
            let activePollId: String?
        }

        struct Ticket: Decodable {
            let getsIn: Bool
        }

        let event: Event
        let viewerTicket: Ticket?
    }

    let payload: Payload

    var needsTicket: Bool { payload.event.tickets?.required == true && payload.viewerTicket?.getsIn != true }

    /// `address` is `/<artist>/<event>/` or `/shows/<show>/<episode>/`.
    static func path(of address: String) -> String {
        let path = address.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(path.hasPrefix("shows/") ? "" : "public/events/")\(path)/page/"
    }
}
