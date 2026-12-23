import SwiftUI

/// The page of the event that plays. It only shows the player, so the sound goes on when it closes.
struct LiveView: View {
    let player: LivePlayer

    var body: some View {
        VStack(spacing: 0) {
            if let event = player.event {
                titleBar(event)
                LiveVideo(stream: player.stream)
                    .overlay { status }
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .background(Color.black)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func titleBar(_ event: Event) -> some View {
        HStack(spacing: 12) {
            Button {
                player.isPageOpen = false
            } label: {
                Symbol("chevron.down", size: 17)
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .glassCircle()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Text(event.artist.name)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.preview)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Why the video does not move.
    @ViewBuilder private var status: some View {
        switch player.state {
        case .playing:
            EmptyView()
        case .paused:
            Button {
                player.play()
            } label: {
                Symbol("play.fill", size: 30)
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(Color.black.opacity(0.55))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play")
        case .loading, .reconnecting:
            VStack(spacing: 10) {
                ProgressView()
                    .tint(.white)
                Text(player.state == .loading ? "Connecting…" : "Reconnecting…")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
            }
            .padding(18)
            .background(Color.black.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }
}
