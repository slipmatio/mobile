import Foundation
import Observation
import SkipFuse

/// A row of the chat list as the API sends it.
struct ChatSummary: Decodable {
    struct Artist: Decodable {
        let slug: String
        let name: String
        let photoUrl: String?
    }

    struct Person: Decodable {
        let pid: String
        let nick: String
        let photoUrl: String?
    }

    let slug: String
    let name: String
    let flavor: String
    let isHidden: Bool?
    let notificationsMuted: Bool?
    let mentionsOnly: Bool?
    let liveNotifications: ChatAlerts.Mode?
    let artist: Artist?
    let dmOtherUser: Person?
    let lastMessage: ChatMessage?

    /// Whether the chat is in the chat list. The channel of a live event is only in the live page.
    var isListed: Bool { isHidden != true && flavor != "event" }
}

struct ChatArtist: Equatable {
    let slug: String
    let name: String
}

/// A channel that anyone can join.
struct PublicChannel: Decodable, Identifiable {
    let slug: String
    let name: String
    let topic: String?
    let memberCount: Int

    var id: String { slug }
}

/// With whom and where the user can chat.
struct ChatDirectory {
    let channels: [PublicChannel]
    let friends: [Friend]
}

/// What a channel is about, and who is in it.
struct Room: Decodable {
    let topic: String?
    let createdAt: Date?
    let members: [String]?
    /// The members who run the channel.
    let ops: [String]?
}

struct ReadPosition: Decodable {
    let membershipId: String
    let readAt: Date
}

struct ReadState: Decodable, Equatable {
    let membershipId: String
    let readAt: Date
    var unreadCount: Int?
    var mentionCount: Int?
    var firstUnreadId: String?
}

/// A photo that the user has chosen but not sent.
struct DraftPhoto: Identifiable {
    let id = UUID()
    /// `nil` while the photo loads, which takes a while if it is only in the cloud.
    var photo: ChatMessage.Photo?
}

struct ChatAlerts: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable {
        case all, mentions, muted

        var title: String {
            switch self {
            case .all: "All messages"
            case .mentions: "Mentions only"
            case .muted: "Muted"
            }
        }
    }

    var isMuted = false
    var mentionsOnly = false
    var liveOverride: Mode?

    var regular: Mode {
        get { isMuted ? .muted : unmuted }
        set {
            isMuted = newValue == .muted
            if !isMuted { mentionsOnly = newValue == .mentions }
            if isMuted, liveOverride != .muted { liveOverride = nil }
        }
    }

    var unmuted: Mode { mentionsOnly ? .mentions : .all }
    var live: Mode { liveOverride ?? (isMuted ? .muted : .mentions) }
}

/// One chat: a channel, or the direct messages with one person.
@MainActor @Observable final class Chat: Identifiable {
    let slug: String
    /// The other person in direct messages, `nil` in a channel.
    let personPID: String?
    private(set) var name = "" { didSet { save() } }
    private(set) var photoURL: URL? { didSet { save() } }
    /// The artist whose channel this is, or whose event. The chat of an artist's crew has none.
    private(set) var artist: ChatArtist? { didSet { save() } }
    var alerts = ChatAlerts() { didSet { save() } }
    var isMuted: Bool { alerts.isMuted }
    var savingAlerts = false
    /// The messages for the live page, which shows event notices too.
    private(set) var allMessages: [ChatMessage] = [] {
        didSet {
            store?.save(allMessages, replacing: oldValue, in: slug)
            messages = allMessages.filter { !$0.isEventNotice }
            // The sound of a deleted message must not go on.
            if let id = AudioPlayer.shared.messageID, oldValue.contains(where: { $0.id == id }),
               !allMessages.contains(where: { $0.id == id }) {
                AudioPlayer.shared.stop()
            }
        }
    }
    /// The messages for the chat list.
    private(set) var messages: [ChatMessage] = []
    private(set) var readState: ReadState? { didSet { save() } }
    /// `false` until the first page of history loads. Before that, `messages` can hold only the last message.
    private(set) var hasHistory = false { didSet { save() } }
    /// The message after which some can be missing, because the app was offline. The next page of the newest messages
    /// closes the gap.
    private(set) var gapID: String? { didSet { save() } }
    /// The oldest message of the loaded history, or `nil` when the history is complete. The view can lack this message,
    /// because the app hides some.
    private(set) var olderCursor: String?
    /// `nil` until the user opens the chat.
    var room: Room?
    /// `nil` if the chat has no live event.
    var audience: LiveAudience?
    /// The text that the user has written but not sent.
    var draft = "" { didSet { save() } }
    var draftReply: ChatMessage.Quote? { didSet { save() } }
    private(set) var draftPhotos: [DraftPhoto] = [] {
        didSet { store?.save(draftPhotos: draftPhotos.compactMap(\.photo), in: slug) }
    }
    /// One message has one photo, so each of these becomes a message.
    static let maxDraftPhotos = 10
    /// The MP3 file that the user has chosen but not sent.
    var draftAudio: ChatMessage.Audio? { didSet { save() } }
    var hasDraftFiles: Bool { !draftPhotos.isEmpty || draftAudio != nil }
    /// How much of each file is sent, from 0 to 1, by message ID.
    var uploadProgress: [String: Double] = [:]

    /// The messages that have been on screen.
    @ObservationIgnored var seenIDs: Set<String> = []
    /// The open list is at its newest message, and follows the new ones.
    @ObservationIgnored var isAtEnd = false
    @ObservationIgnored var savingRead: Task<Void, Never>?
    /// The messages on their way, in the order in which they go out.
    @ObservationIgnored var sends: [(id: String, task: Task<Void, Never>)] = []
    @ObservationIgnored private var saved: ChatRecord
    /// `nil` if the chat list does not show the chat.
    private let store: Store?

    nonisolated var id: String { slug }
    var isDirect: Bool { personPID != nil }
    var unreadCount: Int { readState?.unreadCount ?? 0 }
    var mentionCount: Int { readState?.mentionCount ?? 0 }
    /// Whom a message can mention.
    var mentionablePIDs: [String] { (room?.members ?? []) + (audience?.elvisbot == true ? [Profile.botPID] : []) }

    /// The newest photos of the messages that are loaded, because Slipmat has no list of all photos.
    var recentPhotos: [PhotoItem] {
        var seen: Set<URL> = []
        let urls = messages.reversed().compactMap { URL(web: $0.photo?.url) }
        return urls.filter { seen.insert($0).inserted }.prefix(20).map { PhotoItem(url: $0) }
    }

    /// See `ChatMessage.asArtist`.
    func isFromArtist(_ message: ChatMessage) -> Bool {
        switch message.type {
        case "ARTIST": true
        // The name is only a guess, for old messages: the artist can have a new name, or the name of the member.
        case "ACTION", "MARKDOWN": message.asArtist ?? (message.nick == artist?.name)
        default: false
        }
    }

    /// The name of an artist does not tell which member wrote the message, and a deleted account has no profile.
    func leadsToProfile(_ message: ChatMessage) -> Bool {
        !isFromArtist(message) && message.pid != "deleted_user"
    }

    init(_ summary: ChatSummary, store: Store?) {
        slug = summary.slug
        personPID = summary.dmOtherUser?.pid
        self.store = store
        saved = ChatRecord(slug: slug, personPID: personPID)
        store?.add(saved)
    }

    init(_ record: ChatRecord, messages: [ChatMessage], draftPhotos: [ChatMessage.Photo], store: Store) {
        slug = record.slug
        personPID = record.personPID
        self.store = store
        saved = record
        _name = record.name
        _photoURL = record.photoURL
        _artist = record.artist
        _alerts = record.alerts
        _allMessages = messages
        _messages = messages.filter { !$0.isEventNotice }
        _readState = record.readState
        _hasHistory = record.hasHistory
        _gapID = record.gapID
        _draft = record.draft
        _draftReply = record.draftReply
        _draftPhotos = draftPhotos.map { DraftPhoto(photo: $0) }
        _draftAudio = record.draftAudio
        // The database does not tell whether the server has older messages.
        olderCursor = record.hasHistory ? messages.first { $0.delivery == nil }?.id : nil
    }

    private func save() {
        let record = ChatRecord(
            slug: slug, personPID: personPID, name: name, photoURL: photoURL, artist: artist, alerts: alerts,
            draft: draft, draftReply: draftReply, draftAudio: draftAudio, hasHistory: hasHistory, gapID: gapID,
            readState: readState)
        guard record != saved else { return }
        saved = record
        store?.save(record)
    }

    func update(_ summary: ChatSummary, readState: ReadState?) {
        name = summary.dmOtherUser?.nick ?? summary.name
        photoURL = (summary.dmOtherUser?.photoUrl ?? summary.artist?.photoUrl).flatMap { URL(string: $0) }
        artist = ["artist", "event"].contains(summary.flavor)
            ? summary.artist.map { ChatArtist(slug: $0.slug, name: $0.name) } : nil
        alerts = ChatAlerts(
            isMuted: summary.notificationsMuted ?? false, mentionsOnly: summary.mentionsOnly ?? false,
            liveOverride: summary.liveNotifications)
        self.readState = readState
        if let last = summary.lastMessage {
            if hasHistory, gapID == nil, !allMessages.contains(where: { $0.id == last.id && $0.delivery == nil }) {
                gapID = allMessages.last { $0.delivery == nil }?.id
                hasHistory = gapID != nil
            }
            // The summary can confirm a text that this device sent. It lacks files and cards, so nothing else changes.
            let known = allMessages.first { $0.id == last.id }
            if known == nil || known?.delivery != nil && known?.photo == nil && known?.audio == nil {
                var latest = last
                latest.replyTo = known?.replyTo
                merge([latest])
            }
        }
    }

    /// Shows the page of the newest messages. Loaded messages before the page stay only if the page reaches them,
    /// because otherwise messages can be missing in between.
    func show(newest page: [ChatMessage], olderCursor: String?) {
        let end = allMessages.last { $0.delivery == nil && (gapID == nil || $0.id == gapID) }
        let reachesLoaded = if hasHistory, let end, let first = page.first { !(end < first) } else { false }
        let pageIDs = Set(page.map(\.id))
        allMessages.removeAll { message in
            guard message.delivery == nil, let first = page.first, let last = page.last, message < last,
                  !pageIDs.contains(message.id)
            else { return false }
            return !reachesLoaded || !(message < first)
        }
        merge(page)
        if !reachesLoaded { self.olderCursor = olderCursor }
        hasHistory = true
        gapID = nil
    }

    func show(older page: [ChatMessage], olderCursor: String?) {
        merge(page)
        self.olderCursor = olderCursor
    }

    /// Slipmat sends a message again when it changes, and the versions can come in any order.
    func merge(_ incoming: [ChatMessage]) {
        var merged = allMessages
        var indexes = Dictionary(uniqueKeysWithValues: merged.indices.map { (merged[$0].id, $0) })
        for var message in incoming {
            if let index = indexes[message.id] {
                let known = merged[index]
                guard (known.lastModifiedAt ?? .distantPast) <= (message.lastModifiedAt ?? .distantPast) else { continue }
                message.reactions = message.reactions ?? known.reactions
                message.photo?.file = known.photo?.file
                merged[index] = message
            } else {
                indexes[message.id] = merged.count
                merged.append(message)
            }
        }
        for hidden in merged where hidden.isHidden {
            if draftReply?.id == hidden.id { draftReply = nil }
            for index in merged.indices where merged[index].replyTo?.id == hidden.id {
                merged[index].replyTo = .init(id: hidden.id)
            }
        }
        merged.removeAll(where: \.isHidden)
        allMessages = Self.inOrder(merged)
    }

    /// The messages on their way are last, because the server gives them the time at which they arrive.
    private static func inOrder(_ messages: [ChatMessage]) -> [ChatMessage] {
        messages.filter { $0.delivery != .sending }.sorted(by: <) + messages.filter { $0.delivery == .sending }.sorted(by: <)
    }

    /// Does nothing if the server has already sent the message back.
    func setDelivery(_ delivery: ChatMessage.Delivery?, of id: String) {
        guard let index = allMessages.firstIndex(where: { $0.id == id && $0.delivery != nil }) else { return }
        var changed = allMessages
        changed[index].delivery = delivery
        allMessages = delivery == .sending ? Self.inOrder(changed) : changed
    }

    /// Adds what the server tells about a photo that has arrived there.
    func setUploaded(_ photo: ChatMessage.Photo, of id: String) {
        guard let index = allMessages.firstIndex(where: { $0.id == id && $0.delivery != nil }) else { return }
        allMessages[index].photo?.url = photo.url
        allMessages[index].photo?.thumbnailUrl = photo.thumbnailUrl
    }

    /// The same for an audio file.
    func setUploaded(_ audio: ChatMessage.Audio, of id: String) {
        guard let index = allMessages.firstIndex(where: { $0.id == id && $0.delivery != nil }) else { return }
        allMessages[index].audio = audio
    }

    /// Adds a photo that is still loading to the draft. Returns `nil` if there are too many.
    func addDraftPhoto() -> DraftPhoto.ID? {
        guard draftPhotos.count < Self.maxDraftPhotos else { return nil }
        let draft = DraftPhoto()
        draftPhotos.append(draft)
        return draft.id
    }

    /// Does nothing if the user has already removed the photo.
    func setDraftPhoto(_ photo: ChatMessage.Photo, for id: DraftPhoto.ID) {
        guard let index = draftPhotos.firstIndex(where: { $0.id == id }) else { return }
        draftPhotos[index].photo = photo
    }

    func removeDraftPhoto(_ id: DraftPhoto.ID) {
        draftPhotos.removeAll { $0.id == id }
    }

    func clearDraft() {
        draft = ""
        draftReply = nil
        draftPhotos = []
        draftAudio = nil
    }

    func setReaction(_ reaction: String?, of pid: String, to id: String) {
        guard let index = allMessages.firstIndex(where: { $0.id == id }) else { return }
        var reactions = allMessages[index].reactions ?? [:]
        reactions[pid] = reaction
        allMessages[index].reactions = reactions
    }

    func remove(_ message: ChatMessage) {
        var hidden = message
        hidden.isHidden = true
        merge([hidden])
    }

    func removeMessages(from pids: Set<String>) {
        if let pid = draftReply?.pid, pids.contains(pid) { draftReply = nil }
        allMessages.removeAll { pids.contains($0.pid) }
    }

    /// Tells that messages can be missing anywhere in the history. See `gapID`.
    func markIncomplete() {
        gapID = allMessages.first { $0.delivery == nil }?.id
    }

    func countUnread(_ message: ChatMessage) {
        guard var state = readState else { return }
        if unreadCount == 0 { state.firstUnreadId = message.id }
        state.unreadCount = unreadCount + 1
        readState = state
    }

    func apply(_ state: ReadState?) {
        readState = state
    }

    /// Whether no message after this time is missing.
    func isComplete(after date: Date) -> Bool {
        guard let first = messages.first, let last = messages.last, last.createdAt > date else { return true }
        return hasHistory && gapID == nil && (olderCursor == nil || first.createdAt <= date)
    }

    /// Counts the unread messages again, in the same way as Slipmat. For this, the messages must be complete.
    /// - Parameter pid: The user, whose own messages are always read.
    func setRead(until date: Date, by pid: String) {
        guard let state = readState else { return }
        let unread = messages.filter { $0.createdAt > date && $0.delivery == nil && !$0.isSystem && $0.pid != pid }
        readState = ReadState(
            membershipId: state.membershipId, readAt: date, unreadCount: unread.count,
            mentionCount: unread.filter { $0.mentions.contains(pid) }.count, firstUnreadId: unread.first?.id)
    }

    /// The message up to which the user has read, or `nil` if the read state already has it. At the end of the list, that
    /// is the newest message, also after a jump over unread messages. Elsewhere, the read messages must have no gap.
    var readTarget: ChatMessage? {
        guard hasHistory, gapID == nil, let readState else { return nil }
        var read = messages[...]
        if !isAtEnd {
            let first = messages.firstIndex { message in
                readState.firstUnreadId.map { $0 == message.id } ?? (message.createdAt > readState.readAt)
            }
            guard let first else { return nil }
            read = messages[first...].prefix { seenIDs.contains($0.id) }
        }
        // Slipmat does not store an abuse notice, so it cannot be the read position.
        let target = read.last { $0.delivery == nil && $0.details?.abuseNotice != true }
        return target.flatMap { $0.createdAt > readState.readAt ? $0 : nil }
    }
}
