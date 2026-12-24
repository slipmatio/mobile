import Foundation
import SkipFuse

/// Tells Slipmat that the user listens to a live event. Without it, they are missing from the audience.
@MainActor final class LiveHeartbeat {
    private struct Frame: Encodable {
        let event = "live.heartbeat"
        let eventId: String
        /// Slipmat reads a missing value as `false`.
        let active: Bool?
        let playback: PlaybackReport?
    }

    /// Sends a frame over the socket, if there is a connection.
    var send: (String) -> Void = { _ in }
    /// In seconds, like `idleThreshold`. Slipmat sets both.
    var interval = 20
    var idleThreshold = 60
    private var eventID: String?
    private var beating: Task<Void, Never>?
    private var lastActivity = Date.now
    private var reportedAt = Date.distantPast
    private let player = LivePlayer.shared

    /// `nil` stops it.
    func follow(_ eventID: String?) {
        guard eventID != self.eventID else { return }
        self.eventID = eventID
        beating?.cancel()
        guard eventID != nil else { return }
        beating = Task {
            while !Task.isCancelled {
                beat()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    /// Call this when the user does something, so that the others see that they are there and not only listen.
    func markActivity() {
        let wasActive = isActive
        lastActivity = .now
        if !wasActive { beat() }
    }

    private var isActive: Bool { lastActivity.timeIntervalSinceNow > -Double(idleThreshold) }

    /// The report grows, so it is not in each frame. `reports` sends it now.
    func beat(reports: Bool = false) {
        guard let eventID else { return }
        let report = reports || reportedAt.timeIntervalSinceNow < -60 ? player.report : nil
        if report != nil { reportedAt = .now }
        let frame = Frame(eventId: eventID, active: isActive ? true : nil, playback: report)
        guard let json = try? JSONEncoder().encode(frame) else { return }
        send(String(decoding: json, as: UTF8.self))
    }
}

/// How well the stream has played since the player opened. Artists see it after the event.
struct PlaybackReport: Encodable {
    private enum CodingKeys: CodingKey {
        case sessionId, appVersion, playedMs, bufferingMs, bufferingCount, stallsAt
    }

    let sessionId = UUID()
    #if os(Android)
    let appVersion = "Slipmat for Android"
    #else
    let appVersion = "Slipmat for iOS"
    #endif
    private var playedMs = 0
    private var bufferingMs = 0
    private var bufferingCount = 0
    /// In Unix milliseconds. Slipmat refuses more than 100.
    private var stallsAt: [Int] = []
    private var state = LivePlayer.State.loading
    private var changedAt = Date.now

    /// Adds the time since the last change.
    mutating func change(to state: LivePlayer.State) {
        let now = Date.now
        let milliseconds = max(0, Int(now.timeIntervalSince(changedAt) * 1000))
        if self.state == .playing {
            playedMs += milliseconds
        } else if self.state == .reconnecting, milliseconds >= 4000 {
            // The website does not count shorter gaps either.
            bufferingMs += milliseconds
            bufferingCount += 1
            if stallsAt.count < 100 { stallsAt.append(Int(changedAt.timeIntervalSince1970 * 1000)) }
        }
        self.state = state
        changedAt = now
    }
}
