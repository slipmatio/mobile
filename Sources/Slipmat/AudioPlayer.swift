import Foundation
import Observation
import SkipFuse
#if os(iOS)
import AVFoundation
#endif

/// Plays the audio messages of the chats, one at a time. It never plays while `LivePlayer` has an event, because nothing
/// may play over the artist.
@MainActor @Observable final class AudioPlayer {
    enum State: String {
        case loading, playing, paused, ended, failed
    }

    static let shared = AudioPlayer()

    /// The message that plays or is paused.
    private(set) var messageID: String?
    private var state = State.paused
    /// Where the sound of each message starts, in seconds.
    private var positions: [String: Double] = [:]
    @ObservationIgnored private lazy var sound: SoundPlayer = SoundPlayer { state in
        Task { @MainActor in AudioPlayer.shared.receive(State(rawValue: state)!) }
    }
    @ObservationIgnored private var clock: Task<Void, Never>?

    func state(of id: String) -> State { id == messageID ? state : .paused }

    func position(of id: String) -> Double { positions[id] ?? 0 }

    func toggle(_ message: ChatMessage) {
        guard LivePlayer.shared.event == nil, let url = message.audio?.url else { return }
        switch state(of: message.id) {
        case .loading, .playing:
            sound.pause()
            state = .paused
        case .paused where message.id == messageID:
            state = .loading
            sound.play()
        case .paused, .ended, .failed:
            stop()
            messageID = message.id
            state = .loading
            sound.open(url, at: position(of: message.id))
            sound.play()
        }
    }

    func seek(_ id: String, to seconds: Double) {
        positions[id] = seconds
        if id == messageID, state != .failed { sound.seek(to: seconds) }
    }

    /// The message keeps its position.
    func stop() {
        guard messageID != nil else { return }
        clock?.cancel()
        messageID = nil
        state = .paused
        sound.stop()
    }

    private func receive(_ state: State) {
        guard let id = messageID else { return }
        self.state = state
        clock?.cancel()
        switch state {
        case .playing:
            clock = Task {
                while !Task.isCancelled {
                    if let position = sound.position() { positions[id] = position }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        case .ended:
            positions[id] = 0
            stop()
        case .loading, .paused, .failed:
            break
        }
    }
}

#if os(iOS)
@MainActor final class SoundPlayer {
    private let player = AVPlayer()
    private let onChange: (_ state: String) -> Void
    private var observations: [NSKeyValueObservation] = []
    private var wantsToPlay = false
    /// The player still has to get its first `play`, so its status tells nothing.
    private var isStarting = false
    private var seeks = 0

    /// `onChange` gets the name of an `AudioPlayer.State`.
    init(onChange: @escaping (_ state: String) -> Void) {
        self.onChange = onChange
        observations = [
            player.observe(\.timeControlStatus) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            player.observe(\.currentItem?.status) { [weak self] _, _ in Task { @MainActor in self?.update() } },
        ]
        NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let item = notification.object as? AVPlayerItem
            MainActor.assumeIsolated {
                // The stream of an event also sends this.
                if let self, let item, item === self.player.currentItem { self.onChange("ended") }
            }
        }
    }

    func open(_ address: String, at seconds: Double) {
        guard let url = URL(string: address) else { return onChange("failed") }
        seeks = 0
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        seek(to: seconds)
    }

    func play() {
        wantsToPlay = true
        isStarting = true
        Task {
            do {
                try await Microphone.shared.startPlayback()
            } catch {
                Log.error("Could not turn on the sound: \(error)")
            }
            isStarting = false
            // An event can have started in the meantime.
            guard wantsToPlay else { return }
            player.play()
            update()
        }
    }

    func pause() {
        wantsToPlay = false
        player.pause()
    }

    /// Leaves the audio session on. Turning it off would also stop the sound of an event.
    func stop() {
        pause()
        player.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: Double) {
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        // AVPlayer refuses a completion handler before the file is ready.
        guard let item = player.currentItem, item.status == .readyToPlay else { return player.seek(to: time) }
        seeks += 1
        player.seek(to: time) { [weak self] _ in
            Task { @MainActor in
                if let self, item === self.player.currentItem { self.seeks -= 1 }
            }
        }
    }

    /// `nil` during a seek, because the player then still has the old position, and while the time is not a number, as
    /// without a file.
    func position() -> Double? {
        let seconds = player.currentTime().seconds
        return seeks == 0 && seconds.isFinite ? seconds : nil
    }

    private func update() {
        if player.currentItem?.status == .failed { return onChange("failed") }
        guard !isStarting else { return }
        switch player.timeControlStatus {
        case .playing: onChange("playing")
        case .waitingToPlayAtSpecifiedRate: onChange("loading")
        // Also after a phone call or unplugged headphones.
        default: onChange("paused")
        }
    }
}
#endif
