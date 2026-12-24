import SwiftUI

/// An artist in the collection: a large photo that collapses, what Slipmat knows about them, and their songs.
struct ArtistPage: View {
    @Environment(RequestRoom.self) private var room
    @Environment(\.windowWidth) private var windowWidth
    let artist: SongArtist
    @State private var songs: [Song] = []
    @State private var scroll = HeroScroll()
    @State private var barHeight: CGFloat = 0

    var body: some View {
        ZStack(alignment: .top) {
            ArtistHero(artist: artist, height: heroHeight, scroll: scroll)
            list
            ArtistBar(height: barHeight, scroll: scroll)
        }
        .ignoresSafeArea(edges: .top)
        .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.top) { barHeight = $0 }
        .requestScreen()
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) { ArtistBarTitle(name: artist.name, barHeight: barHeight, scroll: scroll) }
        }
        .onAppear {
            // Now, because the numbers belong to the collection that the user came from.
            if songs.isEmpty, let catalog = room.catalog { songs = artist.songs.map { catalog.songs[$0] } }
        }
    }

    private var heroHeight: CGFloat { artist.artwork == nil ? 250 : min(windowWidth * 1.02, 460) }

    #if os(iOS)
    private var list: some View {
        SongTable(
            id: songs.count, count: songs.count + 2,
            row: { row in
                switch row {
                case 0: .view(id: "name", AnyView(name))
                case 1: .view(id: "facts", AnyView(facts.padding(.horizontal, 16).background(Theme.background)))
                default: .song(songs[row - 2])
                }
            },
            startsBehindBar: true,
            onScroll: { end in
                if max(0, end) != scroll.bottom { scroll.bottom = max(0, end) }
            })
            .ignoresSafeArea()
    }
    #else
    private var list: some View {
        List {
            name
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).maxY }) { scroll.bottom = $0 }
                .onDisappear { scroll.bottom = 0 }
                .requestRow(leading: 0, trailing: 0)
            facts
                .requestRow(background: Theme.background)
            ForEach(songs) { song in
                SongRow(song: song)
                    .prefetchesCovers(after: song, in: songs, artwork: \.artwork)
                    .requestRow(trailing: 12, background: Theme.background)
            }
        }
        .requestList()
        .contentMargins(.top, 0, for: .scrollContent)
    }
    #endif

    private var name: some View {
        Text(artist.name)
            .font(.system(size: 36, weight: .heavy))
            .foregroundStyle(.white)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: heroHeight, alignment: .bottom)
            .background {
                LinearGradient(
                    colors: [.clear, Theme.background.opacity(0.35), Theme.background],
                    startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom)
            }
            .accessibilityAddTraits(.isHeader)
    }

    private var facts: some View {
        ArtistFacts(artist: artist)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Where the lower edge of the photo is on the screen. An object, so that only the views that move with it are drawn
/// again.
@MainActor @Observable final class HeroScroll {
    var bottom: CGFloat = 1000

    /// From 0 to 1, when the photo is almost behind the bar.
    func collapse(barHeight: CGFloat) -> CGFloat {
        min(max((barHeight + 56 - bottom) / 40, 0), 1)
    }
}

struct ArtistHero: View {
    @Environment(\.windowWidth) private var windowWidth
    let artist: SongArtist
    let height: CGFloat
    let scroll: HeroScroll

    var body: some View {
        // The photo grows when the user pulls the page down, and moves slower than the page when it scrolls away.
        let distance = scroll.bottom == 1000 ? 0 : scroll.bottom - height
        ZStack {
            Theme.coverColor(artist.artwork, key: artist.name)
            LinearGradient(
                colors: [.clear, Color(hex: 0x0D113C).opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let artwork = artist.artwork {
                ArtworkPhoto(artwork: artwork, size: .hero)
                // For the clock and the back button.
                LinearGradient(
                    colors: [Theme.background.opacity(0.7), .clear], startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.35))
            }
        }
        .frame(width: windowWidth, height: height + max(0, distance))
        .clipped()
        .offset(y: min(0, distance) * 0.45)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ArtistBar: View {
    let height: CGFloat
    let scroll: HeroScroll

    var body: some View {
        Theme.background
            .frame(height: height)
            .opacity(scroll.collapse(barHeight: height))
            .allowsHitTesting(false)
    }
}

struct ArtistBarTitle: View {
    let name: String
    let barHeight: CGFloat
    let scroll: HeroScroll

    var body: some View {
        Text(name)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .opacity(scroll.collapse(barHeight: barHeight))
    }
}

struct ArtistFacts: View {
    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    let artist: SongArtist
    @State private var showsBio = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !artist.genres.isEmpty {
                Text(artist.genres.prefix(4).map(\.capitalized).joined(separator: " · "))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.preview)
                    .lineLimit(2)
            }
            anySong
            if !artist.bio.isEmpty { bio }
            if !links.isEmpty { ServiceLinkButtons(links: links) }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Songs")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text("\(artist.songs.count)")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.top, 6)
        }
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var anySong: some View {
        Button {
            navigation.open(artist.anySong)
        } label: {
            HStack(spacing: 8) {
                switch room.state(of: artist.anySong) {
                case .available:
                    Symbol("plus", size: 15)
                    Text("Request any song by \(artist.name)")
                case .requested:
                    Symbol("checkmark", size: 15)
                    Text("You requested any song")
                case .wanted(let votes, _):
                    Symbol("arrow.up", size: 15)
                    Text("Vote for any song · \(votes)")
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(room.state(of: artist.anySong) == .available && room.canRequest ? Theme.accent : Theme.panel)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var bio: some View {
        Button {
            withAnimation { showsBio.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(artist.bio)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.preview)
                    .lineSpacing(3)
                    .lineLimit(showsBio ? nil : 4)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if artist.bio.count > 180 {
                    Text(showsBio ? "Show less" : "Read more")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.link)
                }
            }
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.plain)
    }

    /// The first link of each site.
    private var links: [ServiceLink] {
        let links = (try? JSONDecoder().decode([ServiceLink].self, from: Data(artist.links.utf8))) ?? []
        var names: Set<String> = []
        return links.filter { names.insert($0.name).inserted }
            .sorted { ($0.player == nil ? 1 : 0) < ($1.player == nil ? 1 : 0) }
    }
}

/// The sites of an artist, which open outside the app.
struct ServiceLinkButtons: View {
    @Environment(\.openURL) private var openURL
    let links: [ServiceLink]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(links, id: \.url) { link in
                    Button {
                        if let url = URL(string: link.url) { openURL(url) }
                    } label: {
                        HStack(spacing: 7) {
                            if let player = link.player { player.logo(size: 16) } else { Symbol("globe", size: 15) }
                            Text(link.name)
                                .font(.system(size: 14, weight: .medium))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .frame(height: 36)
                        .background(Theme.panel)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

extension View {
    /// Otherwise iOS blurs the top of the photo.
    @ViewBuilder func withoutTopBlur() -> some View {
        #if os(iOS)
        if #available(iOS 26, *) { scrollEdgeEffectHidden(true, for: .top) } else { self }
        #else
        self
        #endif
    }
}
