import SwiftUI

/// The app after sign-in: one tab for each main part.
struct MainView: View {
    private enum Tab: Hashable {
        case events, chat, community, you
    }

    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    let api: API
    @State var chats: ChatSession
    @State private var push = Push.shared
    #if os(iOS)
    @Namespace private var namespace
    @State private var plainOwnIcon: Image?
    @State private var selectedOwnIcon: Image?
    #endif
    @State private var tab = Tab.chat
    @State private var eventPath: [Event] = []
    @State private var chatPath: [ChatScreen] = []
    @State private var ownPath: [ChatScreen] = []
    @State private var isNewChatOpen = false
    @State private var width = WindowWidthKey.defaultValue
    @State private var focus = MessageFocus()

    var body: some View {
        TabView(selection: $tab) {
            EventsView(path: $eventPath)
                .tabItem { SymbolLabel("Events", symbol: "waveform") }
                .badge(chats.events.live.count)
                .tag(Tab.events)
            ChatListView(path: $chatPath, isNewChatOpen: $isNewChatOpen)
                .tabItem { SymbolLabel("Chat", symbol: "bubble.left.fill") }
                .badge(chats.unreadCount)
                .tag(Tab.chat)
            CommunityView()
                .tabItem { SymbolLabel("Community", symbol: "person.2.fill") }
                .tag(Tab.community)
            SettingsView(path: $ownPath, openChat: show)
                .tabItem { Label { Text("You") } icon: { ownIcon } }
                .tag(Tab.you)
        }
        #if os(iOS)
        .miniPlayerAccessory(isVisible: chats.live.event != nil && !isTabBarHidden, namespace: namespace)
        // The photo can fail to load without a connection.
        .task(id: chats.isConnected ? chats.account.photoUrl : nil) { await drawOwnIcons() }
        #endif
        .tint(Theme.accent)
        #if os(Android)
        .blur(radius: focus.isOpen ? 16 : 0)
        #endif
        .accessibilityHidden(focus.item != nil)
        .overlay {
            if let item = focus.item { FocusedMessage(focus: focus, item: item) }
        }
        .closesKeyboard(trigger: focus.showCount)
        // Before the environment, which the page needs too.
        .fullScreenCover(isPresented: isLivePageOpen, onDismiss: chats.live.pageClosed) {
            LiveView(live: chats.live, openChat: show)
                #if os(iOS)
                .zoomsFromMiniPlayer(namespace: namespace)
                #endif
        }
        .environment(focus)
        .environment(chats)
        .environment(chats.events)
        .environment(chats.requests)
        .environment(chats.live)
        .environment(LivePlayer.shared)
        .environment(\.windowWidth, width)
        // Android cuts a long text without an ellipsis if this is not set.
        .truncationMode(.tail)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .alert("Could not save your RSVP", isPresented: hasRSVPProblem) {
            Button("OK") {}
        } message: {
            Text(chats.events.rsvpProblem ?? "")
        }
        .task(id: scenePhase == .background) {
            if scenePhase != .background { await chats.events.run() }
        }
        .onChange(of: chats.live.nextChatSlug) {
            if chats.live.isPageOpen, let chat = chats.live.nextChatSlug.flatMap(chats.chat) { show(chat) }
        }
        .onChange(of: tab) {
            if tab == .events { chats.events.refresh() }
        }
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await push.start(api) }
        }
        .onChange(
            of: TapState(tap: push.tapped, loadCount: chats.loadCount, isConnected: chats.isConnected), initial: true
        ) {
            openTapped()
        }
        .onChange(of: openChatSlug, initial: true) { push.openChatSlug = openChatSlug }
        .onChange(of: audibleChatSlug) { AudioPlayer.shared.stop() }
        .onChange(of: chats.readTimes, initial: true) { push.removeRead(chats.readTimes) }
        // The saved chats can be older than the last notification, which has set the badge.
        .onChange(of: chats.isConnected ? chats.badgeCount : nil) {
            if chats.isConnected { push.setBadge(chats.badgeCount) }
        }
        .onChange(of: scenePhase == .background) { chats.isInBackground = scenePhase == .background }
        .task(id: staysConnected) {
            guard staysConnected else { return }
            do {
                try await chats.run()
            } catch let error as APIError {
                session.expire(error)
            } catch {}
        }
    }

    #if os(iOS)
    private var isTabBarHidden: Bool {
        switch tab {
        case .chat: !chatPath.isEmpty
        case .you: !ownPath.isEmpty
        case .events, .community: false
        }
    }

    /// iOS shows only plain images in a tab.
    private var ownIcon: Image? { tab == .you ? selectedOwnIcon : plainOwnIcon }

    private func drawOwnIcons() async {
        func draw() {
            func icon(isSelected: Bool) -> Image? {
                AccountIcon(account: chats.account, isSelected: isSelected, size: 30).drawn()?.renderingMode(.original)
            }
            plainOwnIcon = icon(isSelected: false)
            selectedOwnIcon = icon(isSelected: true)
        }
        // The initials, until the photo is here.
        if plainOwnIcon == nil { draw() }
        await Avatar(chats.account, size: 30).prepare()
        draw()
    }
    #else
    /// See `SymbolLabel` for the size.
    private var ownIcon: some View { AccountIcon(account: chats.account, isSelected: tab == .you, size: 19) }
    #endif

    /// The system closes sockets in the background, except while the app plays.
    private var staysConnected: Bool { scenePhase != .background || LivePlayer.shared.isOn }

    private var openChatSlug: String? {
        if scenePhase != .background, chats.live.isPageOpen { return chats.live.chat?.slug }
        guard scenePhase != .background, tab == .chat, case .chat(let chat) = chatPath.last else { return nil }
        return chat.slug
    }

    /// The chat whose audio messages can play. A profile above the chat does not stop them.
    private var audibleChatSlug: String? {
        guard scenePhase != .background, tab == .chat, !chats.live.isPageOpen else { return nil }
        let screen = chatPath.last { if case .chat = $0 { true } else { false } }
        return screen?.chat?.slug
    }

    /// Opens what the user tapped. A chat can take a moment to load after the app starts.
    private func openTapped() {
        guard let tap = push.tapped else { return }
        if let chat = tap.chatSlug.flatMap(chats.chat) {
            show(chat)
        } else if let slug = tap.chatSlug, slug == chats.live.chat?.slug {
            chats.live.isPageOpen = true
        } else if tap.chatSlug == nil || chats.isConnected {
            if let page = tap.page {
                Task { await open(page) }
            }
        } else {
            return
        }
        push.tapped = nil
        isNewChatOpen = false
        if let id = tap.notificationID { push.markRead(id, api) }
    }

    /// Opens an event in the app, and any other page in the browser.
    private func open(_ page: URL) async {
        func event() -> Event? { (chats.events.live + chats.events.upcoming).first { $0.page.path() == page.path() } }
        // The event can be newer than the lists.
        if event() == nil { await chats.events.refresh().value }
        guard let event = event() else {
            openURL(page)
            return
        }
        if event.isOnAir {
            chats.live.open(event, openURL: openURL)
        } else {
            Keyboard.close()
            focus.close()
            chats.live.isPageOpen = false
            tab = .events
            eventPath = [event]
        }
    }

    private func show(_ chat: Chat) {
        Keyboard.close()
        focus.close()
        chats.live.isPageOpen = false
        tab = .chat
        chatPath = [.chat(chat)]
    }

    private var isLivePageOpen: Binding<Bool> {
        Binding(get: { chats.live.isPageOpen }, set: { chats.live.isPageOpen = $0 })
    }

    private var hasRSVPProblem: Binding<Bool> {
        Binding(get: { chats.events.rsvpProblem != nil }, set: { if !$0 { chats.events.rsvpProblem = nil } })
    }
}

/// What decides whether the app can open a notification that the user tapped.
private struct TapState: Equatable {
    let tap: Push.Tap?
    let loadCount: Int
    let isConnected: Bool
}

private struct WindowWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 360
}

extension EnvironmentValues {
    /// For content that needs its size before the layout, such as a card with a photo.
    var windowWidth: CGFloat {
        get { self[WindowWidthKey.self] }
        set { self[WindowWidthKey.self] = newValue }
    }
}
