import Foundation
import Observation
import SkipFuse

/// Plays the stream of one event for the whole app. Views only show it, so no screen can stop the sound.
@MainActor @Observable final class LivePlayer {
    enum State {
        case loading, playing, paused
        /// The sound has stopped, and comes back by itself.
        case reconnecting
    }

    static let shared = LivePlayer()

    /// `nil` while the player is closed. Only a copy from the start: `LiveStore` has the current one.
    private(set) var event: Event?
    private(set) var state = State.loading {
        didSet {
            guard state != oldValue else { return }
            Log.info("Player: \(state)\(state == .playing ? ", \(streamDelay) s behind the artist" : "")")
            record.change(to: state)
            onChange()
            closeWhenSilent()
        }
    }
    /// The track that the listener hears. The lock screen shows it in place of the event.
    @ObservationIgnored var track: NowPlaying.Track? {
        didSet { if track != oldValue, let event { load(event) } }
    }
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var record = PlaybackReport()
    /// The artist has ended the event. The sound goes on until the stream runs out, because listeners are behind the
    /// artist.
    var isOver = false {
        didSet {
            guard isOver != oldValue else { return }
            stream.isOver = isOver
            closeWhenSilent()
        }
    }
    /// The stream goes on without sound. Only `Recorder` sets it.
    @ObservationIgnored var isMuted = false {
        didSet { if event != nil { stream.isMuted = isMuted } }
    }
    /// Made for the first event, because it takes time.
    @ObservationIgnored private(set) lazy var stream: StreamPlayer = StreamPlayer { isPlaying, isWaiting in
        Task { @MainActor in LivePlayer.shared.receive(isPlaying: isPlaying, isWaiting: isWaiting) }
    }
    @ObservationIgnored private var closing: Task<Void, Never>?

    /// How far the sound is behind the artist, in seconds. It changes while the stream plays.
    var streamDelay: TimeInterval {
        guard let delay = stream.delay(), 1...60 ~= delay else { return 9 }
        return delay
    }

    /// Whether there is sound, or the player tries to get it.
    var isOn: Bool { event != nil && state != .paused }

    /// `nil` while the player is closed.
    var report: PlaybackReport? {
        guard event != nil else { return nil }
        var report = record
        report.change(to: state)
        return report
    }

    func start(_ event: Event) {
        AudioPlayer.shared.stop()
        state = .loading
        record = PlaybackReport()
        load(event)
        stream.isMuted = isMuted
        stream.play()
    }

    /// Goes on with another event of the same artist. An artist has one stream, so the sound does not change.
    func follow(_ event: Event) {
        if event.id != self.event?.id { load(event) }
    }

    private func load(_ event: Event) {
        self.event = event
        stream.open(
            event.stream.absoluteString, title: track?.title ?? event.title,
            artist: track?.artists ?? event.artist.name,
            artwork: (track?.artwork?.url(.hero) ?? event.photo)?.absoluteString)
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
        isOver = false
        stream.close()
        state = .loading
    }

    private func closeWhenSilent() {
        closing?.cancel()
        guard isOver, state != .playing else { return }
        closing = Task {
            // A short gap in the network is not the end of the stream.
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { close() }
        }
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
