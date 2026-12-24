import Foundation
import Observation
import SkipFuse

/// The live and the upcoming events of all artists.
@MainActor @Observable final class EventStore {
    /// At most one event for each artist, the one that listeners go to.
    private(set) var live: [Event] = []
    /// The next events first. An event can also be in `live` for a moment.
    private(set) var upcoming: [Event] = []
    /// The events whose RSVP is on its way.
    private(set) var savingIDs: Set<String> = []
    /// Why the last RSVP was not saved. Here, because an event that is gone takes its button with it.
    var rsvpProblem: String?
    /// Why the events on screen are not up to date.
    private(set) var problem: String?
    /// Both lists have come at least once.
    private(set) var isLoaded = false
    /// Moves with each refresh, so that times in words stay correct.
    private(set) var now = Date.now

    private let api: API
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Grows when a response that is on its way becomes too old to show.
    @ObservationIgnored private var revision = 0
    /// What the socket told in the last minute, by event ID. The live list that the API sends can be 30 seconds old.
    @ObservationIgnored private var changes: [String: (event: Event, date: Date)] = [:]

    init(api: API) {
        self.api = api
    }

    /// The event that the artist's channel shows: the live one, or else the next one.
    func event(of artistSlug: String) -> Event? {
        live.first { $0.artist.slug == artistSlug }
            ?? upcoming.first { $0.artist.slug == artistSlug && $0.scheduledTime != nil }
    }

    func event(id: String) -> Event? {
        live.first { $0.id == id } ?? upcoming.first { $0.id == id }
    }

    func info(of event: Event) async throws -> EventInfo {
        struct Page: Decodable {
            struct Payload: Decodable {
                let event: EventInfo
            }

            let payload: Payload
        }
        let page: Page = try await API.decode(api.get(EventPage.path(of: event.absoluteUrl)))
        return page.payload.event
    }

    /// Runs until the calling task is cancelled.
    func run() async {
        while !Task.isCancelled {
            await refresh().value
            try? await Task.sleep(for: .seconds(problem == nil ? 60 : 15))
        }
    }

    @discardableResult func refresh() -> Task<Void, Never> {
        revision += 1
        // The refresh that is running then loads again.
        if let loading { return loading }
        let task = Task {
            var loaded = 0
            var newProblem: String?
            while loaded != revision {
                loaded = revision
                now = .now
                async let newLive = load("live/")
                async let newUpcoming = load("upcoming/personalized/")
                let results = await (live: newLive, upcoming: newUpcoming)
                if case .success(let events) = results.live { live = applyingChanges(to: events) }
                // An older list would undo an RSVP.
                if case .success(let events) = results.upcoming, loaded == revision, savingIDs.isEmpty { upcoming = events }
                newProblem = Self.problem(live: results.live, upcoming: results.upcoming)
            }
            problem = newProblem
            if newProblem == nil { isLoaded = true }
            loading = nil
        }
        loading = task
        return task
    }

    private func load(_ list: String) async -> Result<[Event], Error> {
        do {
            return .success(try await API.decode(api.get("public/events/\(list)")))
        } catch {
            Log.error("Could not load the events: \(error)")
            return .failure(error)
        }
    }

    private static func problem(live: Result<[Event], Error>, upcoming: Result<[Event], Error>) -> String? {
        switch (live, upcoming) {
        case (.success, .success): nil
        case (.failure(let error), .failure): error.localizedDescription
        case (.failure(let error), _): "Could not refresh live events. \(error.localizedDescription)"
        case (_, .failure(let error)): "Could not refresh upcoming events. \(error.localizedDescription)"
        }
    }

    /// Takes an event from the socket, which tells each change of its status at once.
    func receive(_ event: Event) {
        var event = event
        // The socket does not tell this.
        event.ticketPrice = (live + upcoming).first { $0.id == event.id }?.ticketPrice
        changes[event.id] = (event, .now)
        if !event.isOnAir, let next = upcoming.first(where: { $0.artist.slug == event.artist.slug && $0.isOnAir }) {
            // It warmed up beside the event that has now ended, and the live list can lack it for a while.
            changes[next.id] = (next, .now)
        }
        now = .now
        live = applyingChanges(to: live)
        if event.status != "scheduled" { upcoming.removeAll { $0.id == event.id } }
        refresh()
    }

    private func applyingChanges(to list: [Event]) -> [Event] {
        changes = changes.filter { $0.value.date.timeIntervalSinceNow > -60 }
        let events = list.filter { changes[$0.id] == nil }
            + changes.values.map(\.event).filter { $0.isOnAir && $0.isListed }
        return events
            .filter { event in
                !event.isWarmup || !events.contains { !$0.isWarmup && $0.artist.slug == event.artist.slug }
            }
            .sorted { ($0.scheduledTime ?? .distantFuture) < ($1.scheduledTime ?? .distantFuture) }
    }

    /// Shows the answer at once, and takes it back if the server refuses it. `nil` clears the answer.
    func answer(_ event: Event, _ rsvp: RSVP?) async {
        guard savingIDs.insert(event.id).inserted else { return }
        let previous = event.interest?.myStatus
        setAnswer(rsvp, to: event.id)
        defer {
            savingIDs.remove(event.id)
            // The lists that came in the meantime were not shown.
            refresh()
        }
        do {
            if let rsvp {
                _ = try await api.post("account/event-interest/", ["eventId": event.id, "status": rsvp.rawValue])
            } else {
                _ = try await api.delete("account/event-interest/\(event.id)/")
            }
        } catch {
            setAnswer(previous, to: event.id)
            rsvpProblem = error.localizedDescription
        }
    }

    private func setAnswer(_ rsvp: RSVP?, to id: String) {
        guard let index = upcoming.firstIndex(where: { $0.id == id }) else { return }
        var interest = upcoming[index].interest ?? Event.Interest(goingCount: 0)
        if interest.myStatus == .going { interest.goingCount -= 1 }
        if rsvp == .going { interest.goingCount += 1 }
        interest.myStatus = rsvp
        upcoming[index].interest = interest
    }
}
