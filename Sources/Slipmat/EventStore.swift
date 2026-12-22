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
    /// Moves with each refresh, so that times in words stay correct.
    private(set) var now = Date.now

    private let api: API
    @ObservationIgnored private var isLoading = false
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

    /// Runs until the calling task is cancelled.
    func run() async {
        while !Task.isCancelled {
            refresh()
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func refresh() {
        revision += 1
        // The refresh that is running then loads again.
        guard !isLoading else { return }
        isLoading = true
        Task {
            var loaded = 0
            while loaded != revision {
                loaded = revision
                now = .now
                async let newLive = load("live/")
                async let newUpcoming = load("upcoming/personalized/")
                if let newLive = await newLive { live = applyingChanges(to: newLive) }
                // An older list would undo an RSVP.
                if let newUpcoming = await newUpcoming, loaded == revision, savingIDs.isEmpty { upcoming = newUpcoming }
            }
            isLoading = false
        }
    }

    private func load(_ list: String) async -> [Event]? {
        do {
            return try await API.decode(api.get("public/events/\(list)"))
        } catch {
            Log.error("Could not load the events: \(error)")
            return nil
        }
    }

    /// Takes an event from the socket, which tells each change of its status at once.
    func receive(_ event: Event) {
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
        upcoming[index].interest = Event.Interest(myStatus: rsvp)
    }
}
