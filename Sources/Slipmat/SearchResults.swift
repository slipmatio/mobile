import SwiftUI

/// What the search finds: first on this device, then on Spotify. The last row takes the words as they are.
struct SearchResults: View {
    private enum Row: Identifiable {
        case artist(SongArtist)
        case allArtists(Int)
        case song(Song)
        case heading(String)
        case waiting
        case typed(Song)

        var id: String {
            switch self {
            case .artist(let artist): "artist/\(artist.id)"
            case .allArtists: "allArtists"
            case .song(let song): "song/\(song.id)"
            case .heading: "heading"
            case .waiting: "waiting"
            case .typed: "typed"
            }
        }

        var artwork: Artwork? {
            switch self {
            case .artist(let artist): artist.artwork
            case .song(let song): song.artwork
            case .allArtists, .heading, .waiting, .typed: nil
            }
        }
    }

    @Environment(RequestRoom.self) private var room
    let query: String
    @State private var artists: [SongArtist] = []
    @State private var songs: [Song] = []
    @State private var spotify: [Song] = []
    @State private var isAskingSpotify = false
    @State private var showsAllArtists = false
    /// The query of the results from this device.
    @State private var found: String?

    var body: some View {
        list(of: rows)
        .task(id: query) {
            ArtworkPrefetch.drop()
            guard let results = await room.catalog?.search(query), !Task.isCancelled else {
                if room.catalog == nil { found = query }
                return
            }
            (artists, songs) = results
            // This also runs when the user comes back from an artist.
            if found != query { showsAllArtists = false }
            found = query
        }
        .task(id: query) { await searchSpotify() }
    }

    // The list keeps the first visible row in place, and better results can come in above it. So it goes to its start for
    // each new query.
    #if os(iOS)
    private func list(of rows: [Row]) -> some View {
        SongTable(
            id: rows.map(\.id), count: rows.count,
            row: { number in
                switch rows[number] {
                case .song(let song): .song(song)
                case .artist(let artist): .artist(artist)
                case let row:
                    .view(
                        id: row.id,
                        AnyView(
                            view(of: row)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 16)
                                .padding(.trailing, 12)))
                }
            },
            startTrigger: found)
            .ignoresSafeArea()
    }
    #else
    private func list(of rows: [Row]) -> some View {
        ScrollViewReader { proxy in
            List {
                ForEach(rows) { row in
                    ZStack(alignment: .leading) { view(of: row) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .prefetchesCovers(after: row, in: rows, artwork: \.artwork)
                        .requestRow(trailing: 12)
                }
            }
            .requestList()
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: found) {
                if let best = rows.first { proxy.scrollTo(best.id, anchor: .top) }
            }
        }
    }
    #endif

    private var rows: [Row] {
        let shown = showsAllArtists ? artists : Array(artists.prefix(3))
        var rows = shown.map(Row.artist)
        if artists.count > shown.count { rows.append(.allArtists(artists.count)) }
        rows += songs.map(Row.song)
        let more = newFromSpotify
        if !more.isEmpty { rows += [.heading("More on Spotify")] + more.map(Row.song) }
        // Before the first results, the rows below would be alone on the screen for a moment.
        guard found != nil else { return rows }
        if more.isEmpty, isAskingSpotify { rows.append(.waiting) }
        rows.append(.typed(Song(RequestTarget(kind: .freeform, title: query))))
        return rows
    }

    /// Without what the artist has. Spotify can find two artists of one name, and the ID of an artist is the name.
    private var newFromSpotify: [Song] {
        var known = Set(songs.flatMap { song in
            [Self.key(song)] + song.versions.map { Self.key(song, version: $0.name) }
        })
        var names = Set(artists.map(\.name.folded))
        return spotify.filter {
            $0.target.isArtist ? names.insert($0.title.folded).inserted : known.insert(Self.key($0)).inserted
        }
    }

    /// Spotify writes "Sandstorm - JS16 Remix" and "A, B" where the artist can have "Sandstorm (JS16 Remix)" and "A & B".
    private static func key(_ song: Song, version: String = "") -> String {
        [song.target.credit, song.title + version].map { $0.folded.filter { $0.isLetter || $0.isNumber } }
            .joined(separator: "\u{1}")
    }

    @ViewBuilder private func view(of row: Row) -> some View {
        switch row {
        case .artist(let artist):
            ArtistRow(artist: artist)
        case .allArtists(let count):
            Button {
                showsAllArtists = true
            } label: {
                Text("Show all \(count) artists")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.link)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    #if !os(Android)
                    .contentShape(Rectangle())
                    #endif
            }
            .buttonStyle(.plain)
        case .song(let song):
            SongRow(song: song)
        case .heading(let title):
            HStack(spacing: 8) {
                MusicService.spotify.logo(size: 18)
                    .foregroundStyle(Color(hex: 0x1ED760))
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.top, 20)
            .padding(.bottom, 6)
        case .waiting:
            HStack(spacing: 12) {
                ProgressView()
                Text("Searching Spotify…")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.muted)
            }
            .frame(minHeight: 56)
        case .typed(let song):
            TypedRow(song: song)
                .padding(.vertical, 8)
        }
    }

    private func searchSpotify() async {
        guard room.session.allowSpotifySearch, query.count > 1 else {
            spotify = []
            isAskingSpotify = false
            return
        }
        isAskingSpotify = true
        // Not for each letter.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        do {
            let results = try await room.searchSpotify(query)
            guard !Task.isCancelled else { return }
            // Spotify also finds artists with other names.
            let text = query.folded
            let artists = results.artists.filter {
                $0.title.folded.contains(text) || " \(text) ".contains(" \($0.title.folded) ")
            }
            spotify = Array(artists.prefix(2)) + results.songs.prefix(10)
        } catch {
            // The rest of the results is still good, and the user can always send the words.
            guard !Task.isCancelled else { return }
            Log.error("Could not search Spotify: \(error)")
            spotify = []
        }
        isAskingSpotify = false
    }
}

struct TypedRow: View {
    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    let song: Song

    var body: some View {
        HStack(spacing: 4) {
            Button {
                navigation.open(song)
            } label: {
                HStack(spacing: 12) {
                    Symbol("pencil", size: 18)
                        .foregroundStyle(Theme.link)
                        .frame(width: 48, height: 48)
                        .background(Theme.link.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Request “\(song.title)” as typed")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text("\(room.event.artist.name) will look for it")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(.plain)
            SongStateButton(song: song)
        }
        .songRowHeight()
    }
}
