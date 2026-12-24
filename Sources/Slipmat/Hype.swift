import Foundation
import Observation
import SkipFuse
import SwiftUI

/// A quick reaction to the music.
enum Hype: String, CaseIterable {
    case heart
    case raisedHands = "raised_hands"
    case joy

    var glyph: String {
        switch self {
        case .heart: "❤️"
        case .raisedHands: "🙌"
        case .joy: "😂"
        }
    }

    var label: String {
        switch self {
        case .heart: "Heart"
        case .raisedHands: "Raised hands"
        case .joy: "Joy"
        }
    }
}

/// The hype of everyone in a live event.
@MainActor @Observable final class HypeStore {
    var total = 0
    let floaters = Floaters()
    /// Sends a frame over the socket, if there is a connection.
    @ObservationIgnored var send: (String) -> Void = { _ in }
    @ObservationIgnored private var eventID: String?
    /// The taps of the user that the next frame takes.
    @ObservationIgnored private var taps: [Hype: Int] = [:]
    @ObservationIgnored private var sending: Task<Void, Never>?
    /// The taps of the user that are on the screen, but not yet in a `hype.tick`.
    @ObservationIgnored private var unconfirmed: [Hype: Int] = [:]

    /// `nil` stops it.
    func follow(_ eventID: String?) {
        guard eventID != self.eventID else { return }
        self.eventID = eventID
        sending?.cancel()
        sending = nil
        taps = [:]
        subscribe()
    }

    /// Call this for each new socket too.
    func subscribe() {
        unconfirmed = taps
        guard let eventID else { return }
        send(#"{"event":"hype.subscribe","eventId":"\#(eventID)"}"#)
    }

    func tap(_ hype: Hype) {
        guard let eventID else { return }
        total += 1
        floaters.add([hype.glyph], isOwn: true)
        taps[hype, default: 0] += 1
        unconfirmed[hype, default: 0] += 1
        guard sending == nil else { return }
        sending = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            for (hype, count) in taps {
                send(#"{"event":"hype.send","eventId":"\#(eventID)","reaction":"\#(hype.rawValue)","count":\#(count)}"#)
            }
            taps = [:]
            sending = nil
        }
    }

    func receive(_ reactions: [String: Int], of eventID: String) {
        guard eventID == self.eventID else { return }
        var glyphs: [String] = []
        for (name, count) in reactions {
            let hype = Hype(rawValue: name)
            let own = min(count, hype.flatMap { unconfirmed[$0] } ?? 0)
            total += count - own
            if let hype {
                unconfirmed[hype, default: 0] -= own
                glyphs += Array(repeating: hype.glyph, count: count - own)
            }
        }
        floaters.add(glyphs)
    }
}

/// The buttons above the composer.
struct HypeBar: View {
    @Environment(LiveStore.self) private var live
    @Environment(\.windowWidth) private var windowWidth
    private static let margin: CGFloat = 12
    private static let spacing: CGFloat = 8

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(Hype.allCases, id: \.self) { hype in
                HypeButton(hype: hype, width: (windowWidth - 2 * Self.margin - 2 * Self.spacing) / 3) {
                    live.heartbeat.markActivity()
                    live.hype.tap(hype)
                }
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}

struct HypeButton: View {
    let hype: Hype
    let width: CGFloat
    let action: () -> Void
    @State private var taps = 0
    @State private var isLarge = false

    var body: some View {
        Button {
            action()
            taps += 1
        } label: {
            Text(hype.glyph)
                .font(.system(size: 23))
                .scaleEffect(isLarge ? 1.35 : 1)
                .frame(width: width, height: 42)
                .glassCapsule()
        }
        .buttonStyle(.plain)
        #if os(Android)
        // The effect of a tap has the shape of the whole button.
        .clipShape(Capsule())
        #endif
        .accessibilityLabel(Text(hype.label))
        .sensoryFeedback(.impact, trigger: taps)
        .task(id: taps) {
            guard taps > 0 else { return }
            withAnimation(.easeOut(duration: 0.08)) { isLarge = true }
            try? await Task.sleep(for: .milliseconds(90))
            if !Task.isCancelled { withAnimation(.spring(duration: 0.3, bounce: 0.5)) { isLarge = false } }
        }
    }
}

private extension View {
    @ViewBuilder func glassCapsule() -> some View {
        #if os(Android)
        background(Theme.panel).clipShape(Capsule())
        #else
        if #available(iOS 26, macOS 26, *) {
            glassEffect(.regular.interactive(), in: .capsule)
        } else {
            background(.regularMaterial, in: Capsule())
        }
        #endif
    }
}
