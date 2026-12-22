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

    /// Shows a page of the newest messages. Older messages go, because messages can be missing between them and the page.
    func show(history: [ChatMessage]) {
        guard let newest = history.last else { return }
        messages.removeAll { $0 < newest }
        merge(history)
    }

    /// Slipmat sends a message again when it changes, and the versions can come in any order.
    func merge(_ incoming: [ChatMessage]) {
        for message in incoming {
            if let index = messages.firstIndex(where: { $0.id == message.id }) {
                if (messages[index].lastModifiedAt ?? .distantPast) <= (message.lastModifiedAt ?? .distantPast) {
                    messages[index] = message
                }
            } else {
                messages.append(message)
            }
        }
        messages.removeAll { $0.isHidden == true }
        messages.sort(by: <)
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
        return messages[first...].prefix { seenIDs.contains($0.id) }.last
    }
}
