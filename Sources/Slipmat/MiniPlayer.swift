import SwiftUI

/// The player while the live page is closed. A tap on the event opens the page.
struct MiniPlayer: View {
    @Environment(LivePlayer.self) private var player

    var body: some View {
        if let event = player.event {
            HStack(spacing: 0) {
                Button {
                    player.isPageOpen = true
                } label: {
                    summary(of: event)
                }
                .buttonStyle(.plain)
                button(isPaused ? "play.fill" : "pause.fill", size: 19, label: isPaused ? "Play" : "Pause") {
                    if isPaused { player.play() } else { player.pause() }
                }
                button("xmark", size: 15, label: "Stop listening") { player.close() }
                    .opacity(0.7)
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
        }
    }

    private var isPaused: Bool { player.state == .paused }

    private func summary(of event: Event) -> some View {
        HStack(spacing: 10) {
            EventArtwork(url: event.photo, width: 34 * EventArtwork.ratio, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text(status ?? event.artist.name)
                    .font(.system(size: 12))
                    .foregroundStyle(player.state == .reconnecting ? Theme.warning : Theme.preview)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        #if !os(Android)
        .contentShape(Rectangle())
        #endif
    }

    private var status: String? {
        switch player.state {
        case .loading: "Connecting…"
        case .reconnecting: "Reconnecting…"
        case .playing, .paused: nil
        }
    }

    private func button(
        _ symbol: String, size: CGFloat, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Symbol(symbol, size: size)
                .foregroundStyle(.white)
                .frame(width: 42, height: 44)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

extension View {
    #if os(iOS)
    /// Puts the mini player above the tab bar, if the system has a place for it there.
    @ViewBuilder func miniPlayerAccessory(isVisible: Bool, namespace: Namespace.ID) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isVisible) {
                MiniPlayer()
                    .matchedTransitionSource(id: "mini player", in: namespace)
            }
        } else {
            self
        }
    }

    /// The page grows out of `miniPlayerAccessory`, and the user can swipe it down.
    @ViewBuilder func zoomsFromMiniPlayer(namespace: Namespace.ID) -> some View {
        if #available(iOS 26.1, *) {
            navigationTransition(.zoom(sourceID: "mini player", in: namespace))
        } else {
            self
        }
    }
    #endif

    /// Puts the mini player at the bottom of the first screen of a tab, if `miniPlayerAccessory` does not show it.
    @ViewBuilder func miniPlayerInset() -> some View {
        #if os(iOS)
        if #available(iOS 26.1, *) {
            self
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerCard() }
        }
        #else
        safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerCard() }
        #endif
    }
}

struct MiniPlayerCard: View {
    @Environment(LivePlayer.self) private var player

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        // The stack is always there, so that the card can fade in and out.
        ZStack {
            if player.event != nil {
                MiniPlayer()
                    .frame(height: 58)
                    .background(Theme.panel)
                    .clipShape(shape)
                    .overlay { shape.stroke(Color.white.opacity(0.12), lineWidth: 1) }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .transition(.opacity)
                    .id("player")
            }
        }
        .animation(.default, value: player.event == nil)
    }
}
