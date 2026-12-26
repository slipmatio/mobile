import Foundation
import Observation
import SkipFuse

/// A track that the artist has published in a live event.
struct NowPlaying: Decodable, Identifiable, Equatable {
    struct Track: Equatable {
        struct Release: Decodable, Equatable {
            let title: String
            let releaseYear: Int?
        }

        /// The only field that is always there: the artist can also type a track by hand.
        let title: String
        let artistNames: [String]
        let durationSeconds: Int?
        let links: [ServiceLink]?
        let release: Release?
        let artwork: Artwork?
    }

    let id: String
    /// By the clock of the artist, who is ahead of the listener.
    let playedAt: Date
    /// How long the live page shows the track.
    let visibleSeconds: Double
    let track: Track
}

extension NowPlaying.Track: Decodable {
    private enum CodingKeys: CodingKey {
        case title, artistNames, durationSeconds, links, release
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decode(String.self, forKey: .title)
        artistNames = try values.decode([String].self, forKey: .artistNames)
        durationSeconds = try values.decodeIfPresent(Int.self, forKey: .durationSeconds)
        links = try values.decodeIfPresent([ServiceLink].self, forKey: .links)
        release = try values.decodeIfPresent(Release.self, forKey: .release)
        artwork = try Artwork(from: decoder).ifAny
    }
}

extension NowPlaying.Track {
    /// `nil` if nobody knows.
    var artists: String? { artistNames.isEmpty ? nil : artistNames.joined(separator: ", ") }

    var card: LinkCard {
        LinkCard(
            style: .music, title: title, detail: artists ?? "",
            note: LinkCard.trackNote(title: title, album: release?.title, year: release?.releaseYear),
            durationSeconds: durationSeconds, artwork: artwork, links: links ?? [])
    }
}

/// Finds the track that the listener hears now.
@MainActor @Observable final class NowPlayingStore {
    private(set) var current: NowPlaying?
    @ObservationIgnored private var entries: [NowPlaying] = []
    @ObservationIgnored private var eventID: String?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    private let api: API
    private let player = LivePlayer.shared

    init(api: API) {
        self.api = api
    }

    /// `nil` stops it.
    func follow(_ eventID: String?) {
        guard eventID != self.eventID else { return }
        self.eventID = eventID
        entries = []
        update()
        ticking?.cancel()
        guard eventID != nil else { return }
        ticking = Task {
            await load()
            while !Task.isCancelled {
                update()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Call this for each new socket too, because the app can have missed a track.
    func load() async {
        guard let eventID else { return }
        do {
            let loaded: [NowPlaying] = try await API.decode(api.get("now-playing/\(eventID)/"))
            if eventID == self.eventID { entries = loaded }
        } catch {
            Log.error("Could not load Now Playing: \(error)")
        }
    }

    func receive(_ entry: NowPlaying, of eventID: String) {
        guard eventID == self.eventID, !entries.contains(where: { $0.id == entry.id }) else { return }
        entries.append(entry)
    }

    func remove(_ id: String, of eventID: String) {
        guard eventID == self.eventID else { return }
        entries.removeAll { $0.id == id }
        update()
    }

    private func update() {
        let heardAt = Date.now - player.streamDelay
        var entry = entries.filter { $0.playedAt <= heardAt }.max { $0.playedAt < $1.playedAt }
        if let last = entry, last.playedAt + last.visibleSeconds <= heardAt { entry = nil }
        guard entry != current else { return }
        current = entry
        player.track = entry?.track
    }
}
