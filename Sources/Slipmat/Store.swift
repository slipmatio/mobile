import Foundation
import SkipSQLPlus

/// What the database has of a chat, without its messages.
struct ChatRecord: Equatable {
    let slug: String
    let personPID: String?
    var name = ""
    var photoURL: URL?
    var artist: ChatArtist?
    var alerts = ChatAlerts()
    var draft = ""
    var draftReply: ChatMessage.Quote?
    var draftAudio: ChatMessage.Audio?
    var hasHistory = false
    var gapID: String?
    var readState: ReadState?
}

/// The account and its chats in an SQLite database, so that the app opens at once and without a connection. The server
/// has all of it too, except the drafts and the messages that are not sent.
final class Store: @unchecked Sendable {
    /// Only this queue uses `db`. It also keeps the writes in order.
    private let queue = DispatchQueue(label: "io.slipmat.mobile.store")
    private lazy var db = Self.open()

    private static let schema = [
        "CREATE TABLE account (pid TEXT PRIMARY KEY, username TEXT NOT NULL, photo_url TEXT)",
        """
        CREATE TABLE chats (
            slug TEXT PRIMARY KEY, person_pid TEXT, name TEXT NOT NULL DEFAULT '', photo_url TEXT,
            is_muted INTEGER NOT NULL DEFAULT 0, draft TEXT NOT NULL DEFAULT '',
            has_history INTEGER NOT NULL DEFAULT 0, gap_id TEXT,
            membership_id TEXT, read_at REAL, unread_count INTEGER, mention_count INTEGER, first_unread_id TEXT
        )
        """,
        "CREATE TABLE pins (position INTEGER PRIMARY KEY, slug TEXT NOT NULL)",
        """
        CREATE TABLE messages (
            id TEXT PRIMARY KEY, slug TEXT NOT NULL REFERENCES chats ON DELETE CASCADE,
            type TEXT, pid TEXT NOT NULL, nick TEXT NOT NULL, content TEXT NOT NULL,
            created_at REAL NOT NULL, last_modified_at REAL, event_type TEXT,
            photo_url TEXT, photo_width INTEGER, photo_height INTEGER,
            post_kind TEXT, post_title TEXT, post_lang TEXT, post_lines INTEGER, failure TEXT
        )
        """,
        "CREATE INDEX messages_in_order ON messages (slug, created_at, id)",
        """
        CREATE TABLE mentions (
            message_id TEXT REFERENCES messages ON DELETE CASCADE, pid TEXT, PRIMARY KEY (message_id, pid)
        ) WITHOUT ROWID
        """,
        """
        CREATE TABLE reactions (
            message_id TEXT REFERENCES messages ON DELETE CASCADE, pid TEXT, reaction TEXT NOT NULL,
            PRIMARY KEY (message_id, pid)
        ) WITHOUT ROWID
        """,
        """
        CREATE TABLE cards (
            message_id TEXT REFERENCES messages ON DELETE CASCADE, position INTEGER,
            style TEXT NOT NULL, title TEXT NOT NULL, detail TEXT NOT NULL, site TEXT, image TEXT, url TEXT,
            PRIMARY KEY (message_id, position)
        ) WITHOUT ROWID
        """,
        """
        CREATE TABLE card_links (
            message_id TEXT, card INTEGER, position INTEGER, service TEXT, kind TEXT, url TEXT NOT NULL,
            PRIMARY KEY (message_id, card, position),
            FOREIGN KEY (message_id, card) REFERENCES cards ON DELETE CASCADE
        ) WITHOUT ROWID
        """,
    ]

    private static func open() -> SQLContext {
        let files = FileManager.default
        // SQLite keeps more files beside the database. They must go together, or they damage the next one.
        let folder = try! files.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appending(path: "store")
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            let path = folder.appending(path: "slipmat.sqlite").path
            return try prepare(SQLContext(path: path, flags: [.create, .readWrite], configuration: .plus))
        } catch {
            // The next start makes a new database.
            Log.error("Could not open the database: \(error)")
            try? files.removeItem(at: folder)
            return try! prepare(SQLContext(configuration: .plus))
        }
    }

    private static func prepare(_ db: SQLContext) throws -> SQLContext {
        try db.exec(sql: "PRAGMA journal_mode = WAL")
        try db.exec(sql: "PRAGMA foreign_keys = ON")
        try db.migrate(migrations: [
            { db in for table in schema { try db.exec(sql: table) } },
            { db in
                try db.exec(sql: "ALTER TABLE cards ADD COLUMN note TEXT NOT NULL DEFAULT ''")
                try db.exec(sql: "ALTER TABLE messages ADD COLUMN photo_thumbnail_url TEXT")
            },
            { db in
                try db.exec(sql: "ALTER TABLE messages ADD COLUMN photo_file TEXT")
                try db.exec(sql: """
                    CREATE TABLE draft_photos (
                        slug TEXT REFERENCES chats ON DELETE CASCADE, position INTEGER, file TEXT NOT NULL,
                        width INTEGER, height INTEGER, PRIMARY KEY (slug, position)
                    ) WITHOUT ROWID
                    """)
            },
            { db in
                try db.exec(sql: "ALTER TABLE messages ADD COLUMN as_artist INTEGER NOT NULL DEFAULT 0")
                try db.exec(sql: "ALTER TABLE chats ADD COLUMN artist_slug TEXT")
                try db.exec(sql: "ALTER TABLE chats ADD COLUMN artist_name TEXT")
                try db.exec(sql: "CREATE TABLE memberships (artist_slug TEXT PRIMARY KEY, post_as_artist INTEGER NOT NULL)")
                try db.exec(sql: "CREATE TABLE own_names (pid TEXT, artist_slug TEXT, PRIMARY KEY (pid, artist_slug))")
            },
            { db in try db.exec(sql: "ALTER TABLE memberships ADD COLUMN manage_events INTEGER NOT NULL DEFAULT 0") },
            { db in
                // The value was correct only for messages that are not sent.
                try db.exec(sql: "ALTER TABLE messages RENAME COLUMN as_artist TO old_as_artist")
                try db.exec(sql: "ALTER TABLE messages ADD COLUMN as_artist INTEGER")
                try db.exec(sql: "UPDATE messages SET as_artist = old_as_artist WHERE failure IS NOT NULL")
                try db.exec(sql: "ALTER TABLE messages DROP COLUMN old_as_artist")
            },
            // JSON, because only the app reads it, and always as a whole.
            { db in try db.exec(sql: "ALTER TABLE messages ADD COLUMN details TEXT") },
            { db in
                try db.exec(sql: "ALTER TABLE messages ADD COLUMN audio TEXT")
                try db.exec(sql: "ALTER TABLE chats ADD COLUMN draft_audio TEXT")
            },
            { db in
                try db.exec(sql: "ALTER TABLE cards ADD COLUMN artwork TEXT")
                // The old cards have one picture, for all sizes, until the history loads again.
                try db.exec(sql: """
                    UPDATE cards SET artwork = json_object('thumbnailUrl', image, 'imageUrl', image), image = NULL
                    WHERE style = 'music' AND image IS NOT NULL
                    """)
            },
            { db in
                try db.exec(sql: "ALTER TABLE chats ADD COLUMN alerts TEXT")
                try db.exec(
                    sql: "UPDATE chats SET alerts = ? WHERE is_muted = 1",
                    parameters: [try SQLValue(json: ChatAlerts(isMuted: true))])
                try db.exec(sql: "ALTER TABLE chats DROP COLUMN is_muted")
            },
            { db in try db.exec(sql: "ALTER TABLE account ADD COLUMN settings TEXT") },
            { db in try db.exec(sql: "ALTER TABLE cards ADD COLUMN duration_seconds INTEGER") },
            { db in
                try db.exec(sql: "ALTER TABLE messages ADD COLUMN reply_to TEXT")
                try db.exec(sql: "ALTER TABLE chats ADD COLUMN draft_reply TEXT")
            },
        ])
        return db
    }

    private func write(_ change: @escaping @Sendable (SQLContext) throws -> Void) {
        queue.async { [self] in
            do {
                try db.transaction { try change(db) }
            } catch {
                Log.error("Could not save to the database: \(error)")
            }
        }
    }

    private func read<Value: Sendable>(_ query: @escaping @Sendable (SQLContext) throws -> Value) async -> Value? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                do {
                    try continuation.resume(returning: query(db))
                } catch {
                    Log.error("Could not read the database: \(error)")
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

// MARK: Account

extension Store {
    func account() async -> Account? {
        await read { db in
            let memberships = try db.selectAll(
                sql: "SELECT artist_slug, post_as_artist, manage_events FROM memberships"
            ).map {
                Account.Membership(
                    artistSlug: $0[0].textValue!, postAsArtist: $0[1].int == 1, manageEvents: $0[2].int == 1)
            }
            return try db.selectAll(sql: "SELECT pid, username, photo_url, settings FROM account").first.map {
                Account(
                    pid: $0[0].textValue!, username: $0[1].textValue!, photoUrl: $0[2].textValue,
                    memberships: memberships, meta: $0[3].json())
            }
        } ?? nil
    }

    func save(_ account: Account) {
        write { try Self.replaceAccount(with: account, $0) }
    }

    /// Never adds the account, because a late change must not bring it back after the user signs out.
    func update(_ account: Account) {
        write { db in
            guard try !db.selectAll(sql: "SELECT pid FROM account WHERE pid = ?", parameters: [.text(account.pid)]).isEmpty
            else { return }
            try Self.replaceAccount(with: account, db)
        }
    }

    private static func replaceAccount(with account: Account, _ db: SQLContext) throws {
        for table in ["account", "memberships"] { try db.exec(sql: "DELETE FROM \(table)") }
        try db.insert("account", [
            .text(account.pid), .text(account.username), SQLValue(account.photoUrl), try SQLValue(json: account.meta),
        ])
        for membership in account.memberships {
            try db.insert("memberships", [
                .text(membership.artistSlug), .long(membership.postAsArtist ? 1 : 0),
                .long(membership.manageEvents ? 1 : 0),
            ])
        }
    }

    func ownNameSlugs(of pid: String) async -> Set<String> {
        await read { db in
            let rows = try db.selectAll(sql: "SELECT artist_slug FROM own_names WHERE pid = ?", parameters: [.text(pid)])
            return Set(rows.map { $0[0].textValue! })
        } ?? []
    }

    func save(ownNameSlugs: Set<String>, of pid: String) {
        write { db in
            try db.exec(sql: "DELETE FROM own_names WHERE pid = ?", parameters: [.text(pid)])
            for slug in ownNameSlugs { try db.insert("own_names", [.text(pid), .text(slug)]) }
        }
    }

    /// Keeps `own_names`. Without them, a user who must sign in again would post as the artist without noticing it.
    func clear() {
        write { db in
            for table in ["account", "memberships", "pins", "chats"] { try db.exec(sql: "DELETE FROM \(table)") }
            for folder in [UploadFiles.folder, CatalogStore.folder] { try? FileManager.default.removeItem(at: folder) }
        }
    }
}

// MARK: Chats

extension Store {
    func add(_ chat: ChatRecord) {
        write { db in
            try db.exec(
                sql: "INSERT OR IGNORE INTO chats (slug, person_pid) VALUES (?, ?)",
                parameters: [.text(chat.slug), SQLValue(chat.personPID)])
        }
    }

    /// Never adds the chat, because a late change must not bring it back after the user signs out.
    func save(_ chat: ChatRecord) {
        write { db in
            let state = chat.readState
            try db.exec(
                sql: """
                    UPDATE chats SET name = ?, photo_url = ?, artist_slug = ?, artist_name = ?, alerts = ?, draft = ?,
                    has_history = ?, gap_id = ?, membership_id = ?, read_at = ?, unread_count = ?, mention_count = ?,
                    first_unread_id = ?, draft_audio = ?, draft_reply = ?
                    WHERE slug = ?
                    """,
                parameters: [
                    .text(chat.name), SQLValue(chat.photoURL?.absoluteString), SQLValue(chat.artist?.slug),
                    SQLValue(chat.artist?.name), try SQLValue(json: chat.alerts), .text(chat.draft),
                    .long(chat.hasHistory ? 1 : 0), SQLValue(chat.gapID),
                    SQLValue(state?.membershipId), SQLValue(state?.readAt.timeIntervalSinceReferenceDate),
                    SQLValue(state?.unreadCount), SQLValue(state?.mentionCount), SQLValue(state?.firstUnreadId),
                    try SQLValue(json: chat.draftAudio), try SQLValue(json: chat.draftReply), .text(chat.slug),
                ])
        }
    }

    func removeChat(_ slug: String) {
        write { try $0.exec(sql: "DELETE FROM chats WHERE slug = ?", parameters: [.text(slug)]) }
    }

    func save(pins: [String]) {
        write { db in
            try db.exec(sql: "DELETE FROM pins")
            for (position, slug) in pins.enumerated() {
                try db.insert("pins", [SQLValue(position), .text(slug)])
            }
        }
    }

    func save(draftPhotos: [ChatMessage.Photo], in slug: String) {
        write { db in
            try db.exec(sql: "DELETE FROM draft_photos WHERE slug = ?", parameters: [.text(slug)])
            for (position, photo) in draftPhotos.enumerated() {
                try db.insert("draft_photos", [
                    .text(slug), SQLValue(position), SQLValue(photo.file), SQLValue(photo.width), SQLValue(photo.height),
                ])
            }
        }
    }

    func pins() async -> [String] {
        await read { db in
            try db.selectAll(sql: "SELECT slug FROM pins ORDER BY position").map { $0[0].textValue! }
        } ?? []
    }

    /// Call this only when the app starts, because it deletes the files that nothing in the database needs.
    func chats() async -> [(ChatRecord, [ChatMessage], draftPhotos: [ChatMessage.Photo])] {
        await read { db in
            let messages = try Self.messages(in: db)
            var draftPhotos: [String: [ChatMessage.Photo]] = [:]
            for row in try db.selectAll(sql: "SELECT slug, file, width, height FROM draft_photos ORDER BY slug, position") {
                draftPhotos[row[0].textValue!, default: []].append(
                    ChatMessage.Photo(width: row[2].int, height: row[3].int, file: row[1].textValue))
            }
            let chats = try db.selectAll(sql: """
                SELECT slug, person_pid, name, photo_url, alerts, draft, has_history, gap_id,
                membership_id, read_at, unread_count, mention_count, first_unread_id, artist_slug, artist_name,
                draft_audio, draft_reply
                FROM chats
                """).map { row in
                    let slug = row[0].textValue!
                    let state = row[8].textValue.map {
                        ReadState(
                            membershipId: $0, readAt: row[9].date!, unreadCount: row[10].int, mentionCount: row[11].int,
                            firstUnreadId: row[12].textValue)
                    }
                    let artist = row[13].textValue.map { ChatArtist(slug: $0, name: row[14].textValue!) }
                    let chat = ChatRecord(
                        slug: slug, personPID: row[1].textValue, name: row[2].textValue!, photoURL: row[3].url,
                        artist: artist, alerts: row[4].json() ?? ChatAlerts(), draft: row[5].textValue!,
                        draftReply: row[16].json(), draftAudio: row[15].json(), hasHistory: row[6].int == 1,
                        gapID: row[7].textValue, readState: state)
                    return (chat, messages[slug] ?? [], draftPhotos: draftPhotos[slug] ?? [])
                }
            let sent = messages.values.joined().flatMap { [$0.photo?.file, $0.audio?.file] }
            let drafts = draftPhotos.values.joined().map(\.file) + chats.map { $0.0.draftAudio?.file }
            let needed = Set((sent + drafts).compactMap { $0 })
            for file in (try? FileManager.default.contentsOfDirectory(atPath: UploadFiles.folder.path)) ?? []
            where !needed.contains(file) {
                try? FileManager.default.removeItem(at: UploadFiles.url(file))
            }
            return chats
        } ?? []
    }
}

// MARK: Messages

extension Store {
    /// Writes only the difference between the two versions of the messages of a chat.
    func save(_ messages: [ChatMessage], replacing old: [ChatMessage], in slug: String) {
        write { db in
            var gone = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
            let changed = messages.filter { gone.removeValue(forKey: $0.id) != $0 }
            for id in gone.keys + changed.map(\.id) {
                try db.exec(sql: "DELETE FROM messages WHERE id = ?", parameters: [.text(id)])
            }
            for message in changed { try Self.insert(message, in: slug, db) }
        }
    }

    private static func insert(_ message: ChatMessage, in slug: String, _ db: SQLContext) throws {
        let id = SQLValue.text(message.id)
        let failure: String? = switch message.delivery {
        case nil: nil
        case .failed(let reason): reason
        // The app can stop before the server answers, and then only the user can try again.
        case .sending: "Slipmat did not confirm it."
        }
        try db.insert("messages", [
            id, .text(slug), SQLValue(message.type), .text(message.pid), .text(message.nick), .text(message.content),
            .real(message.createdAt.timeIntervalSinceReferenceDate),
            SQLValue(message.lastModifiedAt?.timeIntervalSinceReferenceDate), SQLValue(message.eventType),
            SQLValue(message.photo?.url), SQLValue(message.photo?.width), SQLValue(message.photo?.height),
            SQLValue(message.post?.kind), SQLValue(message.post?.title), SQLValue(message.post?.lang),
            SQLValue(message.post?.lines), SQLValue(failure), SQLValue(message.photo?.thumbnailUrl),
            SQLValue(message.photo?.file), SQLValue(message.asArtist.map { $0 ? 1 : 0 }),
            try SQLValue(json: message.details), try SQLValue(json: message.audio), try SQLValue(json: message.replyTo),
        ])
        for pid in message.mentions { try db.insert("mentions", [id, .text(pid)]) }
        for (pid, reaction) in message.reactions ?? [:] { try db.insert("reactions", [id, .text(pid), .text(reaction)]) }
        for (number, card) in message.cards.enumerated() {
            try db.insert("cards", [
                id, SQLValue(number), .text(card.style.rawValue), .text(card.title), .text(card.detail),
                SQLValue(card.site), SQLValue(card.image?.absoluteString), SQLValue(card.url?.absoluteString),
                .text(card.note), try SQLValue(json: card.artwork), SQLValue(card.durationSeconds),
            ])
            for (position, link) in card.links.enumerated() {
                try db.insert("card_links", [
                    id, SQLValue(number), SQLValue(position), SQLValue(link.service), SQLValue(link.kind),
                    .text(link.url),
                ])
            }
        }
    }

    /// The newest messages of each chat, by slug. Deletes the older ones, which the server sends again on demand.
    private static func messages(in db: SQLContext) throws -> [String: [ChatMessage]] {
        try db.exec(sql: """
            DELETE FROM messages WHERE failure IS NULL AND id IN (
                SELECT id FROM (
                    SELECT id, row_number() OVER (PARTITION BY slug ORDER BY created_at DESC, id DESC) AS place
                    FROM messages
                ) WHERE place > 100
            )
            """)
        var mentions: [String: Set<String>] = [:]
        for row in try db.selectAll(sql: "SELECT message_id, pid FROM mentions") {
            mentions[row[0].textValue!, default: []].insert(row[1].textValue!)
        }
        var reactions: [String: [String: String]] = [:]
        for row in try db.selectAll(sql: "SELECT message_id, pid, reaction FROM reactions") {
            reactions[row[0].textValue!, default: [:]][row[1].textValue!] = row[2].textValue!
        }
        var cards: [String: [LinkCard]] = [:]
        for row in try db.selectAll(sql: """
            SELECT message_id, style, title, detail, site, image, url, note, artwork, duration_seconds
            FROM cards ORDER BY message_id, position
            """) {
            cards[row[0].textValue!, default: []].append(LinkCard(
                style: LinkCard.Style(rawValue: row[1].textValue!)!, title: row[2].textValue!, detail: row[3].textValue!,
                note: row[7].textValue!, durationSeconds: row[9].int, site: row[4].textValue, artwork: row[8].json(),
                image: row[5].url, url: row[6].url))
        }
        for row in try db.selectAll(sql: """
            SELECT message_id, card, service, kind, url FROM card_links ORDER BY message_id, card, position
            """) {
            cards[row[0].textValue!]![row[1].int!].links.append(
                ServiceLink(service: row[2].textValue, kind: row[3].textValue, url: row[4].textValue!))
        }
        var messages: [String: [ChatMessage]] = [:]
        for row in try db.selectAll(sql: """
            SELECT id, slug, type, pid, nick, content, created_at, last_modified_at, event_type,
            photo_url, photo_width, photo_height, post_kind, post_title, post_lang, post_lines, failure,
            photo_thumbnail_url, photo_file, as_artist, details, audio, reply_to
            FROM messages ORDER BY slug, created_at, id
            """) {
            let id = row[0].textValue!
            messages[row[1].textValue!, default: []].append(ChatMessage(
                id: id, type: row[2].textValue, pid: row[3].textValue!, nick: row[4].textValue!,
                content: row[5].textValue!, createdAt: row[6].date!, lastModifiedAt: row[7].date,
                eventType: row[8].textValue, mentions: mentions[id] ?? [],
                photo: row[9].textValue == nil && row[18].textValue == nil ? nil : .init(
                    url: row[9].textValue, thumbnailUrl: row[17].textValue, width: row[10].int, height: row[11].int,
                    file: row[18].textValue),
                post: row[12].textValue.map {
                    MarkdownPost(kind: $0, title: row[13].textValue, lang: row[14].textValue, lines: row[15].int)
                },
                cards: cards[id] ?? [], reactions: reactions[id] ?? [:],
                delivery: row[16].textValue.map { .failed($0) }, asArtist: row[19].int.map { $0 == 1 },
                details: row[20].json(), audio: row[21].json(), replyTo: row[22].json()))
        }
        return messages
    }
}

private extension SQLContext {
    func insert(_ table: String, _ values: [SQLValue]) throws {
        let places = values.map { _ in "?" }.joined(separator: ", ")
        try exec(sql: "INSERT INTO \(table) VALUES (\(places))", parameters: values)
    }
}

private extension SQLValue {
    init(json value: (some Encodable)?) throws {
        self.init(try value.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) })
    }

    func json<Value: Decodable>() -> Value? {
        textValue.flatMap { try? JSONDecoder().decode(Value.self, from: Data($0.utf8)) }
    }

    var int: Int? { longValue.map { Int($0) } }
    var url: URL? { textValue.flatMap { URL(string: $0) } }
    /// The reference date keeps the value exact, and the app compares times to the microsecond.
    var date: Date? { realValue.map { Date(timeIntervalSinceReferenceDate: $0) } }
}
