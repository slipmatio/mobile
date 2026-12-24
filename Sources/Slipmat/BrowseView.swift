import SwiftUI

/// The first screen of the requests: the search, shelves, and all songs of the artist.
struct BrowseView: View {
    @Environment(RequestRoom.self) private var room
    @State private var search = ""

    var body: some View {
        // The start page stays below the results, so that it keeps its place.
        ZStack {
            if let catalog = room.catalog, !catalog.songs.isEmpty {
                StartPage(catalog: catalog)
            } else {
                EmptyCatalog()
            }
            if !query.isEmpty {
                SearchResults(query: query)
                    .background(Theme.background)
            }
        }
        .closesKeyboardOnTap()
        .requestScreen()
        .navigationTitle("Requests")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { CloseButton() }
        }
        .searchable(text: $search, placement: .alwaysVisible, prompt: "Songs and artists")
        .autocorrectionDisabled()
    }

    private var query: String { search.trimmingCharacters(in: .whitespaces) }
}

private enum Shelf: String {
    case event, wanted, artists, genres, heading
}

struct StartPage: View {
    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    let catalog: Catalog
    /// The shelves on screen. The index of the songs would cover them.
    @State private var visible: Set<String> = [Shelf.event.rawValue]

    var body: some View {
        AlphabetList(
            alphabet: catalog.songAlphabet, hidesIndex: !visible.isEmpty, artwork: { catalog.songs[$0].artwork }
        ) {
            ForEach(shelves, id: \.rawValue) { shelf in
                VStack(alignment: .leading, spacing: 0) { view(of: shelf) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onAppear { if shelf != .heading { visible.insert(shelf.rawValue) } }
                    .onDisappear { visible.remove(shelf.rawValue) }
                    .requestRow(leading: 0, trailing: 0)
            }
        } item: { number in
            SongRow(song: catalog.songs[number])
        }
    }

    private var shelves: [Shelf] {
        var shelves = [Shelf.event]
        if !wanted.isEmpty { shelves.append(.wanted) }
        if catalog.topArtists.count > 2 { shelves.append(.artists) }
        if !catalog.genres.isEmpty { shelves.append(.genres) }
        return shelves + [.heading]
    }

    private var wanted: [SongRequest] {
        Array(room.requests.filter { $0.isOpen && $0.votes > 0 }.sorted { $0.votes > $1.votes }.prefix(12))
    }

    @ViewBuilder private func view(of shelf: Shelf) -> some View {
        switch shelf {
        case .event:
            EventCaption()
        case .wanted:
            ShelfTitle("Most wanted now")
            shelfRow {
                ForEach(wanted) { WantedCard(request: $0) }
            }
        case .artists:
            ShelfTitle("Artists") { navigation.open(.artists) }
            shelfRow {
                ForEach(catalog.topArtists) { ArtistCard(artist: $0) }
            }
        case .genres:
            ShelfTitle("Genres")
            shelfRow {
                ForEach(catalog.genres, id: \.genre) { item in
                    GenreCard(genre: item.genre, artwork: item.artwork)
                }
            }
        case .heading:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("All songs")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text(catalog.songs.count.formatted())
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.top, 28)
            .padding(.bottom, 6)
        }
    }

    private func shelfRow(@ViewBuilder _ cards: () -> some View) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) { cards() }
                .padding(.horizontal, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ShelfTitle: View {
    private let title: String
    private let showAll: (() -> Void)?

    init(_ title: String, showAll: (() -> Void)? = nil) {
        self.title = title
        self.showAll = showAll
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let showAll {
                Button("Show all", action: showAll)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.link)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 26)
        .padding(.bottom, 12)
    }
}

/// The event that the requests are for, and how many of them the user has left.
struct EventCaption: View {
    @Environment(RequestRoom.self) private var room

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                EventArtwork(url: room.event.photo, width: 76, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(room.event.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text([room.event.artist.name, left].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                }
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if room.canShoutout { ShoutoutButton() }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var left: String? {
        guard room.session.takesSongs, let left = room.requestsLeft, left > 0 else { return nil }
        return left == 1 ? "1 request left" : "\(left) requests left"
    }
}

/// Opens the sheet for a shout-out without a song.
struct ShoutoutButton: View {
    @Environment(RequestNavigation.self) private var navigation

    var body: some View {
        Button {
            navigation.isShoutingOut = true
        } label: {
            HStack(spacing: 9) {
                Symbol("megaphone.fill", size: 15)
                    .foregroundStyle(Theme.warning)
                Text("Send a shout-out")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .eventButton(isWide: true, color: .white.opacity(0.11), minHeight: 46)
        }
        .buttonStyle(.plain)
    }
}

struct WantedCard: View {
    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    let request: SongRequest
    private static let side: CGFloat = 148

    var body: some View {
        let song = room.song(of: request)
        Button {
            navigation.open(song)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                SongCover(song, size: .card, side: Self.side)
                SongText(title: song.title, detail: song.target.isArtist ? "Any song" : song.target.credit)
            }
            .frame(width: Self.side)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if room.isOwn(request) {
                HStack(spacing: 4) {
                    Symbol("arrow.up", size: 11)
                    Text("\(request.votes)")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Color.black.opacity(0.6))
                .clipShape(Capsule())
                .padding(7)
            } else {
                VoteButton(request: request)
                    .background { Capsule().fill(Color.black.opacity(0.6)).frame(height: 32) }
                    .padding(.trailing, 6)
            }
        }
    }
}

struct ArtistCard: View {
    @Environment(RequestNavigation.self) private var navigation
    let artist: SongArtist
    private static let side: CGFloat = 116

    var body: some View {
        Button {
            navigation.open(.artist(artist))
        } label: {
            VStack(spacing: 8) {
                SongCover(artist, size: .card, side: Self.side)
                VStack(spacing: 1) {
                    Text(artist.name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                    Text(artist.songCount)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
            }
            .frame(width: Self.side)
        }
        .buttonStyle(.plain)
    }
}

struct GenreCard: View {
    @Environment(RequestNavigation.self) private var navigation
    let genre: Genre
    let artwork: Artwork?

    var body: some View {
        Button {
            navigation.open(.genre(genre))
        } label: {
            ZStack(alignment: .topLeading) {
                genre.color
                LinearGradient(colors: [.white.opacity(0.1), .black.opacity(0.28)], startPoint: .top, endPoint: .bottom)
                if let artwork {
                    SongCover(artwork: artwork, key: genre.name, size: .row, side: 66)
                        .rotationEffect(.degrees(22))
                        .offset(x: 104, y: 42)
                        .allowsHitTesting(false)
                }
                Text(genre.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(12)
            }
            .frame(width: 156, height: 96, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(genre.name))
    }
}

/// While the collection loads, or if there is none.
struct EmptyCatalog: View {
    @Environment(RequestRoom.self) private var room
    @State private var isDim = false

    var body: some View {
        if room.catalog != nil {
            VStack(spacing: 24) {
                message(
                    "music.note", "No songs to browse",
                    "Search for any song that you want to hear, and \(room.event.artist.name) will look for it.")
                    .fixedSize(horizontal: false, vertical: true)
                if room.canShoutout { ShoutoutButton().padding(.horizontal, 40) }
            }
            .frame(maxHeight: .infinity)
        } else if let problem = room.catalogProblem {
            VStack(spacing: 18) {
                message("exclamationmark.circle.fill", "Could not get the songs", problem)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await room.loadCatalog() }
                } label: {
                    Text("Try again")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .frame(height: 44)
                        .background(Theme.accent)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        } else {
            skeleton
        }
    }

    private func message(_ symbol: String, _ title: String, _ detail: String) -> some View {
        RequestMessage(symbol: symbol, title: title, detail: detail)
    }

    /// The shape of the page that is on its way.
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 0) {
            EventCaption()
            Text("Getting the songs of \(room.event.artist.name)…")
                .font(.system(size: 15))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.top, 26)
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    ForEach(0..<3, id: \.self) { _ in block(width: 148, height: 148, radius: 10) }
                }
                .frame(width: 100, alignment: .leading)
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: 12) {
                        block(width: 48, height: 48, radius: 6)
                        VStack(alignment: .leading, spacing: 8) {
                            block(width: 200 - CGFloat(row * 37 % 80), height: 12, radius: 6)
                            block(width: 130 - CGFloat(row * 23 % 50), height: 10, radius: 5)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .opacity(isDim ? 0.45 : 1)
            .animation(.easeInOut(duration: 0.9).repeatForever(), value: isDim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .onAppear { isDim = true }
    }

    private func block(width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(Theme.panel)
            .frame(width: width, height: height)
    }
}

/// Fills a screen that has nothing else to show.
struct RequestMessage: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Symbol(symbol, size: 30)
                .foregroundStyle(Theme.link)
                .frame(width: 76, height: 76)
                .background(Theme.panel)
                .clipShape(Circle())
                .padding(.bottom, 8)
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 15))
                .foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct GenrePage: View {
    @Environment(RequestRoom.self) private var room
    let genre: Genre
    /// Together, because the numbers are only correct for the collection that they come from.
    @State private var songs: (catalog: Catalog, alphabet: Alphabet)?

    var body: some View {
        ZStack {
            if let songs {
                AlphabetList(alphabet: songs.alphabet, artwork: { songs.catalog.songs[$0].artwork }) {
                    EmptyView()
                } item: { number in
                    SongRow(song: songs.catalog.songs[number])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .requestScreen()
        .navigationTitle(genre.name)
        .onChange(of: room.catalog.map { ObjectIdentifier($0) }, initial: true) {
            songs = room.catalog.map { ($0, $0.alphabet(of: genre)) }
        }
    }
}

struct ArtistsPage: View {
    @Environment(RequestRoom.self) private var room

    var body: some View {
        ZStack {
            if let catalog = room.catalog {
                AlphabetList(alphabet: catalog.artistAlphabet, artwork: { catalog.artists[$0].artwork }) {
                    EmptyView()
                } item: { number in
                    ArtistRow(artist: catalog.artists[number])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .requestScreen()
        .navigationTitle("Artists")
    }
}
