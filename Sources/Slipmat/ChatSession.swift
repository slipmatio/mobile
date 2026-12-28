import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import MessagePack
import Observation
import SkipFuse
import SwiftUI

/// All chats of the user, kept up to date over one WebSocket that reconnects when it drops.
@MainActor @Observable final class ChatSession {
    private(set) var account: Account { didSet { store.update(account) } }
    private(set) var isSavingMusicService = false
    let events: EventStore
    let requests: RequestStore
    let live: LiveStore
    let follows: FollowStore
    let notificationSettings: NotificationSettings
    private(set) var isConnected = false
    private(set) var pinnedSlugs: [String] = [] { didSet { store.save(pins: pinnedSlugs) } }
    private(set) var onlinePIDs: Set<String> = []
    private(set) var profiles: [String: Profile] = [:]
    /// The posts that the user has seen, by message ID.
    private(set) var posts: [String: Post] = [:]
    /// Grows each time the chats load. An open chat must then load its messages again, because it can have missed some.
    private(set) var loadCount = 0

    /// The artists in whose channels the user posts under their own name, by slug.
    private(set) var ownNameSlugs: Set<String> = []

    private var chats: [Chat] = []
    /// The people whose messages the user does not see: those whom they have blocked, and those whom they ignore.
    private(set) var ignoredPIDs: Set<String> = []
    private let api: API
    private let store: Store
    private var lastFrameAt = Date.now
    /// The app stays connected in the background while it plays. Messages can then come on a screen that nobody sees.
    @ObservationIgnored var isInBackground = false {
        didSet {
            guard !isInBackground, oldValue else { return }
            live.heartbeat.markActivity()
            allChats.forEach(saveReadSoon)
        }
    }
    /// `nil` while the app is not connected.
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    /// The commands that wait for an answer, oldest first, by name. An answer tells only the name.
    @ObservationIgnored private var asked: [String: [CommandWaiter]] = [:]

    init(api: API, account: Account, store: Store) {
        self.api = api
        self.account = account
        events = EventStore(api: api)
        requests = RequestStore(api: api, pid: account.pid)
        live = LiveStore(api: api)
        follows = FollowStore(api: api)
        notificationSettings = NotificationSettings(api: api)
        self.store = store
        let send: (String) -> Void = { [weak self] frame in
            guard let socket = self?.socket else { return }
            Task { try? await socket.send(.string(frame)) }
        }
        requests.send = send
        live.hype.send = send
        live.heartbeat.send = send
        live.join = { [weak self] slug in
            guard let self else { throw CancellationError() }
            return try await joinEvent(slug)
        }
    }

    func setMusicService(_ service: MusicService?) async throws {
        guard !isSavingMusicService, let version = account.meta?.version, service != account.musicService else { return }
        isSavingMusicService = true
        let time = BackgroundTime()
        defer {
            time.end()
            isSavingMusicService = false
        }
        let settings = Account.Settings(version: version, preferredMusicService: service?.rawValue ?? "")
        account = try await API.decode(api.patch("account/update/settings/", settings))
    }

    /// Pinned chats first in the order of the user, then the others with the newest message first.
    var sortedChats: [Chat] {
        let pinned = pinnedSlugs.compactMap(chat)
        let others = chats.filter { !pinnedSlugs.contains($0.slug) }
        return pinned + others.sorted {
            ($0.messages.last?.createdAt ?? .distantPast) > ($1.messages.last?.createdAt ?? .distantPast)
        }
    }

    var unreadCount: Int { chats.reduce(0) { $0 + $1.unreadCount } }
    /// The number on the icon of the app. The server counts the same chats when it sends a notification.
    var badgeCount: Int { chats.reduce(0) { $0 + ($1.isMuted ? 0 : $1.unreadCount) } }
    /// The time up to which each chat is read, by slug.
    var readTimes: [String: Date] {
        Dictionary(uniqueKeysWithValues: allChats.compactMap { chat in chat.readState.map { (chat.slug, $0.readAt) } })
    }

    /// The chats of the list, and the chat of the live event, which the list can lack.
    private var allChats: [Chat] {
        guard let chat = live.chat, self.chat(chat.slug) == nil else { return chats }
        return chats + [chat]
    }

    func chat(_ slug: String) -> Chat? {
        chats.first { $0.slug == slug }
    }

    /// Runs until the calling task is cancelled, or throws when the server refuses the API key.
    func run() async throws {
        if loadCount == 0 { await restore() }
        var delay = 1
        while !Task.isCancelled {
            let socket = api.webSocket()
            do {
                try await withTaskCancellationHandler {
                    try await listen(to: socket) { delay = 1 }
                } onCancel: {
                    socket.cancel(with: .goingAway, reason: nil)
                }
            } catch {
                Log.error("Chat disconnected: \(error)")
            }
            isConnected = false
            self.socket = nil
            // The answers can only come over the socket that is gone.
            for waiter in asked.values.joined() { waiter.finish(.failure(Self.lostConnection)) }
            asked = [:]
            onlinePIDs = []
            socket.cancel(with: .goingAway, reason: nil)
            if (socket.response as? HTTPURLResponse)?.statusCode == 403 {
                throw APIError(status: 401, message: nil)
            }
            try await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 30)
        }
    }

    /// Shows the chats from the last time that the app ran.
    private func restore() async {
        ownNameSlugs = await store.ownNameSlugs(of: account.pid)
        let saved = await store.chats()
        guard !saved.isEmpty else { return }
        pinnedSlugs = await store.pins()
        chats = saved.map { Chat($0, messages: $1, draftPhotos: $2, store: store) }
        loadCount += 1
    }

    /// Shows the messages at once. Throws only if Slipmat cannot take such a message at all.
    func send(
        _ text: String, photos: [ChatMessage.Photo], audio: ChatMessage.Audio? = nil,
        replyingTo quote: ChatMessage.Quote? = nil, to chat: Chat
    ) throws {
        let hasFiles = !photos.isEmpty || audio != nil
        let action = text.hasPrefix("/me ") ? text.dropFirst(4).trimmingCharacters(in: .whitespaces) : nil
        if text.hasPrefix("/"), action == nil || hasFiles {
            throw Failure(errorDescription: "A \(hasFiles ? "caption" : "message") cannot start with a slash.")
        }
        let artist = speakingArtist(in: chat)
        var messages = if hasFiles {
            // The text goes with the last file, as in the composer.
            photos.indices.map {
                let isLast = audio == nil && $0 == photos.count - 1
                return ChatMessage(sending: isLast ? text : "", photo: photos[$0], from: account, as: artist)
            } + [audio].compactMap { $0 }.map { ChatMessage(sending: text, audio: $0, from: account, as: artist) }
        } else {
            [ChatMessage(sending: action ?? text, isAction: action != nil, from: account, as: artist)]
        }
        messages[messages.count - 1].replyTo = quote
        chat.merge(messages)
        for message in messages { deliver(message, in: chat) }
    }

    /// Sends a new message, or tries a failed one again.
    func deliver(_ message: ChatMessage, in chat: Chat) {
        chat.setDelivery(.sending, of: message.id)
        // One at a time, or a text would overtake the file before it.
        let previous = chat.sends.last?.task
        let task = Task {
            let time = BackgroundTime()
            await previous?.value
            defer {
                chat.sends.removeAll { $0.id == message.id }
                chat.uploadProgress[message.id] = nil
                time.end()
            }
            guard !Task.isCancelled else { return }
            do {
                if let photo = message.photo?.source {
                    let type = photo.pathExtension
                    let uploaded: ChatMessage.Photo = try await upload(
                        photo, name: "photo.\(type)", type: "image/\(type == "jpg" ? "jpeg" : type)", with: message, to: chat)
                    chat.setUploaded(uploaded, of: message.id)
                } else if let audio = message.audio, let file = audio.file.map(UploadFiles.url) {
                    let uploaded: ChatMessage.Audio = try await upload(
                        file, name: audio.originalFilename, type: audio.mimeType, with: message, to: chat)
                    chat.setUploaded(uploaded, of: message.id)
                    try? FileManager.default.removeItem(at: file)
                } else {
                    try await post(message, to: chat)
                }
                chat.setDelivery(nil, of: message.id)
                // Now the user knows what the notifications are for.
                Task { await Push.shared.ask() }
            } catch {
                if !Task.isCancelled { chat.setDelivery(.failed(error.localizedDescription), of: message.id) }
            }
        }
        chat.sends.append((message.id, task))
    }

    func cancel(_ message: ChatMessage, in chat: Chat) {
        chat.sends.first { $0.id == message.id }?.task.cancel()
        chat.remove(message)
    }

    private func post(_ message: ChatMessage, to chat: Chat) async throws {
        struct Body: Encodable {
            let id: String
            let contentRaw: String
            let replyToId: String?
            let type: String?
            let asUser: Bool
            let asArtist: Bool
        }
        // Slipmat sets the type `ARTIST` itself.
        let body = Body(
            id: message.id, contentRaw: message.text, replyToId: message.replyTo?.id,
            type: message.isAction ? message.type : nil,
            asUser: message.asArtist != true, asArtist: message.asArtist == true)
        _ = try await api.post("chat/channels/\(chat.slug)/messages/", body)
    }

    private func upload<Reply: Decodable>(
        _ file: URL, name: String, type: String, with message: ChatMessage, to chat: Chat
    ) async throws -> Reply {
        var fields = [
            "channel_slug": chat.slug, "id": message.id, "message": message.text,
            "as_user": "\(message.asArtist != true)", "as_artist": "\(message.asArtist == true)",
        ]
        fields["reply_to_id"] = message.replyTo?.id
        return try await API.decode(api.upload("uploads/chat/", fields: fields, file: file, name: name, type: type) { part in
            Task { @MainActor in
                if message.id == chat.sends.first?.id { chat.uploadProgress[message.id] = part }
            }
        })
    }

    /// Loads the newest messages and the people of a chat that the user opens.
    /// - Parameter withUnread: Whether to load all the unread messages, for a list that opens at the first of them.
    func open(_ chat: Chat, withUnread: Bool) async throws {
        async let room: Void = loadRoom(of: chat)
        var page = try await history(of: chat, before: nil)
        if withUnread, page.olderCursor != nil, let id = chat.readState?.firstUnreadId,
           !page.messages.contains(where: { $0.id == id }) {
            // With older messages above it, or the list loads them while it opens and loses its place.
            page = try await history(of: chat, before: id)
            page.messages += try await history(of: chat, from: id)
        }
        chat.show(newest: page.messages, olderCursor: page.olderCursor)
        do {
            try await room
        } catch {
            Log.error("Could not load the members: \(error)")
        }
        // The messages can come on screen before the read state tells that they are unread.
        saveReadSoon(chat)
        await learnProfiles(of: page.messages)
    }

    /// Slipmat then removes the chat over the socket.
    func leave(_ chat: Chat) async throws {
        _ = try await api.post("chat/channels/\(chat.slug)/leave/", [String: String]())
    }

    func loadOlder(in chat: Chat) async throws {
        guard let cursor = chat.olderCursor else { return }
        let page = try await history(of: chat, before: cursor)
        chat.show(older: page.messages, olderCursor: page.olderCursor)
        await learnProfiles(of: page.messages)
    }

    /// Nobody can edit a post, so one request is enough.
    func post(of message: ChatMessage) async throws -> Post {
        if let post = posts[message.id] { return post }
        let post: Post = try await API.decode(api.get("chat/messages/\(message.id)/post/"))
        posts[message.id] = post
        return post
    }

    private static let pageSize = 100

    private func history(of chat: Chat, before id: String?) async throws -> (messages: [ChatMessage], olderCursor: String?) {
        let page = try await historyPage(of: chat, id.map { ["before_message_id": $0] } ?? [:])
        return (page.filter { !ignoredPIDs.contains($0.pid) }, page.count == Self.pageSize ? page.first?.id : nil)
    }

    /// All messages from this one to the newest, because `Chat` cannot tell that some are missing before the end.
    private func history(of chat: Chat, from id: String) async throws -> [ChatMessage] {
        var messages: [ChatMessage] = []
        var cursor: String? = id
        while let id = cursor {
            let page = try await historyPage(of: chat, ["from_message_id": id])
            messages += page
            cursor = page.count == Self.pageSize ? page.last?.id : nil
        }
        return messages.filter { !ignoredPIDs.contains($0.pid) }
    }

    private func historyPage(of chat: Chat, _ cursor: [String: String]) async throws -> [ChatMessage] {
        let query = cursor.merging(["limit": "\(Self.pageSize)"]) { $1 }
        var page: [ChatMessage] = try await API.decode(api.get("chat/channels/\(chat.slug)/messages/", query: query))
        // The history leaves the reactions out only when there are none.
        for index in page.indices { page[index].reactions = page[index].reactions ?? [:] }
        return page
    }

    /// The members of a chat come with their profiles, but people who have left it do not.
    private func learnProfiles(of messages: [ChatMessage]) async {
        await loadProfiles(Set(messages.filter { !$0.isSystem }.map(\.pid)).filter { profiles[$0] == nil })
    }

    private func loadProfiles(_ pids: Set<String>) async {
        guard !pids.isEmpty else { return }
        do {
            let found: [Profile] = try await API.decode(
                api.get("chat/profiles/", query: ["pids": pids.joined(separator: ",")]))
            for profile in found { profiles[profile.pid] = profile }
        } catch {
            Log.error("Could not load the profiles: \(error)")
        }
    }

    func togglePin(_ chat: Chat) async throws {
        let isPinned = pinnedSlugs.contains(chat.slug)
        try await savePins(isPinned ? pinnedSlugs.filter { $0 != chat.slug } : [chat.slug] + pinnedSlugs)
    }

    /// Moves pinned chats within `sortedChats`. A target below the pinned chats puts them last among the pinned ones.
    func movePins(from source: IndexSet, to target: Int) async throws {
        var listed = pinnedSlugs.filter { chat($0) != nil }
        // The user can pin a chat in another app that this list leaves out, and it must stay pinned.
        let unlisted = pinnedSlugs.filter { chat($0) == nil }
        listed.move(fromOffsets: source, toOffset: min(target, listed.count))
        try await savePins(listed + unlisted)
    }

    /// Shows the change at once, and takes it back if the server refuses it.
    private func savePins(_ slugs: [String]) async throws {
        let previous = pinnedSlugs
        pinnedSlugs = slugs
        do {
            _ = try await api.put("chat/pinned-channels/", ["channelSlugs": slugs])
        } catch {
            pinnedSlugs = previous
            throw error
        }
    }

    func toggleMute(_ chat: Chat) async throws {
        try await setAlerts(chat.isMuted ? chat.alerts.unmuted : .muted, in: chat)
    }

    func setAlerts(_ mode: ChatAlerts.Mode, in chat: Chat, live: Bool = false) async throws {
        let previous = chat.alerts
        guard !chat.savingAlerts, mode != (live ? previous.live : previous.regular) else { return }
        chat.savingAlerts = true
        defer { chat.savingAlerts = false }
        let path = "chat/channels/\(chat.slug)/membership/"
        do {
            if live {
                chat.alerts.liveOverride = mode
                _ = try await api.patch(path, ["liveNotifications": mode.rawValue])
            } else {
                chat.alerts.regular = mode
                _ = try await api.patch(path, ["notificationsMuted": chat.isMuted, "mentionsOnly": chat.alerts.mentionsOnly])
            }
        } catch {
            chat.alerts = previous
            throw error
        }
    }

    /// Takes the reaction away if the user already has it. Shows the change at once, and takes it back if the server
    /// refuses it.
    func toggle(_ reaction: Reaction, on message: ChatMessage, in chat: Chat) async throws {
        let previous = message.reactions?[account.pid]
        let isNew = previous != reaction.rawValue
        let path = "chat/messages/\(message.id)/reaction/"
        chat.setReaction(isNew ? reaction.rawValue : nil, of: account.pid, to: message.id)
        do {
            _ = isNew ? try await api.put(path, ["arg": reaction.rawValue]) : try await api.delete(path)
        } catch {
            chat.setReaction(previous, of: account.pid, to: message.id)
            throw error
        }
    }

    /// Call this when a message comes on screen.
    func saw(_ message: ChatMessage, in chat: Chat) {
        chat.seenIDs.insert(message.id)
        saveReadSoon(chat)
    }

    /// Call this when the list of messages comes to its end or leaves it.
    func setAtEnd(_ isAtEnd: Bool, of chat: Chat) {
        chat.isAtEnd = isAtEnd
        saveReadSoon(chat)
    }

    private func saveReadSoon(_ chat: Chat) {
        guard chat.savingRead == nil, !isInBackground, chat.readTarget != nil else { return }
        chat.savingRead = Task {
            // Messages come on screen in bursts, and one request covers a burst.
            try? await Task.sleep(for: .milliseconds(300))
            await saveRead(chat)
            chat.savingRead = nil
            // More messages can have come on screen during the request.
            saveReadSoon(chat)
        }
    }

    private func saveRead(_ chat: Chat) async {
        struct Reply: Decodable {
            let position: ReadPosition
        }
        guard let target = chat.readTarget, let state = chat.readState else { return }
        // Without an answer, the count of Slipmat comes back with the next connection, and an open chat saves again.
        chat.setRead(until: target.createdAt, by: account.pid)
        do {
            let reply: Reply = try await API.decode(api.patch(
                "chat/channels/\(chat.slug)/membership/",
                ["membershipId": state.membershipId, "readMessageId": target.id]))
            try await apply(reply.position, to: chat)
        } catch {
            Log.error("Could not save the read position: \(error)")
        }
    }

    private func apply(_ position: ReadPosition, to chat: Chat) async throws {
        guard let state = chat.readState, state.membershipId == position.membershipId, state.readAt < position.readAt
        else { return }
        if chat.isComplete(after: position.readAt) {
            chat.setRead(until: position.readAt, by: account.pid)
        } else {
            try await loadRoom(of: chat)
        }
    }

    /// Loads the read state, the room and the profiles of its members.
    func loadRoom(of chat: Chat) async throws {
        struct Body: Encodable {
            let currentChannelSlug: String
            let roomOnly = true
            let autoJoin = false
            let messageLimit = 1
        }
        struct Reply: Decodable {
            let readStates: [String: ReadState]?
            let currentChannel: Room?
            let profilesByPid: [String: Profile]?
            let currentLiveAudience: LiveAudience?
        }
        let reply: Reply = try await API.decode(api.post("chat/bootstrap/", Body(currentChannelSlug: chat.slug)))
        chat.apply(reply.readStates?[chat.slug])
        chat.room = reply.currentChannel
        profiles.merge(reply.profilesByPid ?? [:]) { $1 }
        if let audience = reply.currentLiveAudience { show(audience) }
    }

    private func show(_ audience: LiveAudience) {
        // These are the profiles for strangers, without the names that only friends see.
        profiles.merge(audience.profiles ?? [:]) { known, new in
            var profile = new
            profile.name = new.name ?? known.name
            return profile
        }
        var audience = audience
        audience.profiles = nil
        allChats.first { $0.slug == audience.channelSlug }?.audience = audience
    }

    private func listen(to socket: URLSessionWebSocketTask, onConnect: () -> Void) async throws {
        socket.resume()
        // The server sends the first frame when the socket is subscribed. Loading after it leaves no gap.
        let first = try await socket.receive()
        try await load()
        try await handle(first)
        isConnected = true
        self.socket = socket
        requests.reconnected()
        live.reconnected()
        onConnect()

        lastFrameAt = .now
        let heartbeat = Task { await sendHeartbeats(over: socket) }
        defer { heartbeat.cancel() }
        while true {
            let frame = try await socket.receive()
            lastFrameAt = .now
            try await handle(frame)
        }
    }

    /// Closes the socket when the server goes silent, which makes `listen` throw.
    private func sendHeartbeats(over socket: URLSessionWebSocketTask) async {
        while !Task.isCancelled, lastFrameAt.timeIntervalSinceNow > -55 {
            try? await socket.send(.string(#"{"event":"heartbeat"}"#))
            try? await Task.sleep(for: .seconds(25))
        }
        socket.cancel(with: .goingAway, reason: nil)
    }

    private func load() async throws {
        struct Reply: Decodable {
            let channels: [ChatSummary]?
            let readStates: [String: ReadState]?
            let pinnedChannelSlugs: [String]?
            let ignoredPids: [String]?
        }
        // Slipmat may not know yet that the user joins a chat during the request.
        let liveChat = live.chat
        async let currentAccount = try? api.account()
        let reply: Reply = try await API.decode(api.post("chat/bootstrap/", [String: String]()))
        if let currentAccount = await currentAccount { account = currentAccount }
        ignoredPIDs = Set(reply.ignoredPids ?? [])
        let known = allChats
        let current = (reply.channels ?? []).filter { $0.isListed || $0.slug == liveChat?.slug }.map { summary in
            // An open chat view holds its chat, so keep the object.
            let chat = known.first { $0.slug == summary.slug } ?? Chat(summary, store: store)
            chat.update(summary, readState: reply.readStates?[summary.slug])
            chat.removeMessages(from: ignoredPIDs)
            return (chat, isListed: summary.isListed)
        }
        if let liveChat, !current.contains(where: { $0.0 === liveChat }) { live.chatRemoved() }
        let loaded = current.filter { $0.isListed }.map { $0.0 }
        for chat in chats where !loaded.contains(where: { $0.slug == chat.slug }) { store.removeChat(chat.slug) }
        chats = loaded
        pinnedSlugs = reply.pinnedChannelSlugs ?? []
        loadCount += 1
        // The app can have missed an `event.status`, and a new channel can bring another artist.
        events.refresh()
        // It can also have missed a `notification.settings_update`.
        Task { await notificationSettings.load() }
    }

    private func handle(_ frame: URLSessionWebSocketTask.Message) async throws {
        guard case .data(let bytes) = frame,
              case let value = try MessagePack.unpack(bytes).value,
              let event = value["event"]?.stringValue
        else { return }
        let chat = value["channelSlug"]?.stringValue.flatMap { slug in allChats.first { $0.slug == slug } }
        switch event {
        case "chat.message":
            if let chat { try await receive(API.decode(value.json), in: chat) }
        case "chat.message_update":
            // It has only a part of the message.
            if let chat, let id = value["id"]?.stringValue, chat.allMessages.contains(where: { $0.id == id }),
               let messages = try? await history(of: chat, from: id) {
                chat.merge(messages)
            }
        case "live.audience":
            try show(API.decode(value.json))
        case "chat.reaction":
            if let chat, let id = value["messageId"]?.stringValue, let pid = value["pid"]?.stringValue {
                chat.setReaction(value["reaction"]?.stringValue, of: pid, to: id)
            }
        case "chat.read_update":
            struct Update: Decodable {
                let position: ReadPosition
            }
            let update: Update = try API.decode(value.json)
            if let chat { try await apply(update.position, to: chat) }
        case "chat.mute_update":
            chat?.alerts = ChatAlerts(
                isMuted: value["notificationsMuted"]?.boolValue ?? false,
                mentionsOnly: value["mentionsOnly"]?.boolValue ?? false,
                liveOverride: value["liveNotifications"]?.stringValue.flatMap(ChatAlerts.Mode.init(rawValue:)))
        case "chat.pinned_channels_update":
            pinnedSlugs = value["channelSlugs"]?.strings ?? []
        case "presence.list":
            let online = Set(value["pids"]?.strings ?? [])
            // The list does not tell when the people who left it were last seen.
            let left = onlinePIDs.subtracting(online).filter { profiles[$0] != nil }
            onlinePIDs = online
            await loadProfiles(left)
        case "chat.user_profile_update":
            // The profile in the message is the one for strangers, without the names that only friends see.
            guard let pid = value["user"]?["pid"]?.stringValue else { return }
            // Slipmat sends the update once for each chat of the user, and one request is enough.
            if pid == account.pid, value["user"]?["photoUrl"]?.stringValue != account.photoUrl,
               let current = try? await api.account() {
                account = current
            }
            if profiles[pid] != nil { await loadProfiles([pid]) }
        case "chat.user_join", "chat.user_part", "chat.channel_update", "chat.privilege_change", "chat.user_banned",
             "chat.user_unbanned":
            guard let chat, chat.room != nil else { return }
            do {
                try await loadRoom(of: chat)
            } catch {
                // Slipmat refuses this when it is the user who left.
                Log.error("Could not load the members: \(error)")
            }
        case "chat.channel_added", "chat.channel_removed", "chat.refresh":
            try await load()
        case "hype.tick":
            struct Tick: Decodable {
                let eventId: String
                let reactions: [String: Int]
            }
            let tick: Tick = try API.decode(value.json)
            live.hype.receive(tick.reactions, of: tick.eventId)
        case "now_playing.published":
            struct Update: Decodable {
                let eventId: String
                let entry: NowPlaying
            }
            let update: Update = try API.decode(value.json)
            live.nowPlaying.receive(update.entry, of: update.eventId)
        case "now_playing.deleted":
            struct Update: Decodable {
                let eventId: String
                let entryId: String
            }
            let update: Update = try API.decode(value.json)
            live.nowPlaying.remove(update.entryId, of: update.eventId)
        case "poll.updated":
            struct Update: Decodable {
                let poll: Poll
            }
            let update: Update = try API.decode(value.json)
            live.polls.receive(update.poll)
        case "chat.drop":
            struct Update: Decodable {
                let firedAtMs: Double
            }
            guard let chat, chat === live.chat else { return }
            let update: Update = try API.decode(value.json)
            live.receiveDrop(pressedAt: Date(timeIntervalSince1970: update.firedAtMs / 1000))
        case "event.status":
            struct Update: Decodable {
                let payload: Event
            }
            let update: Update = try API.decode(value.json)
            events.receive(update.payload)
            live.receive(update.payload)
        case "event.redirect":
            struct Update: Decodable {
                struct Payload: Decodable {
                    let eventId: String
                    let url: String
                }

                let payload: Payload
            }
            let update: Update = try API.decode(value.json)
            live.redirect(from: update.payload.eventId, to: update.payload.url)
        case "event.archived":
            struct Update: Decodable {
                struct Payload: Decodable {
                    let eventId: String
                    let redirectChannelSlug: String?
                }

                let payload: Payload
            }
            let update: Update = try API.decode(value.json)
            live.archive(update.payload.eventId, chatSlug: update.payload.redirectChannelSlug)
        case "notification.settings_update":
            try notificationSettings.receive(value.json)
        case let event where event.hasPrefix("songrequest."):
            try requests.receive(event, value.json)
        case "chat.command_response":
            let answer: CommandAnswer = try API.decode(value.json)
            guard asked[answer.command]?.isEmpty == false else { return }
            asked[answer.command]?.removeFirst().finish(.success(answer))
        default:
            break
        }
    }

    private func receive(_ message: ChatMessage, in chat: Chat) async throws {
        guard !ignoredPIDs.contains(message.pid) else { return }
        let known = chat.allMessages.first { $0.id == message.id }
        // The chat list counts older messages when it loads.
        let isNew = chat.allMessages.last.map { $0 < message } ?? true
        chat.merge([message])
        if message.isHidden {
            // The hidden message can be the last one in the list, or an unread one.
            if known != nil { try await load() }
        } else if let known {
            // Slipmat adds the mentions some seconds after the message.
            if known.mentions.contains(account.pid) != message.mentions.contains(account.pid) {
                try await loadRoom(of: chat)
            }
        } else if isNew, !message.isSystem, message.pid != account.pid {
            if chat.isAtEnd, !isInBackground {
                saveReadSoon(chat)
            } else {
                chat.countUnread(message)
            }
        }
        if chat.hasHistory { await learnProfiles(of: [message]) }
    }
}

/// Who speaks when the user posts.
extension ChatSession {
    func canPostAsArtist(in chat: Chat) -> Bool {
        account.memberships.contains { $0.postAsArtist && $0.artistSlug == chat.artist?.slug }
    }

    /// The artist in whose name the user posts now, or `nil` if it is their own name.
    func speakingArtist(in chat: Chat) -> ChatArtist? {
        guard let artist = chat.artist, canPostAsArtist(in: chat), !ownNameSlugs.contains(artist.slug) else { return nil }
        return artist
    }

    /// Slipmat does not remember the choice, so this device does.
    func post(asArtist: Bool, in chat: Chat) {
        guard let slug = chat.artist?.slug else { return }
        if asArtist { ownNameSlugs.remove(slug) } else { ownNameSlugs.insert(slug) }
        store.save(ownNameSlugs: ownNameSlugs, of: account.pid)
    }
}

/// The other people, and what the user can do with them.
extension ChatSession {
    /// The channels in which both the user and the person are, as far as the app knows.
    func sharedChannels(with pid: String, _ page: CommunityPage?) -> [Chat] {
        let slugs = Set((page?.channels ?? []).map(\.slug))
        return sortedChats.filter { !$0.isDirect && (slugs.contains($0.slug) || $0.room?.members?.contains(pid) == true) }
    }

    func directChat(with pid: String) -> Chat? {
        chats.first { $0.personPID == pid }
    }

    func profilePage(of pid: String) async throws -> ProfilePage {
        let page: ProfilePage = try await API.decode(api.get("account/profiles/\(pid)/"))
        profiles[pid] = page.profile
        return page
    }

    /// `nil` if the user is not a member of the Slipmat Community, or the person does not show the page to them.
    func communityPage(of nick: String) async throws -> CommunityPage? {
        do {
            return try await API.decode(api.get("account/community/members/\(nick)/"))
        } catch let error as APIError where error.status == 403 || error.status == 404 {
            return nil
        }
    }

    func commonFriends(with pid: String) async throws -> [Friend] {
        struct Reply: Decodable {
            let friends: [Friend]
        }
        let reply: Reply = try await API.decode(api.get("account/friends/common/\(pid)/", query: ["limit": "100"]))
        return reply.friends
    }

    func loadUnknownProfiles(_ pids: [String]) async {
        await loadProfiles(Set(pids).filter { profiles[$0] == nil })
    }

    /// All public channels and all friends, by name.
    func directory() async throws -> ChatDirectory {
        async let channels: [PublicChannel] = API.decode(api.get("chat/channels/"))
        async let friends: [Friend] = API.decode(api.get("account/friends/"))
        return try await ChatDirectory(
            channels: channels.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
            friends: friends.sorted { $0.username.localizedCaseInsensitiveCompare($1.username) == .orderedAscending })
    }

    /// Opens the direct messages with a person, and makes them if there are none.
    func startDirectChat(with pid: String) async throws -> Chat {
        struct Reply: Decodable {
            let channel: ChatSummary
        }
        if let chat = directChat(with: pid) { return chat }
        let reply: Reply = try await API.decode(api.post("chat/dm/start/", ["targetPid": pid]))
        return try await add(reply.channel)
    }

    func join(_ channel: String) async throws -> Chat {
        struct Reply: Decodable {
            let channel: ChatSummary
        }
        let slug = (channel.hasPrefix("#") ? String(channel.dropFirst()) : channel).lowercased()
        if let chat = chat(slug) { return chat }
        guard slug.wholeMatch(of: /[a-z0-9-]+/) != nil else {
            throw Failure(errorDescription: "The name of a channel has only letters, numbers and hyphens, such as #sandbox.")
        }
        let reply: Reply = try await API.decode(api.post("chat/channels/\(slug)/join/", [String: String]()))
        guard reply.channel.flavor != "event" else {
            throw Failure(errorDescription: "Open the event in the Events tab to join its chat.")
        }
        return try await add(reply.channel)
    }

    /// Joins the chat of a live event, also for a member, because Slipmat then tells the others who came. The request in
    /// `join` does not take the long names of these channels.
    private func joinEvent(_ slug: String) async throws -> Chat {
        struct Body: Encodable {
            let currentChannelSlug: String
            let autoJoin = true
            let messageLimit = 1
        }
        struct Reply: Decodable {
            let channels: [ChatSummary]?
        }
        let reply: Reply = try await API.decode(api.post("chat/bootstrap/", Body(currentChannelSlug: slug)))
        if let chat = chat(slug) { return chat }
        guard let summary = reply.channels?.first(where: { $0.slug == slug }) else {
            throw Failure(errorDescription: "Could not open the chat of the event.")
        }
        if summary.isListed { return try await add(summary) }
        let chat = Chat(summary, store: nil)
        chat.update(summary, readState: nil)
        return chat
    }

    private func add(_ summary: ChatSummary) async throws -> Chat {
        if summary.isHidden == true {
            _ = try await api.patch("chat/channels/\(summary.slug)/membership/", ["isHidden": false])
        }
        // Slipmat also tells about the new chat over the socket, which can be faster.
        if let chat = chat(summary.slug) { return chat }
        let chat = Chat(summary, store: store)
        chat.update(summary, readState: nil)
        chats.append(chat)
        return chat
    }

    func askToBeFriends(_ pid: String) async throws {
        _ = try await api.post("account/friends/requests/", ["targetPid": pid])
    }

    func answerFriendRequest(of pid: String, accept: Bool) async throws {
        _ = try await api.post("account/friends/requests/\(accept ? "accept" : "reject")/", ["arg": pid])
    }

    func removeFriend(_ pid: String) async throws {
        _ = try await api.post("account/friends/remove/", ["arg": pid])
    }

    /// Stops the direct messages of a person, and hides their messages in all chats.
    func block(_ pid: String) async throws {
        _ = try await api.post("account/blocks/add/", ["arg": pid])
        await hideMessages(of: pid)
    }

    /// Hides the messages of a person in all chats, only for the user.
    func ignore(_ pid: String) async throws {
        _ = try await api.post("account/ignores/add/", ["arg": pid])
        await hideMessages(of: pid)
    }

    private func hideMessages(of pid: String) async {
        ignoredPIDs.insert(pid)
        for chat in allChats { chat.removeMessages(from: ignoredPIDs) }
        // The unread counts and the last messages of the chats change too. Without a connection, they load later.
        try? await load()
    }

    func unblock(_ pid: String) async throws {
        // Slipmat keeps the hidden messages apart from the block.
        _ = try await api.post("account/blocks/remove/", ["arg": pid])
        try await unignore(pid)
    }

    func unignore(_ pid: String) async throws {
        _ = try await api.post("account/ignores/remove/", ["arg": pid])
        ignoredPIDs.remove(pid)
        // The messages of the person can be anywhere in the history.
        for chat in allChats { chat.markIncomplete() }
        try? await load()
    }
}

/// The commands that Slipmat runs.
extension ChatSession {
    fileprivate static let lostConnection = Failure(
        errorDescription: "The connection to Slipmat is down. Try again in a moment.")

    /// Waits for the answer. Throws if Slipmat refuses the command.
    func ask(_ command: Command, _ arguments: String, in chat: Chat) async throws -> CommandAnswer {
        struct Frame: Encodable {
            let event = "chat.command"
            let command: String
            let channelSlug: String
            let args: String
        }
        guard let socket else { throw Self.lostConnection }
        let frame = try JSONEncoder().encode(Frame(command: command.rawValue, channelSlug: chat.slug, args: arguments))
        let answer = try await withCheckedThrowingContinuation { continuation in
            let waiter = CommandWaiter(continuation)
            asked[command.rawValue, default: []].append(waiter)
            Task {
                do {
                    try await socket.send(.string(String(decoding: frame, as: UTF8.self)))
                } catch {
                    waiter.finish(.failure(Self.lostConnection))
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(10))
                // It stays in `asked`, or a late answer would go to the next command of the same name.
                waiter.finish(.failure(Failure(errorDescription: "Slipmat did not answer. Try again in a moment.")))
            }
        }
        guard answer.status == "success" else { throw Failure(errorDescription: answer.message) }
        return answer
    }

    /// Deletes a message of the user for everyone.
    func delete(_ message: ChatMessage, in chat: Chat) async throws {
        _ = try await api.delete("chat/messages/\(message.id)/")
        chat.remove(message)
    }
}

struct CommandAnswer: Decodable {
    struct Details: Decodable {
        let pid: String?
    }

    let command: String
    let status: String
    let message: String
    let details: Details?
}

@MainActor private final class CommandWaiter {
    private var continuation: CheckedContinuation<CommandAnswer, Error>?

    init(_ continuation: CheckedContinuation<CommandAnswer, Error>) {
        self.continuation = continuation
    }

    /// Only the first call has an effect.
    func finish(_ result: Result<CommandAnswer, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

/// Presence in words.
extension ChatSession {
    func isOnline(_ pid: String) -> Bool {
        isConnected && onlinePIDs.contains(pid)
    }

    func status(of pid: String) -> String {
        if isOnline(pid) { return "online" }
        guard let date = profiles[pid]?.lastSeen.flatMap({ API.date($0) }) else { return "last seen recently" }
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "last seen today at \(time)" }
        if calendar.isDateInYesterday(date) { return "last seen yesterday at \(time)" }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return "last seen \(date.formatted(.dateTime.day().month(.abbreviated)))"
        }
        return "last seen \(date.formatted(.dateTime.day().month(.abbreviated).year()))"
    }

    func status(of chat: Chat) -> String? {
        guard isConnected else { return "connecting…" }
        if let pid = chat.personPID { return status(of: pid) }
        guard let members = chat.room?.members else { return nil }
        let online = members.filter { onlinePIDs.contains($0) }.count
        return "\(members.count) \(members.count == 1 ? "member" : "members")" + (online > 0 ? ", \(online) online" : "")
    }
}

private extension MessagePackValue {
    var json: Data {
        get throws { try JSONSerialization.data(withJSONObject: jsonObject) }
    }

    var strings: [String]? { arrayValue?.compactMap(\.stringValue) }

    private var jsonObject: Any {
        switch self {
        case .bool(let value): value
        case .int(let value): value
        case .uint(let value): value
        case .float(let value): value
        case .double(let value): value
        case .string(let value): value
        case .array(let values): values.map(\.jsonObject)
        case .map(let values):
            Dictionary(uniqueKeysWithValues: values.map { ($0.stringValue ?? "", $1.jsonObject) })
        case .nil, .binary, .extended: NSNull()
        }
    }
}
