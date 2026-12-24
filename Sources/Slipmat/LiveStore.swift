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
        case ticket, unavailable
    }

    private(set) var event: Event?
    var isPageOpen = false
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
    }

    var stage: Stage {
        if let obstacle { return obstacle }
        guard let event else { return .joining }
        if event.isOver { return .ended }
        if event.technicalHold == true { return .hold }
        // The sound of the event before this one can still play.
        return event.isLive || player.event != nil ? .video : .warmup
    }

    /// The page of the event on the website.
    var page: URL { API.site.appending(path: address) }

    /// Opens the live page, or else the website.
    func open(_ event: Event, openURL: OpenURLAction) {
        guard event.opensInApp else {
            openURL(event.page)
            return
        }
        isPageOpen = true
        if event.id == self.event?.id, obstacle == nil, self.event?.isOnAir == true {
            player.play()
        } else {
            self.event = event
            followedID = nil
            obstacle = .joining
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
        isPageOpen = false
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
                let page: EventPage = try await API.decode(api.get(EventPage.path(of: address)))
                try Task.checkCancellation()
                if page.needsTicket {
                    refuse(.ticket)
                } else {
                    try await loadStatus(of: page.payload.event.id)
                }
            } catch let error as APIError where error.status == 404 {
                refuse(.unavailable)
            } catch {
                if !Task.isCancelled { obstacle = .failed(error.localizedDescription) }
            }
        }
    }

    private func refuse(_ refusal: Refusal) {
        obstacle = .refused(refusal)
        followedID = nil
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
    }
}

/// What comes over the socket.
extension LiveStore {
    /// The socket is new, so it can have missed some messages.
    func reconnected() {
        if case .failed = obstacle {
            retry()
        } else if let followedID {
            Task { try? await loadStatus(of: followedID) }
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

    func redirect(from id: String, to address: String) {
        if id == followedID { enter(address) }
    }

    func archive(_ id: String, chatSlug: String?) {
        if id == followedID { nextChatSlug = chatSlug }
    }
}

/// The page of an event, for the user who asks.
struct EventPage: Decodable {
    struct Payload: Decodable {
        struct Event: Decodable {
            struct Tickets: Decodable {
                let required: Bool
            }

            let id: String
            let tickets: Tickets?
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
