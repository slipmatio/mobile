#if os(iOS)
import AVFoundation
import MediaPlayer
import SwiftUI

/// The stream and the controls on the lock screen of iOS.
@MainActor final class StreamPlayer {
    let player = AVPlayer()
    private let nowPlaying: MPNowPlayingSession
    private let onChange: (_ isPlaying: Bool, _ isWaiting: Bool) -> Void
    private var url: URL?
    private var info: [String: Any] = [:]
    private var wantsToPlay = false
    /// The stream ends soon. Loading it again would repeat its last seconds.
    var isOver = false
    /// Another app has the sound, for example a phone call.
    private var isInterrupted = false
    private var statusObservation: NSKeyValueObservation?
    private var artworkTask: Task<Void, Never>?
    private var recovery: Task<Void, Never>?
    private var backgroundTime: BackgroundTime?

    init(onChange: @escaping (_ isPlaying: Bool, _ isWaiting: Bool) -> Void) {
        self.onChange = onChange
        nowPlaying = MPNowPlayingSession(players: [player])
        nowPlaying.automaticallyPublishesNowPlayingInfo = true
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        statusObservation = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor in self?.update() }
        }
        addCommands()
        observeAudioSession()
    }

    /// AVPlayer cannot tell how old the sound of this stream is.
    func delay() -> Double? { nil }

    /// Loads the stream, or only changes the texts and the photo if it is already open.
    func open(_ address: String, title: String, artist: String, artwork: String?) {
        info = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPNowPlayingInfoPropertyIsLiveStream: true,
        ]
        if url?.absoluteString == address {
            player.currentItem?.nowPlayingInfo = info
        } else {
            url = URL(string: address)
            load()
        }
        artworkTask?.cancel()
        artworkTask = Task {
            guard let photo = artwork.flatMap(URL.init), let (data, _) = try? await URLSession.shared.data(from: photo),
                  let image = UIImage(data: data), !Task.isCancelled
            else { return }
            // iOS asks for the photo on a thread of its own.
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
            player.currentItem?.nowPlayingInfo = info
        }
    }

    func play() {
        if !wantsToPlay || isInterrupted, player.currentItem?.status == .readyToPlay {
            player.seek(to: .positiveInfinity)
        }
        wantsToPlay = true
        isInterrupted = false
        update()
        Task {
            do {
                try await Self.activateAudio()
            } catch {
                Log.error("Could not turn on the sound: \(error)")
            }
            guard wantsToPlay else { return }
            player.play()
            _ = await nowPlaying.becomeActiveIfPossible()
        }
    }

    func pause() {
        wantsToPlay = false
        player.pause()
        update()
    }

    func close() {
        pause()
        artworkTask?.cancel()
        url = nil
        player.replaceCurrentItem(with: nil)
    }

    private func load() {
        guard let url else { return }
        let item = AVPlayerItem(url: url)
        item.nowPlayingInfo = info
        player.replaceCurrentItem(with: item)
    }

    private func update() {
        let isPlaying = wantsToPlay && player.timeControlStatus == .playing
        let isWaiting = wantsToPlay && !isInterrupted && !isPlaying
        if isWaiting, recovery == nil {
            recovery = Task { await recover() }
            // Without sound, iOS suspends the app in the background.
            backgroundTime = BackgroundTime()
        } else if !isWaiting {
            recovery?.cancel()
            recovery = nil
            backgroundTime?.end()
            backgroundTime = nil
        }
        onChange(isPlaying, isWaiting)
    }

    /// AVPlayer does not try again after an error, and can wait forever after a long break in the network.
    private func recover() async {
        // For five minutes, as the web page does.
        for attempt in 1...100 {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            if !isOver, player.currentItem?.status == .failed || attempt % 5 == 0 {
                load()
                player.play()
            }
        }
        pause()
    }

    // Not on the main thread, because it can take a moment.
    @concurrent private static func activateAudio() async throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback)
        try audio.setActive(true)
    }

    private func observeAudioSession() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated {
                self?.interrupt(
                    isOver: type == AVAudioSession.InterruptionType.ended.rawValue,
                    resumes: AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume))
            }
        }
        center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            // Unplugged headphones must not send the sound to the speaker.
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { self?.pause() }
        }
    }

    private func interrupt(isOver: Bool, resumes: Bool) {
        guard wantsToPlay else { return }
        if !isOver {
            isInterrupted = true
            update()
        } else if resumes {
            play()
        } else {
            pause()
        }
    }

    private func addCommands() {
        let commands = nowPlaying.remoteCommandCenter
        add(commands.playCommand) { $0.play() }
        add(commands.pauseCommand) { $0.pause() }
        add(commands.togglePlayPauseCommand) { $0.state == .paused ? $0.play() : $0.pause() }
        add(commands.stopCommand) { $0.pause() }
        for command in [
            commands.changePlaybackPositionCommand, commands.skipForwardCommand, commands.skipBackwardCommand,
            commands.seekForwardCommand, commands.seekBackwardCommand, commands.nextTrackCommand,
            commands.previousTrackCommand,
        ] {
            command.isEnabled = false
        }
    }

    private func add(_ command: MPRemoteCommand, action: @escaping @MainActor (LivePlayer) -> Void) {
        // iOS can call this on another thread.
        command.addTarget { @Sendable _ in
            Task { @MainActor in action(.shared) }
            return .success
        }
    }
}

/// The picture of the stream. The sound does not need it.
struct LiveVideo: UIViewRepresentable {
    let stream: StreamPlayer

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        (view.layer as! AVPlayerLayer).player = stream.player
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {}

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
    }
}
#endif
