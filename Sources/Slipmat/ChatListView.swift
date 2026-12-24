import SwiftUI

/// A screen that opens from the chat list. It holds the chat itself, so that the screen of a chat that the user leaves
/// keeps its content while it slides away.
/// For the reason of `Identifiable`, see "a pushed screen shows the screen that was there before" in `learnings.md`.
enum ChatScreen: Hashable, Identifiable {
    case chat(Chat)
    case channelInfo(Chat)
    case profile(pid: String)
    case post(ChatMessage, in: Chat)
    case event(Event)
    case settings
    // These four are about the live event that the user has joined.
    case eventMenu, listeners, eventArtist
    case track(NowPlaying)

    var id: String {
        switch self {
        case .chat(let chat): "chat/\(chat.id)"
        case .channelInfo(let chat): "info/\(chat.id)"
        case .profile(let pid): "profile/\(pid)"
        case .post(let message, _): "post/\(message.id)"
        case .event(let event): "event/\(event.id)"
        case .settings: "settings"
        case .eventMenu: "menu"
        case .listeners: "listeners"
        case .eventArtist: "artist"
        case .track(let entry): "track/\(entry.id)"
        }
    }

    var chat: Chat? {
        switch self {
        case .chat(let chat), .channelInfo(let chat): chat
        case .profile, .post, .event, .settings, .eventMenu, .listeners, .eventArtist, .track: nil
        }
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension [ChatScreen] {
    /// Goes back to a screen that the user came from, so that people and chats that lead to each other do not pile up.
    @MainActor mutating func open(_ screen: ChatScreen) {
        // Without this, the keyboard comes back with the chat later and covers the composer.
        Keyboard.close()
        if let index = firstIndex(of: screen) {
            removeSubrange((index + 1)...)
        } else {
            append(screen)
        }
    }
}

struct ChatScreenView: View {
    let screen: ChatScreen
    let path: [ChatScreen]
    let open: (ChatScreen) -> Void

    var body: some View {
        switch screen {
        case .chat(let chat):
            ChatView(chat: chat, open: open)
                // A tapped notification can put one chat in the place of another.
                .id(chat.slug)
        case .channelInfo(let chat):
            ChannelInfoView(chat: chat) { open(.profile(pid: $0)) }
        case .profile(let pid):
            let isFromDirectChat = path.prefix { $0 != screen }.contains { $0.chat?.personPID == pid }
            ProfileView(pid: pid, isFromDirectChat: isFromDirectChat, open: open)
        case .post(let message, let chat):
            PostView(message: message, chat: chat)
        case .event(let event):
            EventView(event: event)
                .toolbar(.hidden, for: .tabBar)
        case .settings:
            SettingsView()
        case .eventMenu:
            LiveMenu(open: open)
        case .listeners:
            ListenersView { open(.profile(pid: $0)) }
        case .eventArtist:
            LiveArtistView()
        case .track(let entry):
            LiveTrackView(track: entry.track)
        }
    }
}

extension Chat {
    /// Who is in the chat: the channel info, or the profile of the other person in direct messages.
    var infoScreen: ChatScreen { personPID.map { .profile(pid: $0) } ?? .channelInfo(self) }
}

struct ChatListRow: Identifiable {
    let id: String
    let chat: Chat

    static func rows(of chats: [Chat]) -> [ChatListRow] {
        #if os(Android)
        // A list on Android follows its first visible row. With a fixed ID for the first place, the list stays at the
        // top when the pins change.
        chats.enumerated().map { ChatListRow(id: $0 == 0 ? "first chat" : $1.id, chat: $1) }
        #else
        chats.map { ChatListRow(id: $0.id, chat: $0) }
        #endif
    }
}

struct ChatListView: View {
    @Binding var path: [ChatScreen]
    @Environment(Session.self) private var session
    @Environment(ChatSession.self) private var chats
    @State private var search = ""
    @State private var problem: String?

    var body: some View {
        NavigationStack(path: $path) {
            list
                .miniPlayerInset()
                .themedScreen()
                .navigationTitle(chats.isConnected ? "Chats" : "Connecting…")
                .toolbar { accountItem }
                .navigationDestination(for: ChatScreen.self) { screen in
                    ChatScreenView(screen: screen, path: path) { path.open($0) }
                }
        }
        #if os(Android)
        // For the back arrow, which is also on the colors of a live event. The screens set their own tint.
        .tint(.white)
        #endif
        // The user can leave the open chat, here or on another device.
        .onChange(of: chats.loadCount) { path.removeAll { $0.chat.map { chats.chat($0.slug) == nil } == true } }
        .alert("Could not save the change", isPresented: hasProblem) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder private var list: some View {
        let all = chats.sortedChats
        let found = all.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        List {
            ForEach(ChatListRow.rows(of: found)) { row in
                let chat = row.chat
                let isPinned = chats.pinnedSlugs.contains(chat.slug)
                link(to: chat)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowBackground(Theme.background)
                    .listRowSeparator(.hidden, edges: .top)
                    .swipeActions(edge: .leading) {
                        Button {
                            change { try await chats.togglePin(chat) }
                        } label: {
                            SymbolLabel(isPinned ? "Unpin" : "Pin", symbol: isPinned ? "pin.slash.fill" : "pin.fill")
                        }
                        .tint(Theme.accent)
                    }
                    .swipeActions(edge: .trailing) {
                        Button {
                            change { try await chats.toggleMute(chat) }
                        } label: {
                            SymbolLabel(
                                chat.isMuted ? "Unmute" : "Mute",
                                symbol: chat.isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        }
                        .tint(Theme.quietBadge)
                    }
                    // A search can leave out pinned chats, and then the rows do not show their order.
                    .moveDisabled(!isPinned || !search.isEmpty)
            }
            .onMove { source, target in
                change { try await chats.movePins(from: source, to: target) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .animation(.default, value: found.map(\.slug))
        .closesKeyboardOnTap()
        .searchable(text: $search, placement: .alwaysVisible, prompt: "Search")
        .overlay {
            if chats.loadCount == 0 {
                ProgressView()
            } else if found.isEmpty {
                Text(all.isEmpty ? "No chats yet" : "No matching chats")
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private func link(to chat: Chat) -> some View {
        #if os(Android)
        // Skip draws a chevron in a navigation link, and cannot tint a separator.
        Button {
            path.open(.chat(chat))
        } label: {
            ChatRow(chat: chat)
        }
        #else
        // Without `AnyView`, the list draws the move of a dropped row twice.
        AnyView(
            NavigationLink(value: ChatScreen.chat(chat)) {
                ChatRow(chat: chat)
            }
            .navigationLinkIndicatorVisibility(.hidden)
            .listRowSeparatorTint(Theme.line)
        )
        #endif
    }

    @ToolbarContentBuilder private var accountItem: some ToolbarContent {
        #if os(iOS)
        if #available(iOS 26, *) {
            // The avatar is a full button, so it needs no glass around it.
            ToolbarItem(placement: .topBarLeading) {
                accountMenu
                    .padding(.leading, -8)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { accountMenu }
        }
        #else
        ToolbarItem(placement: .topBarLeading) { accountMenu }
        #endif
    }

    private var accountMenu: some View {
        Menu {
            Button("Settings") { path.open(.settings) }
            Button("Sign out") {
                Task { await session.signOut() }
            }
        } label: {
            Avatar(chats.account, size: 36)
        }
        .accessibilityLabel("Account")
    }

    private var hasProblem: Binding<Bool> {
        Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    }

    private func change(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

struct ChatRow: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat

    var body: some View {
        HStack(spacing: 12) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(chat.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if chat.isMuted {
                        Symbol("speaker.slash.fill", size: 11)
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 8)
                    if let last {
                        Text(Self.time(of: last.createdAt))
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.muted)
                    }
                }
                HStack(alignment: .top, spacing: 8) {
                    preview
                        .frame(maxWidth: .infinity, alignment: .leading)
                    status
                        .padding(.top, 2)
                }
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .frame(height: 78)
    }

    private var last: ChatMessage? { chat.messages.last }

    private var avatar: some View {
        ChatAvatar(chat: chat, size: 58)
            .overlay(alignment: .bottomTrailing) {
                if let pid = chat.personPID, chats.onlinePIDs.contains(pid) {
                    Circle()
                        .fill(.green)
                        .frame(width: 13, height: 13)
                        .padding(2.5)
                        .background(Theme.background)
                        .clipShape(Circle())
                }
            }
    }

    /// The sender has a line of its own in a channel, as in Telegram.
    @ViewBuilder private var preview: some View {
        if let last, let sender = sender(of: last) {
            VStack(alignment: .leading, spacing: 1) {
                Text(sender)
                    .foregroundStyle(.white)
                Text(last.summary)
                    .foregroundStyle(Theme.preview)
            }
            .font(.system(size: 15))
            .lineLimit(1)
        } else {
            Text(directPreview)
                .font(.system(size: 15))
                .foregroundStyle(Theme.preview)
                .lineLimit(2, reservesSpace: true)
        }
    }

    private var directPreview: String {
        guard let last else { return "No messages yet" }
        return chat.isDirect && isOwn(last) && !last.isAction ? "You: \(last.summary)" : last.summary
    }

    @ViewBuilder private var status: some View {
        HStack(spacing: 6) {
            if chat.mentionCount > 0 {
                badge("@", color: Theme.accent)
            }
            if chat.unreadCount > 0 {
                // Channels count in grey, because only their mentions alert the user.
                badge("\(chat.unreadCount)", color: chat.isDirect && !chat.isMuted ? Theme.accent : Theme.quietBadge)
            } else if chats.pinnedSlugs.contains(chat.slug) {
                Symbol("pin.fill", size: 13)
                    .foregroundStyle(Theme.muted)
                    .rotationEffect(.degrees(45))
            }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, text.count > 1 ? 6 : 0)
            .frame(minWidth: 21, minHeight: 21)
            .background(color)
            .clipShape(Capsule())
    }

    private func sender(of message: ChatMessage) -> String? {
        if chat.isDirect || message.isSystem || message.isAction { return nil }
        return isOwn(message) ? "You" : message.nick
    }

    private func isOwn(_ message: ChatMessage) -> Bool {
        message.pid == chats.account.pid && !chat.isFromArtist(message)
    }

    private static func time(of date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let days = calendar.dateComponents([.day], from: date, to: .now).day ?? 0
        if days < 6 { return date.formatted(.dateTime.weekday(.wide)) }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return date.formatted(.dateTime.day().month(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

extension SearchFieldPlacement {
    static var alwaysVisible: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .automatic
        #endif
    }
}
