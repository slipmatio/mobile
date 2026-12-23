import Foundation
import Observation
import SkipFuse
import SwiftUI

/// Plays the stream of one event for the whole app. Views only show it, so no screen can stop the sound.
@MainActor @Observable final class LivePlayer {
    enum State {
        case loading, playing, paused
        /// The sound has stopped, and comes back by itself.
        case reconnecting
    }

    static let shared = LivePlayer()

    /// `nil` while the player is closed.
    private(set) var event: Event?
    private(set) var state = State.loading {
        didSet {
            guard state != oldValue else { return }
            Log.info("Player: \(state)\(state == .playing ? ", \(streamDelay) s behind the artist" : "")")
        }
    }
    /// The live page covers the app.
    var isPageOpen = false
    /// Made for the first event, because it takes time.
    @ObservationIgnored private(set) lazy var stream: StreamPlayer = StreamPlayer { isPlaying, isWaiting in
        Task { @MainActor in LivePlayer.shared.receive(isPlaying: isPlaying, isWaiting: isWaiting) }
    }

    /// How far the sound is behind the artist, in seconds. It changes while the stream plays.
    var streamDelay: TimeInterval {
        guard let delay = stream.delay(), 1...60 ~= delay else { return 9 }
        return delay
    }

    /// Plays the event. An artist has one stream, so the sound goes on if the last event had the same artist.
    func start(_ event: Event) {
        if event.artist.slug != self.event?.artist.slug { state = .loading }
        self.event = event
        stream.open(
            event.stream.absoluteString, title: event.title, artist: event.artist.name,
            artwork: event.photo?.absoluteString)
        stream.play()
    }

    /// Opens the live page, or else the website.
    func open(_ event: Event, openURL: OpenURLAction) {
        guard event.opensInApp else {
            openURL(event.page)
            return
        }
        start(event)
        isPageOpen = true
    }

    /// Goes on with what is on air now, not where the listener paused.
    func play() {
        guard event != nil else { return }
        stream.play()
    }

    func pause() {
        stream.pause()
    }

    func close() {
        guard event != nil else { return }
        event = nil
        isPageOpen = false
        stream.close()
    }

    private func receive(isPlaying: Bool, isWaiting: Bool) {
        guard event != nil else { return }
        if isPlaying {
            state = .playing
        } else if !isWaiting {
            state = .paused
        } else {
            state = state == .playing || state == .reconnecting ? .reconnecting : .loading
        }
    }
}
