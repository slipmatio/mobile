import SwiftUI

/// The strip below the video: the artist, and beside it the track that the listener hears. A new track slides in by
/// itself.
struct LiveStrip: View {
    private enum Page {
        case artist, track
    }

    static let height: CGFloat = 64

    @Environment(\.windowWidth) private var width
    let live: LiveStore
    let artist: Event.Artist
    @Binding var problem: ActionProblem?
    let open: (ChatScreen) -> Void
    /// It stays until the strip is back at the artist.
    @State private var entry: NowPlaying?
    @State private var page: Page?

    init(
        live: LiveStore, artist: Event.Artist, problem: Binding<ActionProblem?>, open: @escaping (ChatScreen) -> Void
    ) {
        self.live = live
        self.artist = artist
        _problem = problem
        self.open = open
        // The strip comes back each time the keyboard closes, and must not slide then.
        _entry = State(initialValue: live.nowPlaying.current)
        _page = State(initialValue: live.nowPlaying.current == nil ? .artist : .track)
    }

    var body: some View {
        pages
            .frame(height: Self.height)
            .background(Color.black.opacity(0.4))
            .overlay(alignment: .bottom) { Color.white.opacity(0.08).frame(height: 1) }
            .overlay(alignment: .bottom) {
                if entry != nil { dots }
            }
            .task(id: live.nowPlaying.current?.id) { await follow(live.nowPlaying.current) }
    }

    private func follow(_ current: NowPlaying?) async {
        if let current {
            guard current != entry else { return }
            // If a new page comes with an animation, the scroll on iOS stops a few points away from it.
            withAnimation(entry == nil ? nil : .default) { entry = current }
            // The strip can only move to a page that is already there.
            try? await Task.sleep(for: .milliseconds(80))
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.45)) { page = .track } }
        } else if entry != nil {
            withAnimation(.easeInOut(duration: 0.45)) { page = .artist }
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { entry = nil }
        }
    }

    #if os(Android)
    private var pages: some View {
        TabView(selection: $page) {
            artistPage.tag(Page?.some(.artist))
            if let entry { trackPage(entry).tag(Page?.some(.track)) }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }
    #else
    // Not a `TabView`, which can lose its place when a page comes or goes.
    private var pages: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                artistPage
                    .frame(width: width)
                    .id(Page.artist)
                if let entry {
                    trackPage(entry)
                        .frame(width: width)
                        .id(Page.track)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        // `scrollPosition` alone shows the artist when the live page opens at a track.
        .defaultScrollAnchor(page == .track ? .trailing : .leading)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
    #endif

    private var artistPage: some View {
        LiveArtistStrip(artist: artist, problem: $problem) { open(.eventArtist) }
            .frame(height: Self.height)
    }

    private func trackPage(_ entry: NowPlaying) -> some View {
        // For the ID, see "a view appears without its transition" in `learnings.md`.
        ZStack {
            LiveTrackStrip(track: entry.track) { open(.track(entry)) }
                .transition(.opacity)
                .id(entry.id)
        }
        .frame(height: Self.height)
    }

    private var dots: some View {
        HStack(spacing: 5) {
            ForEach([Page.artist, .track], id: \.self) { dot in
                Circle()
                    .fill(Color.white.opacity(page == dot ? 0.85 : 0.28))
                    .frame(width: 5, height: 5)
            }
        }
        .padding(.bottom, 4)
        .accessibilityHidden(true)
    }
}

struct LiveTrackStrip: View {
    let track: NowPlaying.Track
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                SongCover(track, side: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    HStack(spacing: 6) {
                        LiveBars()
                            .foregroundStyle(Theme.link)
                        Text(track.artists ?? "Now playing")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.75))
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                Symbol("chevron.right", size: 13)
                    .foregroundStyle(Color.white.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .frame(height: LiveStrip.height)
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Now playing: \(track.title)\(track.artists.map { " by \($0)" } ?? "")"))
        .background {
            ZStack {
                Theme.coverColor(track.artwork, key: track.title)
                LinearGradient(
                    colors: [.black.opacity(0.35), .black.opacity(0.7)], startPoint: .leading, endPoint: .trailing)
            }
        }
    }
}

struct LiveTrackView: View {
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.openURL) private var openURL
    @Environment(ChatSession.self) private var chats
    let track: NowPlaying.Track

    var body: some View {
        ScrollView {
            MusicCard(card: track.card, width: Self.cardWidth(windowWidth))
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .contextMenu {
                    ForEach(track.card.musicActions(preferred: chats.account.musicService, openURL: openURL)) { action in
                        Button(action.title, action: action.perform)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
        }
        .themedScreen()
        .navigationTitle("Now playing")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static func cardWidth(_ windowWidth: CGFloat) -> CGFloat { min(windowWidth - 32, 460) }

    /// Of the sheet, with its bar.
    static func height(_ windowWidth: CGFloat) -> CGFloat { cardWidth(windowWidth) + 250 }
}
