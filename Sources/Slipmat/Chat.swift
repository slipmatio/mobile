import Foundation
import Observation
import SkipFuse

/// A row of the chat list as the API sends it.
struct ChatSummary: Decodable {
    struct Artist: Decodable {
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
    let artist: Artist?
    let dmOtherUser: Person?
    let lastMessage: ChatMessage?
}

/// A person as the API sends them.
struct Profile: Decodable {
    let pid: String
    let nick: String
    let photoUrl: String?
    let lastSeen: String?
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

struct ReadState: Decodable {
    let membershipId: String
    let readAt: Date
    var unreadCount: Int?
    var mentionCount: Int?
    var firstUnreadId: String?
}

/// One chat: a channel, or the direct messages with one person.
@MainActor @Observable final class Chat: Identifiable {
    let slug: String
    /// The other person in direct messages, `nil` in a channel.
    let personPID: String?
    private(set) var name = ""
    private(set) var photoURL: URL?
    var isMuted = false
    private(set) var messages: [ChatMessage] = []
    private(set) var readState: ReadState?
    /// `false` until the first page of history loads. Before that, `messages` can hold only the last message.
    private(set) var hasHistory = false
    /// The oldest message of the loaded history, or `nil` when the history is complete. The view can lack this message,
    /// because the app hides some.
    private(set) var olderCursor: String?
    /// `nil` until the user opens the chat.
    var room: Room?
    /// The text that the user has written but not sent.
    var draft = ""

    /// The messages that have been on screen.
    @ObservationIgnored var seenIDs: Set<String> = []
    @ObservationIgnored var savingRead: Task<Void, Never>?

    nonisolated var id: String { slug }
    var isDirect: Bool { personPID != nil }
    var unreadCount: Int { readState?.unreadCount ?? 0 }
    var mentionCount: Int { readState?.mentionCount ?? 0 }

    init(_ summary: ChatSummary) {
        slug = summary.slug
        personPID = summary.dmOtherUser?.pid
    }

    func update(_ summary: ChatSummary, readState: ReadState?) {
        name = summary.dmOtherUser?.nick ?? summary.name
        photoURL = (summary.dmOtherUser?.photoUrl ?? summary.artist?.photoUrl).flatMap { URL(string: $0) }
        isMuted = summary.notificationsMuted ?? false
        self.readState = readState
        if let last = summary.lastMessage { merge([last]) }
    }

    /// Shows the page of the newest messages. Loaded messages before the page stay only if the page reaches them,
    /// because otherwise messages can be missing in between.
    func show(newest page: [ChatMessage], olderCursor: String?) {
        let reachesLoaded = hasHistory && messages.contains { $0.id == page.first?.id }
        messages.removeAll { message in
            guard message.delivery == nil, let first = page.first, let last = page.last, message < last else { return false }
            return !reachesLoaded || !(message < first)
        }
        merge(page)
        if !reachesLoaded { self.olderCursor = olderCursor }
        hasHistory = true
    }

    func show(older page: [ChatMessage], olderCursor: String?) {
        merge(page)
        self.olderCursor = olderCursor
    }

    /// Slipmat sends a message again when it changes, and the versions can come in any order.
    func merge(_ incoming: [ChatMessage]) {
        var merged = messages
        var indexes = Dictionary(uniqueKeysWithValues: merged.indices.map { (merged[$0].id, $0) })
        for var message in incoming {
            if let index = indexes[message.id] {
                let known = merged[index]
                guard (known.lastModifiedAt ?? .distantPast) <= (message.lastModifiedAt ?? .distantPast) else { continue }
                message.reactions = message.reactions ?? known.reactions
                merged[index] = message
            } else {
                indexes[message.id] = merged.count
                merged.append(message)
            }
        }
        merged.removeAll { $0.isHidden == true || $0.isEventNotice }
        messages = merged.sorted(by: <)
    }

    /// Does nothing if the server has already sent the message back.
    func setDelivery(_ delivery: ChatMessage.Delivery?, of id: String) {
        guard let index = messages.firstIndex(where: { $0.id == id && $0.delivery != nil }) else { return }
        messages[index].delivery = delivery
    }

    func setReaction(_ reaction: String?, of pid: String, to id: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        var reactions = messages[index].reactions ?? [:]
        reactions[pid] = reaction
        messages[index].reactions = reactions
    }

    func remove(_ message: ChatMessage) {
        messages.removeAll { $0.id == message.id }
    }

    func removeMessages(from pids: Set<String>) {
        messages.removeAll { pids.contains($0.pid) }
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

    /// The last message that the user has read without a gap. A jump over unread messages leaves them unread.
    var readTarget: ChatMessage? {
        guard let first = messages.firstIndex(where: { $0.id == readState?.firstUnreadId }) else { return nil }
        return messages[first...].prefix { seenIDs.contains($0.id) }.last { $0.delivery == nil }
    }
}
