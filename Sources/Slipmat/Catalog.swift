import Foundation

/// A picture of a song or an artist.
struct Artwork: Hashable, Sendable {
    /// Text, because making thousands of URLs takes time.
    let full: String
    let thumbnail: String
}

/// A song that a listener can ask for. Also an artist, or the words that the user typed: the request sheet shows all of
/// them.
struct Song: Identifiable, Hashable, Sendable {
    let id: String
    let target: RequestTarget
    var album = ""
    var seconds: Int?
    var artwork: Artwork?

    init(_ target: RequestTarget, album: String = "", seconds: Int? = nil, artwork: Artwork? = nil) {
        id = target.key
        self.target = target
        self.album = album
        self.seconds = seconds
        self.artwork = artwork
    }

    var title: String { target.title }

    /// The artist and the length.
    var detail: String {
        [target.isArtist ? "Any song by this artist" : target.credit, length ?? ""].filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    var length: String? {
        guard let seconds, seconds > 0 else { return nil }
        let rest = seconds % 60
        return "\(seconds / 60):\(rest < 10 ? "0" : "")\(rest)"
    }
}

/// An artist whose songs the user can browse.
struct SongArtist: Identifiable, Hashable, Sendable {
    /// The folded name.
    let id: String
    let name: String
    /// What a request for any song by the artist asks for.
    var target: RequestTarget
    var artwork: Artwork?
    var bio = ""
    var genres: [String] = []
    /// JSON, because thousands of artists have links and the user opens few of them.
    var links = ""
    /// The numbers of their songs in `Catalog.songs`.
    var songs: [Int] = []

    static func == (one: SongArtist, other: SongArtist) -> Bool { one.id == other.id && one.target == other.target }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var anySong: Song { Song(target, artwork: artwork) }

    var songCount: String { songs.count == 1 ? "1 song" : "\(songs.count) songs" }
}

/// Rows in alphabetical order, under their letters.
struct Alphabet: Sendable {
    enum Row: Sendable {
        case letter(String)
        /// The number of an item.
        case item(Int)
    }

    private(set) var rows: [Row] = []
    /// The rows of the letters. Empty if the list is too short to need them.
    private(set) var letters: [(letter: String, row: Int)] = []

    init() {}

    /// `keys` are the `alphabetical` texts of the items, in their order.
    init(items: [Int], keys: [String]) {
        guard items.count > 40 else {
            rows = items.map(Row.item)
            return
        }
        rows.reserveCapacity(items.count + 27)
        for item in items {
            let letter = Self.letter(of: keys[item])
            if letters.last?.letter != letter {
                letters.append((letter, rows.count))
                rows.append(.letter(letter))
            }
            rows.append(.item(item))
        }
    }

    static func letter(of key: String) -> String {
        guard let first = key.utf8.first, 97...122 ~= first else { return "#" }
        return String(UnicodeScalar(first - 32))
    }

    /// The order of `alphabetical` texts. Those without a letter from A to Z come last.
    static func sorted(_ keys: [String]) -> [Int] {
        keys.indices.map { (number: $0, isLast: letter(of: keys[$0]) == "#", key: keys[$0]) }
            .sorted { $0.isLast == $1.isLast ? $0.key < $1.key : $1.isLast }
            .map(\.number)
    }
}

/// The collection of an artist, ready to browse and to search.
final class Catalog: Sendable {
    /// From A to Z.
    let songs: [Song]
    /// From A to Z.
    let artists: [SongArtist]
    let songAlphabet: Alphabet
    let artistAlphabet: Alphabet
    /// The artists with a photo and the most songs.
    let topArtists: [SongArtist]
    /// The genres with enough songs, the largest first, each with a cover.
    let genres: [(genre: Genre, songCount: Int, artwork: Artwork?)]
    private let songGenres: [GenreSet]
    private let songKeys: [String]
    private let songIndex: TextIndex
    private let artistIndex: TextIndex
    /// The numbers of the songs by the keys of their targets. Without separate versions, a song also has the keys of
    /// its versions.
    private let numbers: [String: Int]

    init(_ versions: [SongVersion], artists people: [CatalogArtist], showsVersions: Bool) {
        let groups = Self.songs(of: versions, showsVersions: showsVersions)
        let folded = groups.songs.map { (title: $0.title.folded, credit: $0.target.credit.folded) }
        let unsortedKeys = groups.songs.indices.map { groups.songs[$0].title.alphabetical + "\u{1}" + folded[$0].credit }
        let order = Alphabet.sorted(unsortedKeys)
        var places = [Int](repeating: 0, count: order.count)
        for (place, number) in order.enumerated() { places[number] = place }

        var songs = order.map { groups.songs[$0] }
        let keys = order.map { unsortedKeys[$0] }
        var index = TextIndex()
        for number in order { index.append(folded[number].title, folded[number].credit) }

        // The artists of each song: those whom Slipmat knows, or else the credit as it is written.
        var byID: [String: CatalogArtist] = [:]
        var idByName: [String: String] = [:]
        for person in people {
            byID[person.id] = person
            idByName[person.name.lowercased()] = person.id
        }
        let credits = Set(songs.map { $0.target.credit.lowercased() })
        var found: [String: SongArtist] = [:]
        var genres = [GenreSet](repeating: [], count: songs.count)
        var genreOfName: [String: GenreSet] = [:]
        func genreSet(_ names: [String]) -> GenreSet {
            names.reduce(into: GenreSet()) { set, name in
                if genreOfName[name] == nil { genreOfName[name] = Genre.named(name) }
                set.formUnion(genreOfName[name]!)
            }
        }
        for number in songs.indices {
            let version = versions[groups.versions[order[number]]]
            let credit = songs[number].target.credit
            var known = version.artistIDs.compactMap { byID[$0] }
            if known.isEmpty, let id = idByName[credit.lowercased()], let person = byID[id] { known = [person] }
            for person in known {
                found[person.id, default: person.artist(isCredit: credits.contains(person.name.lowercased()))].songs
                    .append(number)
            }
            if known.isEmpty, !credit.isEmpty, !Self.noArtists.contains(credit.lowercased()) {
                let artist = SongArtist(id: credit.folded, name: credit, target: RequestTarget(kind: .artist, title: credit))
                found[artist.id, default: artist].songs.append(number)
            }
            if songs[number].artwork == nil { songs[number].artwork = known.lazy.compactMap(\.artwork).first }
            // The first genres of an artist are the main ones. The rest can be almost all that exist.
            genres[number] = genreSet(version.genres.isEmpty ? Array((known.first?.genres ?? []).prefix(3)) : version.genres)
        }
        let artistList = Array(found.values)
        let artistKeys = artistList.map { $0.name.alphabetical }
        let artistOrder = Alphabet.sorted(artistKeys)
        artists = artistOrder.map { artistList[$0] }
        var artistIndex = TextIndex()
        for artist in artists { artistIndex.append(artist.name.folded) }
        self.artistIndex = artistIndex
        artistAlphabet = Alphabet(items: Array(artists.indices), keys: artistOrder.map { artistKeys[$0] })
        topArtists = Array(artists.filter { $0.artwork != nil }.sorted { $0.songs.count > $1.songs.count }.prefix(20))

        self.genres = Self.shelf(of: genres, songs: songs)
        songGenres = genres
        songIndex = index
        songKeys = keys
        songAlphabet = Alphabet(items: Array(songs.indices), keys: keys)
        numbers = groups.numbers.mapValues { places[$0] }
        self.songs = songs
    }

    /// Credits that name no artist.
    private static let noArtists: Set = ["unknown artist", "unknown", "various artists", "various"]

    /// The songs, which version of each to read more from, and the numbers of the songs by key.
    private static func songs(
        of versions: [SongVersion], showsVersions: Bool
    ) -> (songs: [Song], versions: [Int], numbers: [String: Int]) {
        var songs: [Song] = []
        var sources: [Int] = []
        var numbers: [String: Int] = [:]
        for (source, version) in versions.enumerated() {
            let trackKey = "track:\(version.id)"
            guard !showsVersions, !version.songID.isEmpty else {
                numbers[trackKey] = songs.count
                sources.append(source)
                songs.append(Song(
                    RequestTarget(
                        kind: .track, id: version.id, title: version.title,
                        credit: version.credit.isEmpty ? version.songCredit : version.credit),
                    album: version.album, seconds: version.seconds, artwork: version.artwork))
                continue
            }
            let target = RequestTarget(
                kind: .song, id: version.songID, title: version.songTitle, credit: version.songCredit)
            if let number = numbers[target.key] {
                numbers[trackKey] = number
                songs[number].seconds = songs[number].seconds ?? version.seconds
                songs[number].artwork = songs[number].artwork ?? version.artwork
                if songs[number].album.isEmpty { songs[number].album = version.album }
            } else {
                numbers[target.key] = songs.count
                numbers[trackKey] = songs.count
                sources.append(source)
                songs.append(Song(target, album: version.album, seconds: version.seconds, artwork: version.artwork))
            }
        }
        return (songs, sources, numbers)
    }

    private static func shelf(
        of genres: [GenreSet], songs: [Song]
    ) -> [(genre: Genre, songCount: Int, artwork: Artwork?)] {
        var counts = [Int](repeating: 0, count: Genre.allCases.count)
        var covers = [Artwork?](repeating: nil, count: Genre.allCases.count)
        for (number, set) in genres.enumerated() where set.rawValue != 0 {
            for genre in Genre.allCases where set.contains(genre) {
                counts[genre.rawValue] += 1
                // Not the first songs of the alphabet, which are the same in many genres.
                if let artwork = songs[number].artwork, counts[genre.rawValue] <= 5 + genre.rawValue {
                    covers[genre.rawValue] = artwork
                }
            }
        }
        // One song with a genre says little about the collection.
        let shelf = Genre.allCases.filter { counts[$0.rawValue] >= 5 }.sorted { counts[$0.rawValue] > counts[$1.rawValue] }
        return shelf.count < 2 ? [] : shelf.map { ($0, counts[$0.rawValue], covers[$0.rawValue]) }
    }

    /// The song that a request asks for.
    func song(for target: RequestTarget) -> Song? {
        numbers[target.key].map { songs[$0] }
    }

    func artist(named name: String) -> SongArtist? {
        let id = name.folded
        return artistIndex.search(id).lazy.map { self.artists[$0] }.first { $0.name.folded == id }
    }

    func alphabet(of genre: Genre) -> Alphabet {
        Alphabet(items: songs.indices.filter { songGenres[$0].contains(genre) }, keys: songKeys)
    }

    /// Runs away from the main thread.
    @concurrent func search(_ query: String) async -> (artists: [SongArtist], songs: [Song]) {
        let text = query.folded.trimmingCharacters(in: .whitespaces)
        let names = artistIndex.search(text).map { artists[$0] }
        // Among artists that match equally well, the one with the most songs is the likely one.
        let starts = names.filter { $0.name.folded.hasPrefix(text) }.sorted { $0.songs.count > $1.songs.count }
        let others = names.filter { !$0.name.folded.hasPrefix(text) }.sorted { $0.songs.count > $1.songs.count }
        return (starts + others, songIndex.search(text).prefix(100).map { songs[$0] })
    }
}
