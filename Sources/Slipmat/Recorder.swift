#if os(iOS)
import AVFoundation
#endif
import Foundation
import Observation
import SkipFuse
import SwiftUI

/// Records a voice and plays it. The microphone must not hear the artist, so the event is muted meanwhile. Its stream goes
/// on, and the sound is back at the live position at once.
@MainActor @Observable final class Recorder {
    enum State {
        case idle, recording, playing
        /// The microphone starts or stops, or the system asks the user for it.
        case busy
    }

    struct Take {
        let file: URL
        let seconds: Double
        /// What Slipmat calls the recording. After an error, the same upload is good for the next try.
        var reference: String?
    }

    /// Slipmat refuses larger files. The end of a long recording adds an index of up to 0.4 MB.
    private static let maxBytes = AudioFiles.maxBytes - 1024 * 1024

    /// In seconds. Without it, a recording can be as long as its file can be large.
    let limit: Double?
    private(set) var state = State.idle
    /// The last recording. A new one takes its place only when it is complete.
    var take: Take?
    /// The length of the new recording, or the place in the last one.
    private(set) var seconds = 0.0
    /// How loud the voice is, from 0 to 1.
    private(set) var level = 0.0
    private(set) var problem: String?
    /// The user does not let the app use the microphone.
    var isRefused = false
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private lazy var sound: SoundPlayer = SoundPlayer { [weak self] state in
        Task { @MainActor in self?.receive(AudioPlayer.State(rawValue: state)!) }
    }

    var isReady: Bool { take != nil && (state == .idle || state == .playing) }

    init(limit: Double?) {
        self.limit = limit
    }

    func record() {
        if state == .playing { pause() }
        guard state == .idle else { return }
        state = .busy
        problem = nil
        work = Task {
            if await Self.askForMicrophone() {
                // The sheet can close while the system asks.
                if !Task.isCancelled { await makeTake() }
            } else {
                isRefused = true
            }
            state = .idle
        }
    }

    /// Ends the recording or the playback. A recording is kept.
    func stop() {
        if state == .playing { pause() } else { work?.cancel() }
    }

    /// The same, but returns when `take` is complete.
    func finish() async {
        stop()
        await work?.value
    }

    /// Returns when the recording is over, for any reason. The sound is then as it was before.
    private func makeTake() async {
        // The recording ends when the screen turns off.
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        let live = LivePlayer.shared
        let isAlone = live.event == nil
        let wasOn = live.isOn
        AudioPlayer.shared.stop()
        live.isMuted = true
        defer { live.isMuted = false }
        seconds = 0
        do {
            let file = try UploadFiles.new("m4a").url
            try await Microphone.shared.start(file, isAlone: isAlone)
            state = .recording
            let limit = limit ?? .infinity
            var isFull = false
            while !Task.isCancelled, !isFull, seconds < limit, let now = await Microphone.shared.read() {
                seconds = min(now.seconds, limit)
                isFull = UploadFiles.size(of: file) >= Self.maxBytes
                // Up fast and down slowly, as a needle.
                level += (now.level - level) * (now.level > level ? 0.6 : 0.25)
                // Another app has the sound, for example a phone call.
                if wasOn, live.event != nil, !live.isOn { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            state = .busy
            level = 0
            let isSaved = await Microphone.shared.stop(isAlone: isAlone)
            if isSaved, seconds >= 1 {
                let new = Take(file: file, seconds: seconds)
                forget()
                take = new
                if isFull { problem = "The recording cannot be any longer." }
            } else {
                try? FileManager.default.removeItem(at: file)
                if seconds > 0 { problem = "That was too short. Try again." }
            }
        } catch {
            Log.error("Could not record: \(error)")
            problem = "The microphone is not available. Try again."
        }
        seconds = 0
    }

    /// Slipmat has the recording, or the user does not want it.
    func forget() {
        if let file = giveAway()?.file { try? FileManager.default.removeItem(at: file) }
    }

    /// The file then belongs to the caller.
    func giveAway() -> Take? {
        defer {
            take = nil
            seconds = 0
        }
        return take
    }

    func togglePlayback() {
        if state == .playing { return pause() }
        guard state == .idle, let take else { return }
        AudioPlayer.shared.stop()
        LivePlayer.shared.isMuted = true
        problem = nil
        state = .playing
        sound.open(take.file.absoluteString, at: seconds)
        sound.play()
    }

    private func pause() {
        work?.cancel()
        sound.stop()
        LivePlayer.shared.isMuted = false
        state = .idle
        // AVPlayer tells that it has paused before it tells that the recording is over.
        if let take, take.seconds - seconds < 0.3 { seconds = 0 }
    }

    private func receive(_ event: AudioPlayer.State) {
        guard state == .playing, let take else { return }
        work?.cancel()
        switch event {
        case .loading:
            break
        case .playing:
            work = Task {
                while !Task.isCancelled {
                    if let position = sound.position() { seconds = min(position, take.seconds) }
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        case .paused:
            pause()
        case .ended:
            seconds = 0
            pause()
        case .failed:
            pause()
            problem = "Could not play the recording."
        }
    }

    private static func askForMicrophone() async -> Bool {
        #if os(iOS)
        await AVAudioApplication.requestRecordPermission()
        #elseif os(Android)
        await withCheckedContinuation { answer in
            AndroidMicrophone.ask { answer.resume(returning: $0) }
        }
        #endif
    }
}

#if os(iOS)
/// The microphone and the audio session, which the whole app shares. An actor makes the changes one at a time and not on
/// the main thread, because they can take a moment.
actor Microphone {
    static let shared = Microphone()
    private let session = AVAudioSession.sharedInstance()
    private var recorder: AVAudioRecorder?

    /// Turns on the sound for the event and the audio messages.
    func startPlayback() throws {
        // The lock screen can start the event during a recording, which needs its own category. That one plays too.
        if recorder == nil { try session.setCategory(.playback) }
        try session.setActive(true)
    }

    /// `isAlone` tells that the app has no event open.
    func start(_ file: URL, isAlone: Bool) throws {
        do {
            // Without the options, the sound moves to the earpiece, and leaves Bluetooth headphones and AirPlay.
            try session.setCategory(
                .playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP, .allowAirPlay])
            try session.setActive(true)
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000,
            ]
            let recorder = try AVAudioRecorder(url: file, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.record() else { throw Failure(errorDescription: "The recorder did not start.") }
            self.recorder = recorder
        } catch {
            restore(isAlone: isAlone)
            throw error
        }
    }

    /// `nil` if the recording has ended by itself, for example because of a phone call.
    func read() -> (seconds: Double, level: Double)? {
        guard let recorder, recorder.isRecording else { return nil }
        recorder.updateMeters()
        // From a quiet room to a loud voice, in decibels.
        let level = (Double(recorder.averagePower(forChannel: 0)) + 48) / 40
        return (recorder.currentTime, min(max(level, 0), 1))
    }

    /// Returns whether there is a recording.
    func stop(isAlone: Bool) -> Bool {
        recorder?.stop()
        defer { recorder = nil }
        restore(isAlone: isAlone)
        return recorder != nil
    }

    private func restore(isAlone: Bool) {
        do {
            try session.setCategory(.playback)
            // The music of another app goes on. With an event, this would stop the event.
            if isAlone { try session.setActive(false, options: .notifyOthersOnDeactivation) }
        } catch {
            Log.error("Could not restore the sound: \(error)")
        }
    }
}
#elseif os(Android)
/// Starting and stopping can take a moment, so it is not on the main thread.
actor Microphone {
    static let shared = Microphone()
    private let microphone = AndroidMicrophone()

    /// `isAlone` tells that the app has no event open.
    func start(_ file: URL, isAlone: Bool) throws {
        guard microphone.start(file.path, takesFocus: isAlone) else {
            throw Failure(errorDescription: "The recorder did not start.")
        }
    }

    /// `nil` if another app has the sound, for example a phone call.
    func read() -> (seconds: Double, level: Double)? {
        microphone.isOn() ? (microphone.seconds(), microphone.level()) : nil
    }

    /// Returns whether there is a recording.
    func stop(isAlone: Bool) -> Bool { microphone.stop() }
}
#endif
