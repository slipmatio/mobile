import SwiftUI

/// The second row of the header in an artist's chat: the event that is live now, or else the next one. The first row is
/// the title bar, and one picture lies behind both.
struct EventHeader: View {
    @Environment(EventStore.self) private var events
    @Environment(RequestStore.self) private var requests
    @Environment(LiveStore.self) private var live
    @Environment(\.openURL) private var openURL
    @ScaledMetric private var textScale: CGFloat = 1
    let event: Event
    /// The height of the status bar and the title bar. The header fills them itself, because Android cuts off the parts
    /// of a view that are outside its frame while the view fades.
    let barHeight: CGFloat
    let openPage: () -> Void
    let openRequests: (RequestRoom) -> Void

    var body: some View {
        Group {
            if isLarge {
                VStack(spacing: 12) {
                    summary
                    action
                    requestsButton
                }
            } else {
                HStack(spacing: 10) {
                    summary
                    VStack(spacing: 8) {
                        action
                        requestsButton
                    }
                }
            }
        }
        .animation(.snappy(duration: 0.3), value: hasRequests)
        .padding(.horizontal, 16)
        .padding(.top, barHeight + 6)
        .padding(.bottom, 14)
        .background { backdrop }
    }

    private var backdrop: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26)
        return EventBackdrop(event: event)
            .clipShape(shape)
            .overlay {
                shape.stroke(
                    LinearGradient(colors: [.clear, .white.opacity(0.16)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
    }

    private var summary: some View {
        Button {
            if event.isOnAir { live.open(event, openURL: openURL) } else { openPage() }
        } label: {
            HStack(spacing: 12) {
                EventArtwork(url: event.photo, width: 83, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                    status
                    Text(event.title)
                        .font(font(16, .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.plain)
        #if !os(Android)
        .accessibilityHint(event.isOnAir && !event.opensInApp ? "Opens the event in the browser" : "")
        #endif
    }

    // The stacks keep the old and the new view in one place while they change.
    private var action: some View {
        ZStack(alignment: .trailing) {
            if event.isOnAir {
                joinButton
                    .transition(.opacity)
                    .id("join")
            } else {
                RSVPButton(event: event, font: font(15, .semibold), isWide: isLarge, minWidth: buttonWidth)
                    .transition(.opacity)
                    .id("rsvp")
            }
        }
    }

    private var requestsButton: some View {
        // An empty stack would still have its space.
        ForEach(requests.openRoom(of: event).map { [$0] } ?? []) { room in
            let takesSongs = room.session.takesSongs
            Button {
                openRequests(room)
            } label: {
                HStack(spacing: 6) {
                    Symbol(
                        takesSongs ? "music.note" : "megaphone.fill", size: 13 * min(textScale, Font.maxEventTextScale))
                    // "Send a shout-out" would leave too little room for the title.
                    Text(takesSongs ? "Requests" : "Shout-out")
                        .font(font(15, .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .eventButton(isWide: isLarge, minWidth: buttonWidth, color: .white.opacity(0.18))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(takesSongs ? "Request songs" : "Send a shout-out")
            .transition(.opacity)
        }
    }

    private var status: some View {
        ZStack(alignment: .leading) {
            if event.isOnAir {
                airStatus
                    .transition(.opacity)
                    .id("air")
            } else {
                Text(event.startsAt(events.now))
                    .font(font(13, .semibold))
                    .foregroundStyle(Theme.link)
                    .lineLimit(1)
                    .transition(.opacity)
                    .id("start")
            }
        }
    }

    private var airStatus: some View {
        HStack(spacing: 7) {
            LiveBadge(isWarmup: event.isWarmup, font: font(11, .heavy))
            if let time = event.airTime(at: events.now) {
                Text(time)
                    .font(font(13, .medium))
                    .foregroundStyle(Color(hex: 0xFFC9D3))
                    .lineLimit(1)
            }
        }
    }

    private var joinButton: some View {
        Button {
            live.open(event, openURL: openURL)
        } label: {
            Text("Join now")
                .font(font(15, .semibold))
                .foregroundStyle(Color(hex: 0x6B0A22))
                .lineLimit(1)
                .eventButton(isWide: isLarge, minWidth: buttonWidth, color: .white)
        }
        .buttonStyle(.plain)
    }

    private var hasRequests: Bool { requests.openRoom(of: event) != nil }
    /// The same for both buttons when they are above each other.
    private var buttonWidth: CGFloat? { hasRequests && !isLarge ? 114 * max(textScale, 1) : nil }

    /// The title needs the whole width.
    private var isLarge: Bool { textScale > 1.3 }

    private func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .event(size, weight, textScale: textScale)
    }
}

extension Font {
    /// Larger text would leave too little room for the messages below an event, and for the title beside its photo.
    static let maxEventTextScale: CGFloat = 1.6

    /// A font for an event, which grows with the text size of the system.
    static func event(_ size: CGFloat, _ weight: Font.Weight, textScale: CGFloat) -> Font {
        let scale = min(textScale, maxEventTextScale)
        #if os(Android)
        // The system scales the font again.
        return .system(size: size * scale / textScale, weight: weight)
        #else
        return .system(size: size * scale, weight: weight)
        #endif
    }
}

struct EventArtwork: View {
    /// The width of the photos of events, relative to their height.
    static let ratio: CGFloat = 1200 / 630
    let url: URL?
    let width: CGFloat
    let height: CGFloat
    /// Part of a larger picture, so it has no edge of its own.
    var isLarge = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x3A4657), Color(hex: 0x1D2530)], startPoint: .top, endPoint: .bottom)
            Symbol("waveform", size: height * 0.4)
                .foregroundStyle(.white.opacity(0.5))
            if let url {
                RemotePhoto(url: isLarge ? url.forLargeView : url, maxPixels: isLarge ? 1200 : 384)
                    .id(url)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: isLarge ? 0 : 10))
        .overlay {
            if !isLarge { RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.16), lineWidth: 1) }
        }
        .accessibilityHidden(true)
    }
}

extension URL {
    /// The same photo. For the reason, see "a small photo has rough edges" in `learnings.md`.
    var forLargeView: URL { URL(string: "\(self)#large") ?? self }
}

/// The artwork as light behind an event.
struct EventBackdrop: View {
    @Environment(\.windowWidth) private var windowWidth
    let event: Event
    /// The width of the light, relative to the window. The light must also cover the height of the view.
    var zoom: CGFloat = 1.4
    private static let photoWidth: CGFloat = 96

    var body: some View {
        ZStack {
            Theme.background
            if let photo = event.photo {
                // Small, then blurred, then scaled up: a large blur is slow.
                RemotePhoto(url: photo, maxPixels: 384)
                    .frame(width: Self.photoWidth, height: Self.photoWidth / 1.6)
                    .clipped()
                    .blur(radius: 9)
                    .saturation(1.5)
                    .scaleEffect(windowWidth / Self.photoWidth * zoom)
                    // The clip does not limit the touches that the picture takes.
                    .allowsHitTesting(false)
                    .id(photo)
            }
            // Both are always here, because a change of opacity is smooth and a change of gradient is not.
            shade([Theme.background.opacity(0.64), Theme.background.opacity(0.8)])
                .opacity(event.isOnAir ? 0 : 1)
            shade([Color(hex: 0x5C0A20).opacity(0.8), Color(hex: 0xA50E37).opacity(0.84)])
                .opacity(event.isOnAir ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    private func shade(_ colors: [Color]) -> some View {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct LiveBadge: View {
    let isWarmup: Bool
    let font: Font

    var body: some View {
        HStack(spacing: 5) {
            LiveBars()
            Text(isWarmup ? "WARMUP" : "LIVE")
                .font(font)
                .fixedSize()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color(hex: isWarmup ? 0xC2571A : 0xFF2D55))
        .clipShape(Capsule())
    }
}

/// Bars that move like sound.
struct LiveBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUp = false
    private static let bars = [(low: 0.45, seconds: 0.52), (low: 0.3, seconds: 0.38), (low: 0.55, seconds: 0.61)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<Self.bars.count, id: \.self) { index in
                Capsule()
                    .frame(width: 2.5, height: 10)
                    .scaleEffect(x: 1, y: isUp ? 1 : Self.bars[index].low)
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: Self.bars[index].seconds).repeatForever(), value: isUp)
            }
        }
        #if !os(Android)
        // Without this, a bar that moves with its event while the animation starts repeats that move too.
        .geometryGroup()
        #endif
        .onAppear { isUp = true }
        .accessibilityHidden(true)
    }
}

extension View {
    /// The shape of the button beside an event.
    func eventButton(isWide: Bool, minWidth: CGFloat? = nil, color: Color, minHeight: CGFloat = 36) -> some View {
        padding(.horizontal, isWide || minWidth != nil ? 8 : 14)
            .frame(minWidth: minWidth, maxWidth: isWide ? .infinity : nil, minHeight: minHeight)
            .background(color)
            .clipShape(Capsule())
            #if !os(Android)
            .contentShape(Rectangle().inset(by: -6))
            #endif
    }
}
