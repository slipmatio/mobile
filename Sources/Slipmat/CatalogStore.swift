import Foundation
import SkipFuse
import SkipSQLPlus

/// A file in the collection of an artist. Files with one `versionID` are the same version of a song.
struct SongVersion: Sendable {
    let id: String
    let versionID: String
    let name: String
    let seconds: Int?
    let bpm: Int?
    let songID: String
    let songTitle: String
    let songCredit: String
    let artistIDs: [String]
    let album: String
    let genres: [String]
    let artwork: Artwork?
    /// The picture of the song, which all its versions share.
    let songArtwork: Artwork?
}

/// An artist whom Slipmat knows.
struct CatalogArtist: Sendable {
    let id: String
    let name: String
    let artwork: Artwork?
    let bio: String
    let genres: [String]
    let links: String

    /// `isCredit` tells that a song has exactly this name as its credit. Only then Slipmat takes the name in a request.
    func artist(isCredit: Bool) -> SongArtist {
        SongArtist(
            id: id, name: name,
            target: RequestTarget(kind: isCredit ? .artist : .musicArtist, id: isCredit ? "" : id, title: name),
            artwork: artwork, bio: bio, genres: genres, links: links)
    }
}

/// The collections of artists on this device, so that the requests open at once and only changes are downloaded.
///
/// A database of its own, in the folder for what the system may delete, because the server has all of it.
final class CatalogStore: @unchecked Sendable {
    /// Only this queue uses `db`.
    private let queue = DispatchQueue(label: "io.slipmat.mobile.catalogs", qos: .userInitiated)
    private lazy var db = Self.open()
    static let folder = URL.cachesDirectory.appending(path: "catalogs")
    /// Between the values of a list in one column.
    private static let separator = "\u{1F}"

    private static func open() -> SQLContext {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let path = folder.appending(path: "catalogs.sqlite").path
            return try prepare(SQLContext(path: path, flags: [.create, .readWrite], configuration: .plus))
        } catch {
            Log.error("Could not open the collections: \(error)")
            try? FileManager.default.removeItem(at: folder)
            return try! prepare(SQLContext(configuration: .plus))
        }
    }

    private static func prepare(_ db: SQLContext) throws -> SQLContext {
        try db.exec(sql: "PRAGMA journal_mode = WAL")
        try db.exec(sql: "PRAGMA foreign_keys = ON")
        // A collection is read whole, but its rows are in no useful order. Without a mapped file, SQLite reads each page
        // on its own, which takes many seconds when Android does not have the file in memory.
        try db.exec(sql: "PRAGMA mmap_size = 268435456")
        try db.migrate(migrations: [
            // The first tables lacked fields that the last ones have, and a sync does not send songs that have not changed.
            { _ in },
            { _ in },
            { db in
                for table in ["versions", "artists", "catalogs"] { try db.exec(sql: "DROP TABLE IF EXISTS \(table)") }
                // `ids_digest` is what the server says about the songs of `version`. Both are empty until the first
                // download is complete.
                try db.exec(sql: """
                    CREATE TABLE catalogs (
                        artist_slug TEXT PRIMARY KEY, version TEXT NOT NULL DEFAULT '',
                        ids_digest TEXT NOT NULL DEFAULT '', used_at REAL NOT NULL DEFAULT 0
                    )
                    """)
                try db.exec(sql: """
                    CREATE TABLE versions (
                        artist_slug TEXT REFERENCES catalogs ON DELETE CASCADE, id TEXT, updated_at TEXT NOT NULL,
                        version_id TEXT NOT NULL, name TEXT NOT NULL, seconds INTEGER, bpm INTEGER, song_id TEXT NOT NULL,
                        song_title TEXT NOT NULL, song_credit TEXT NOT NULL, artist_ids TEXT NOT NULL,
                        album TEXT NOT NULL, genres TEXT NOT NULL, thumbnail_url TEXT, image_url TEXT, hero_url TEXT,
                        color TEXT, song_thumbnail_url TEXT, song_image_url TEXT, song_hero_url TEXT, song_color TEXT,
                        PRIMARY KEY (artist_slug, id)
                    )
                    """)
                try db.exec(sql: """
                    CREATE TABLE artists (
                        artist_slug TEXT REFERENCES catalogs ON DELETE CASCADE, id TEXT, updated_at TEXT NOT NULL,
                        name TEXT NOT NULL, bio TEXT NOT NULL, genres TEXT NOT NULL, links TEXT NOT NULL,
                        thumbnail_url TEXT, image_url TEXT, hero_url TEXT, color TEXT, PRIMARY KEY (artist_slug, id)
                    )
                    """)
            },
        ])
        return db
    }

    private func use<Value: Sendable>(_ action: @escaping @Sendable (SQLContext) throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                continuation.resume(with: Result { try db.transaction { try action(db) } })
            }
        }
    }

    // MARK: Read

    /// The collection as it was at the last download, or `nil` if there was none.
    func catalog(of artist: String) async throws -> (version: String, catalog: Catalog)? {
        let start = Date.now
        let saved = try await use { db -> (version: String, versions: [SongVersion], artists: [CatalogArtist])? in
            let version = try db.selectAll(
                sql: "SELECT version FROM catalogs WHERE artist_slug = ? AND version != ''", parameters: [.text(artist)])
            guard let version = version.first?[0].textValue else { return nil }
            try db.exec(
                sql: "UPDATE catalogs SET used_at = ? WHERE artist_slug = ?",
                parameters: [.real(Date.now.timeIntervalSinceReferenceDate), .text(artist)])
            return try (version, Self.versions(of: artist, db), Self.artists(of: artist, db))
        }
        guard let saved else { return nil }
        let read = Date.now
        let catalog = await Self.build(saved.versions, saved.artists)
        Log.info("Collection of \(artist): \(catalog.songs.count) songs, read in \(Int(read.timeIntervalSince(start) * 1000)) ms, built in \(Int(-read.timeIntervalSinceNow * 1000)) ms")
        return (saved.version, catalog)
    }

    @concurrent private static func build(_ versions: [SongVersion], _ artists: [CatalogArtist]) async -> Catalog {
        Catalog(versions, artists: artists)
    }

    private static func versions(of artist: String, _ db: SQLContext) throws -> [SongVersion] {
        try rows(
            """
            SELECT id, version_id, name, seconds, bpm, song_id, song_title, song_credit, artist_ids, album, genres,
            thumbnail_url, image_url, hero_url, color, song_thumbnail_url, song_image_url, song_hero_url, song_color
            FROM versions WHERE artist_slug = ?
            """, artist, db
        ) { row in
            let seconds = Int(row.long(at: 3))
            let bpm = Int(row.long(at: 4))
            let picture = artwork(row, at: 11)
            return SongVersion(
                id: row.text(at: 0)!, versionID: row.text(at: 1)!, name: row.text(at: 2)!,
                seconds: seconds == 0 ? nil : seconds, bpm: bpm == 0 ? nil : bpm,
                songID: row.text(at: 5)!, songTitle: row.text(at: 6)!, songCredit: row.text(at: 7)!,
                artistIDs: list(row.text(at: 8)!), album: row.text(at: 9)!, genres: list(row.text(at: 10)!),
                // Slipmat leaves out a picture that is the same.
                artwork: picture, songArtwork: artwork(row, at: 15) ?? picture)
        }
    }

    private static func artists(of artist: String, _ db: SQLContext) throws -> [CatalogArtist] {
        try rows(
            """
            SELECT id, name, bio, genres, links, thumbnail_url, image_url, hero_url, color
            FROM artists WHERE artist_slug = ?
            """, artist, db
        ) { row in
            CatalogArtist(
                id: row.text(at: 0)!, name: row.text(at: 1)!, artwork: artwork(row, at: 5), bio: row.text(at: 2)!,
                genres: list(row.text(at: 3)!), links: row.text(at: 4)!)
        }
    }

    /// Reads the columns directly. `selectAll` makes an array of values for each row, which is slow for thousands.
    private static func rows<Row>(
        _ sql: String, _ artist: String, _ db: SQLContext, _ row: (SQLStatement) -> Row
    ) throws -> [Row] {
        let statement = try db.prepare(sql: sql)
        defer { try? statement.close() }
        try statement.bind(parameters: [.text(artist)])
        var rows: [Row] = []
        while try statement.next() { rows.append(row(statement)) }
        return rows
    }

    private static func list(_ text: String) -> [String] {
        text.isEmpty ? [] : text.components(separatedBy: separator)
    }

    /// The four columns of a picture, from `column` on.
    private static func artwork(_ row: SQLStatement, at column: Int32) -> Artwork? {
        guard let thumbnail = row.text(at: column) else { return nil }
        return Artwork(
            thumbnailUrl: thumbnail, imageUrl: row.text(at: column + 1), heroUrl: row.text(at: column + 2),
            color: row.text(at: column + 3))
    }

    fileprivate static func columns(_ artwork: Artwork?) -> [SQLValue] {
        [
            SQLValue(artwork?.thumbnailUrl), SQLValue(artwork?.imageUrl), SQLValue(artwork?.heroUrl),
            SQLValue(artwork?.color),
        ]
    }

    // MARK: Download

    /// Brings the copy of a collection to the newest version. An interrupted download goes on where it stopped.
    ///
    /// The copy belongs to the artist and not to the event, so that the next event downloads only what has changed.
    @concurrent func update(_ artist: String, for session: RequestSession, _ api: API) async throws {
        let start = Date.now
        let path = "requests/\(session.id)/collection/"
        try await use { db in
            // Collections that the user has not opened for a month.
            try db.exec(
                sql: "DELETE FROM catalogs WHERE artist_slug != ? AND used_at < ?",
                parameters: [.text(artist), .real(Date.now.timeIntervalSinceReferenceDate - 30 * 86400)])
            try db.exec(sql: "INSERT OR IGNORE INTO catalogs (artist_slug) VALUES (?)", parameters: [.text(artist)])
        }

        let digest = try await downloadChanges(CatalogTrackRow.self, path, of: artist, api)
        let known = try await use { db in
            try db.selectAll(sql: "SELECT ids_digest FROM catalogs WHERE artist_slug = ?", parameters: [.text(artist)])
                .first?[0].textValue
        }
        // A song can join a collection or leave it without a change of its own.
        if digest != known {
            struct Reply: Decodable {
                let ids: [String]
            }
            let reply: Reply = try await API.decode(api.get("\(path)track-ids/"))
            try await keep(CatalogTrackRow.self, reply.ids, removesOthers: true, path, of: artist, api)
        }
        _ = try await downloadChanges(CatalogArtistRow.self, path, of: artist, api)
        let credited = try await use { db in
            let lists = try db.selectAll(
                sql: "SELECT DISTINCT artist_ids FROM versions WHERE artist_slug = ?", parameters: [.text(artist)])
            return Array(Set(lists.flatMap { Self.list($0[0].textValue ?? "") }))
        }
        try await keep(CatalogArtistRow.self, credited, removesOthers: false, path, of: artist, api)
        try await use { db in
            try db.exec(
                sql: "UPDATE catalogs SET version = ?, ids_digest = ? WHERE artist_slug = ?",
                parameters: [.text(session.catalogVersion), .text(digest ?? ""), .text(artist)])
        }
        Log.info("Updated the collection of \(artist) in \(Int(-start.timeIntervalSinceNow * 1000)) ms")
    }

    /// Downloads the rows that are newer than the ones on the device, and returns the digest of all IDs.
    private func downloadChanges<Row: CatalogRow>(
        _: Row.Type, _ path: String, of artist: String, _ api: API
    ) async throws -> String? {
        let latest = try await use { db in
            try db.selectAll(
                sql: "SELECT max(updated_at) FROM \(Row.table) WHERE artist_slug = ?", parameters: [.text(artist)]
            ).first?[0].textValue
        }
        var query = [URLQueryItem(name: "limit", value: "10000")]
        if let latest, let date = API.date(latest) {
            // Rows of the same moment can be missing after an interrupted download.
            let since = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date.addingTimeInterval(-0.002))
            query.append(URLQueryItem(name: "since", value: since))
        }
        var digest: String?
        var cursor: String?
        repeat {
            let next = cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? []
            let page: CatalogPage<Row> = try await API.decode(api.get(path + Row.path, items: query + next))
            digest = digest ?? page.idsDigest
            cursor = page.nextCursor
            try await save(page.items, of: artist)
        } while cursor != nil
        return digest
    }

    /// Downloads the rows of `ids` that are not on the device, and can remove those that are not in `ids`.
    private func keep<Row: CatalogRow>(
        _: Row.Type, _ ids: [String], removesOthers: Bool, _ path: String, of artist: String, _ api: API
    ) async throws {
        let missing = try await use { db in
            let saved = try Set(db.selectAll(
                sql: "SELECT id FROM \(Row.table) WHERE artist_slug = ?", parameters: [.text(artist)]
            ).compactMap { $0[0].textValue })
            if removesOthers {
                for id in saved.subtracting(ids) {
                    try db.exec(
                        sql: "DELETE FROM \(Row.table) WHERE artist_slug = ? AND id = ?",
                        parameters: [.text(artist), .text(id)])
                }
            }
            return ids.filter { !saved.contains($0) }
        }
        // Longer lists would make the URL too long.
        for start in stride(from: 0, to: missing.count, by: 200) {
            let query = missing[start..<min(start + 200, missing.count)].map { URLQueryItem(name: "ids", value: $0) }
            let page: CatalogPage<Row> = try await API.decode(
                api.get(path + Row.path, items: [URLQueryItem(name: "limit", value: "10000")] + query))
            try await save(page.items, of: artist)
        }
    }

    private func save<Row: CatalogRow>(_ rows: [Row], of artist: String) async throws {
        guard !rows.isEmpty else { return }
        try await use { db in
            let places = Array(repeating: "?", count: rows[0].values.count + 1).joined(separator: ", ")
            let statement = try db.prepare(sql: "INSERT OR REPLACE INTO \(Row.table) VALUES (\(places))")
            defer { try? statement.close() }
            for row in rows { try statement.update(parameters: [.text(artist)] + row.values) }
        }
    }

    fileprivate static func text(_ list: [String]?) -> SQLValue {
        .text((list ?? []).joined(separator: separator))
    }
}

private struct CatalogPage<Row: CatalogRow>: Decodable {
    let items: [Row]
    let nextCursor: String?
    let idsDigest: String?
}

private protocol CatalogRow: Decodable, Sendable {
    static var table: String { get }
    static var path: String { get }
    /// In the order of the columns, without the first one.
    var values: [SQLValue] { get }
}

private struct CatalogTrackRow: CatalogRow {
    struct Song: Decodable {
        let id: String
        let title: String
        let credit: String
        let artistIds: [String]
        let recording: Pictured<Recording>
    }

    struct Recording: Decodable {
        let id: String
        let name: String?
        let durationSeconds: Int?
        let album: String?
        let genres: [String]?
    }

    let id: String
    let bpm: Double?
    let updatedAt: String
    let song: Pictured<Song>

    static let table = "versions"
    static let path = "tracks/"

    var values: [SQLValue] {
        let recording = song.recording
        return [
            .text(id), .text(updatedAt), .text(recording.id), .text(recording.name ?? ""),
            SQLValue(recording.durationSeconds), SQLValue(bpm.map { Int($0.rounded()) }), .text(song.id), .text(song.title),
            .text(song.credit), CatalogStore.text(song.artistIds), .text(recording.album ?? ""),
            CatalogStore.text(recording.genres),
        ] + CatalogStore.columns(recording.artwork) + CatalogStore.columns(song.artwork)
    }
}

private struct CatalogArtistRow: CatalogRow {
    struct Link: Codable {
        let kind: String
        let url: String
    }

    let id: String
    let name: String
    let thumbnailUrl: String?
    let imageUrl: String?
    let heroUrl: String?
    let color: String?
    let bio: String?
    let genres: [String]?
    let links: [Link]
    let updatedAt: String

    static let table = "artists"
    static let path = "artists/"

    var values: [SQLValue] {
        let links = (try? JSONEncoder().encode(links)).map { String(decoding: $0, as: UTF8.self) }
        let artwork = Artwork(thumbnailUrl: thumbnailUrl, imageUrl: imageUrl, heroUrl: heroUrl, color: color)
        return [
            .text(id), .text(updatedAt), .text(name), .text(bio ?? ""), CatalogStore.text(genres), .text(links ?? ""),
        ] + CatalogStore.columns(artwork.ifAny)
    }
}
