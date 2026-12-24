import SwiftUI

/// The page of the event that the user has joined. It only shows the player, so the sound goes on when it closes.
struct LiveView: View {
    let live: LiveStore
    /// Opens a chat in the Chat tab.
    let openChat: (Chat) -> Void
    private let player = LivePlayer.shared
    @Environment(\.openURL) private var openURL
    /// The title over a video on the full screen.
    @State private var showsTitle = true
    @AppStorage("showsChatInLandscape") private var showsWideChat = false
    /// A profile or another screen that the user opened from the chat.
    @State private var screen: ChatScreen?
    @Environment(ChatSession.self) private var chats
    @Environment(RequestStore.self) private var requests
    @State private var requestRoom: RequestRoom?
    @State private var problem: ActionProblem?
    @State private var composerHeight: CGFloat = 0
    #if os(Android)
    @State private var isLandscape = false
    @State private var isKeyboardOpen = false
    #endif

    var body: some View {
        GeometryReader { geometry in
            let isWide = isWide(geometry)
            ZStack {
                switch live.stage {
                case .refused, .failed: refusalPage
                default: page(geometry, isWide: isWide)
                }
            }
            // Not beside the other sheet, because a view can have only one on Android.
            .sheet(item: $requestRoom) { room in
                RequestsView(room: room)
                    #if os(Android)
                    // Skip draws the handle above the sheet.
                    .presentationDragIndicator(.hidden)
                    #endif
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { backdrop }
            #if os(Android)
            .background { ComposeView { SystemBars(isHidden: isWide) } }
            .background {
                ComposeView {
                    WindowState { isLandscape, isKeyboardOpen in
                        self.isLandscape = isLandscape
                        self.isKeyboardOpen = isKeyboardOpen
                    }
                }
            }
            #else
            .statusBarHidden(isWide)
            .persistentSystemOverlays(isWide ? .hidden : .automatic)
            #endif
            .task(id: "\(isWide) \(showsTitle)") {
                guard isWide, showsTitle else { return }
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { withAnimation { showsTitle = false } }
            }
        }
        .overlay {
            FloatersView(floaters: live.hype.floaters)
                .ignoresSafeArea()
        }
        .overlay {
            DropOverlay(drop: live.drop)
                .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .task(id: RequestSource(event: live.event, loadCount: chats.loadCount)) {
            if let event = live.event { await requests.follow(event) }
        }
        .task(id: "\(live.event?.artist.slug ?? "") \(chats.loadCount)") {
            if let artist = live.event?.artist { try? await chats.follows.load(artist.slug) }
        }
        .problemAlert($problem)
        .sheet(item: $screen) { LiveScreens(first: $0, openChat: show) }
    }

    // The keyboard makes the page smaller, and it must not look like a landscape page then.
    private func isWide(_ geometry: GeometryProxy) -> Bool {
        #if os(Android)
        isLandscape
        #else
        geometry.size.width > geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
        #endif
    }

    private func isTyping(_ geometry: GeometryProxy) -> Bool {
        #if os(Android)
        isKeyboardOpen
        #else
        // Without a keyboard, the inset is only as high as the home indicator.
        geometry.safeAreaInsets.bottom > 120
        #endif
    }

    // The stacks around the video are always there. Skip makes the video again if a view before it comes or goes.
    private func page(_ geometry: GeometryProxy, isWide: Bool) -> some View {
        let insets = geometry.safeAreaInsets
        let isTyping = isTyping(geometry)
        let hidesStage = !isWide && isTyping
        // Always a number: Android keeps the space of a `maxHeight` after it is gone.
        let height = isWide
            ? geometry.size.height + insets.top + insets.bottom : hidesStage ? 0 : geometry.size.width * 9 / 16
        let chatWidth = min(360, geometry.size.width * 0.42)
        #if os(Android)
        // With the keyboard, the bottom inset is free space.
        let chatHeight = geometry.size.height + (isKeyboardOpen ? insets.bottom : 0)
        #else
        let chatHeight = geometry.size.height
        #endif
        return HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    if !isWide { titleBar(isWide: false) }
                }
                .closesKeyboardOnTap()
                stage(insets, isWide: isWide)
                    .closesKeyboardOnTap()
                    .frame(height: height)
                    .opacity(hidesStage ? 0 : 1)
                VStack(spacing: 0) {
                    if !isWide {
                        VStack(spacing: 0) {
                            if !hidesStage, let artist = live.event?.artist {
                                LiveStrip(live: live, artist: artist, problem: $problem, open: show)
                                    .environment(\.windowWidth, geometry.size.width)
                            }
                        }
                        chat(isTyping: isTyping)
                            .environment(\.windowWidth, geometry.size.width)
                    }
                }
                .overlay {
                    if !isWide { pollCard(isTyping: isTyping) }
                }
            }
            VStack(spacing: 0) {
                if isWide, showsWideChat {
                    chat(isTyping: isTyping)
                        .overlay { pollCard(isTyping: isTyping) }
                        .environment(\.windowWidth, chatWidth)
                        .frame(width: chatWidth, height: chatHeight)
                        // The colors of the rows would run into the safe area.
                        .clipped()
                        .padding(.top, insets.top)
                        .padding(.trailing, insets.trailing)
                        .background(Color.black.opacity(0.35))
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if isWide, !showsWideChat {
                PollLayer(polls: live.polls, isSmall: live.polls.isSmall, problem: $problem)
                    .frame(width: min(360, geometry.size.width * 0.5))
                    .padding(.top, insets.top + 62)
                    .padding(.leading, insets.leading + 16)
                    .padding(.bottom, insets.bottom + 12)
            }
        }
        .ignoresSafeArea(edges: isWide ? .all : [])
    }

    private func stage(_ insets: EdgeInsets, isWide: Bool) -> some View {
        LiveStage(live: live, player: player)
            .frame(maxWidth: .infinity)
            .onTapGesture {
                if isWide { withAnimation { showsTitle.toggle() } }
            }
            .overlay(alignment: .top) {
                if isWide, showsTitle || live.stage != .video {
                    titleBar(isWide: true)
                        .padding(.top, insets.top)
                        .padding(.leading, insets.leading)
                        .padding(.trailing, showsWideChat ? 0 : insets.trailing)
                        .padding(.bottom, 24)
                        .background {
                            LinearGradient(
                                colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                        }
                }
            }
    }

    /// Over everything between the video and the composer. The bar is in `chat`, below the strip.
    private func pollCard(isTyping: Bool) -> some View {
        PollLayer(polls: live.polls, isSmall: live.polls.isSmall || isTyping, hasBar: false, problem: $problem)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, composerHeight + 8)
    }

    private func chat(isTyping: Bool) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                if !isTyping { LiveChatBar(live: live) { requestRoom = $0 } }
            }
            ZStack { messages(isTyping: isTyping) }
                .overlay {
                    PollLayer(
                        polls: live.polls, isSmall: live.polls.isSmall || isTyping, hasCard: false, problem: $problem
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                }
        }
    }

    @ViewBuilder private func messages(isTyping: Bool) -> some View {
        if let chat = live.chat {
            let hasPollBar = live.polls.visible != nil && (live.polls.isSmall || isTyping)
            ChatPane(
                chat: chat, isLive: true, showsHype: live.takesHype && !isTyping,
                topInset: hasPollBar ? PollBar.height + 8 : 0, composerResized: { composerHeight = $0 }, open: show
            )
                .id(chat.slug)
        } else {
            VStack(spacing: 12) {
                if let problem = live.chatProblem {
                    Text(problem)
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        Task { await live.joinChat() }
                    }
                    .foregroundStyle(Theme.accent)
                } else {
                    ProgressView()
                }
            }
            .foregroundStyle(Theme.muted)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func show(_ screen: ChatScreen) {
        Keyboard.close()
        if case .chat(let chat) = screen {
            self.screen = nil
            openChat(chat)
        } else {
            self.screen = screen
        }
    }

    private func titleBar(isWide: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                live.isPageOpen = false
            } label: {
                Symbol("chevron.down", size: 17)
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .glassCircle()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            Text(live.event?.title ?? "")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            airStatus
            if isWide {
                if let artist = live.event?.artist { FollowButton(artist: artist, problem: $problem) }
                Button {
                    withAnimation(.snappy(duration: 0.3)) { showsWideChat.toggle() }
                } label: {
                    Symbol("bubble.left.fill", size: 17)
                        .foregroundStyle(showsWideChat ? Theme.link : .white)
                        .frame(width: 42, height: 42)
                        .glassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(showsWideChat ? "Hide chat" : "Show chat"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var airStatus: some View {
        switch live.stage {
        case .warmup:
            LiveBadge(isWarmup: true, font: .system(size: 11, weight: .heavy))
        case .hold:
            Text("ON HOLD")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(.black)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.warning)
                .clipShape(Capsule())
        case .video:
            if let start = live.event?.startTime {
                HStack(spacing: 7) {
                    LiveBars()
                    Ticking(since: start) { now in
                        Text(Self.airTime(since: start, now))
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    }
                }
                .foregroundStyle(Color(hex: 0xFF5C7C))
                .accessibilityLabel("Time on air")
            } else {
                LiveBadge(isWarmup: live.event?.isWarmup == true, font: .system(size: 11, weight: .heavy))
            }
        case .joining, .ended, .refused, .failed:
            EmptyView()
        }
    }

    private static func airTime(since start: Date, _ now: Date) -> String {
        let time = Duration.seconds(max(0, Int(now.timeIntervalSince(start))))
        return time.formatted(.time(pattern: time < .seconds(3600) ? .minuteSecond : .hourMinuteSecond))
    }

    private var backdrop: some View {
        ZStack {
            Theme.background
            if let event = live.event {
                // Quiet, because the chat lies over it.
                EventBackdrop(event: event, zoom: 3.6)
                    .opacity(0.4)
            }
        }
        .clipped()
        .ignoresSafeArea()
    }

    private var refusalPage: some View {
        VStack(spacing: 0) {
            titleBar(isWide: false)
            VStack(spacing: 0) {
                switch live.stage {
                case .refused(.ticket):
                    Notice(
                        "Get a ticket to join", "This event is only for ticket holders. Listen to it on the website.",
                        symbol: "lock.fill"
                    ) {
                        button("Open website") { openURL(live.page) }
                    }
                case .failed(let problem):
                    Notice("Could not join the event", problem, symbol: "exclamationmark.circle.fill") {
                        button("Try again") { live.retry() }
                    }
                case .refused(.removed):
                    Notice(
                        "You are no longer in this event", "You have left its chat, or an admin removed you.",
                        symbol: "lock.fill"
                    ) {
                        button("Close") { live.isPageOpen = false }
                    }
                default:
                    Notice(
                        "This event is not available", "It is over, or you do not have access to it.",
                        symbol: "lock.fill"
                    ) {
                        button("Close") { live.isPageOpen = false }
                    }
                }
            }
            .multilineTextAlignment(.center)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .eventButton(isWide: false, color: Theme.accent, minHeight: 44)
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }
}

/// The first page of `LiveStrip`.
struct LiveArtistStrip: View {
    @Environment(ChatSession.self) private var chats
    let artist: Event.Artist
    @Binding var problem: ActionProblem?
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Avatar(
                        photoURL: artist.photo, initials: Avatar.initials(of: artist.name), colorKey: artist.slug,
                        size: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(artist.name)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                        if chats.follows.isFollowing(artist.slug) == true {
                            HStack(spacing: 4) {
                                Symbol("checkmark", size: 10)
                                Text("Following")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(Theme.muted)
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(.plain)
            FollowButton(artist: artist, problem: $problem)
        }
        .padding(.horizontal, 16)
    }
}

/// What the chat is about, the hype of everyone, and the way to the song requests.
struct LiveChatBar: View {
    @Environment(RequestStore.self) private var requests
    let live: LiveStore
    let openRequests: (RequestRoom) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let event = live.event, live.stage == .video || live.stage == .warmup {
                let room = requests.openRoom(of: event)
                let topic = live.chat?.room?.topic ?? ""
                if room != nil || live.takesHype || !topic.isEmpty {
                    content(topic, room)
                }
            }
        }
    }

    private func content(_ topic: String, _ room: RequestRoom?) -> some View {
        HStack(spacing: 12) {
            Text(topic)
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            if live.takesHype {
                HStack(spacing: 4) {
                    Text(live.hype.total.formatted())
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Text("HYPE")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.muted)
                }
                .fixedSize()
            }
            if let room {
                Button {
                    openRequests(room)
                } label: {
                    HStack(spacing: 6) {
                        Symbol("music.note", size: 12)
                        Text("Requests")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .fixedSize()
                    .eventButton(isWide: false, color: .white.opacity(0.18), minHeight: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Request songs")
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .frame(minHeight: 46)
        .background(Color.black.opacity(0.55))
    }
}

/// The screens that the user opens from the chat of an event. The first one is not a chat.
struct LiveScreens: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windowWidth) private var windowWidth
    let first: ChatScreen
    let openChat: (ChatScreen) -> Void
    @State private var path: [ChatScreen] = []

    var body: some View {
        NavigationStack(path: $path) {
            ChatScreenView(screen: first, path: [], open: open)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Symbol("xmark", size: 15)
                        }
                        .accessibilityLabel("Close")
                    }
                }
                .navigationDestination(for: ChatScreen.self) { screen in
                    ChatScreenView(screen: screen, path: [first] + path, open: open)
                }
        }
        .presentationDetents([detent])
        #if os(Android)
        // Skip draws the handle above the sheet.
        .presentationDragIndicator(.hidden)
        .tint(.white)
        #endif
        .preferredColorScheme(.dark)
    }

    private var detent: PresentationDetent {
        guard path.isEmpty else { return .large }
        return switch first {
        case .eventMenu: .height(LiveMenu.height)
        case .track: .height(LiveTrackView.height(windowWidth))
        default: .large
        }
    }

    private func open(_ screen: ChatScreen) {
        if case .chat = screen {
            openChat(screen)
        } else if screen == first {
            path = []
        } else {
            path.open(screen)
        }
    }
}

/// The video, or what the listener sees in its place.
struct LiveStage: View {
    let live: LiveStore
    let player: LivePlayer

    var body: some View {
        ZStack {
            Color.black
            if player.event != nil { LiveVideo(stream: player.stream) }
            // Each child has an ID, because Skip fades the children of a stack only then.
            ZStack {
                switch live.stage {
                case .joining:
                    waiting("Connecting…")
                        .background { photo }
                        .transition(.opacity)
                        .id("joining")
                case .warmup:
                    warmup
                        .transition(.opacity)
                        .id("warmup")
                case .video:
                    playback
                        .transition(.opacity)
                        .id("playback")
                case .hold:
                    hold
                        .transition(.opacity)
                        .id("hold")
                case .ended:
                    ended
                        .transition(.opacity)
                        .id("ended")
                case .refused, .failed:
                    EmptyView()
                }
            }
            .animation(.easeInOut(duration: 0.5), value: live.stage)
            DropTitle(drop: live.drop)
        }
        .clipped()
        #if !os(Android)
        .contentShape(Rectangle())
        #endif
    }

    @ViewBuilder private var playback: some View {
        switch player.state {
        case .playing:
            Color.clear
        case .paused:
            Button {
                player.play()
            } label: {
                Symbol("play.fill", size: 30)
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(Color.black.opacity(0.55))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play")
        case .loading:
            waiting("Connecting…")
        case .reconnecting:
            waiting("Reconnecting…")
        }
    }

    private func waiting(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
                .tint(.white)
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
        }
        .padding(18)
        .background(Color.black.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var warmup: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let event = live.event {
                Ticking(since: event.scheduledTime ?? .now) { now in
                    Text(event.scheduledTime == nil ? "Starting soon" : event.startsAt(now))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)
                }
                Text("The music starts here by itself.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color(hex: 0xD0DBEA))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background {
            ZStack {
                photo
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    private var hold: some View {
        VStack(spacing: 8) {
            Symbol("exclamationmark.triangle.fill", size: 26)
                .foregroundStyle(.black)
                .frame(width: 48, height: 48)
                .background(Theme.warning)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            Text("Technical hold")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 4)
            Text(reason)
                .font(.system(size: 15))
                .foregroundStyle(Color(hex: 0xE8DCC4))
                .lineLimit(4)
                .minimumScaleFactor(0.8)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [Color(hex: 0x3A2A0A), Color(hex: 0x14100A)], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottom) { Theme.warning.frame(height: 2) }
    }

    private var reason: String {
        guard let reason = live.event?.technicalHoldReason, !reason.isEmpty else {
            return "The artist is fixing a technical issue. The show will continue shortly."
        }
        return reason
    }

    private var ended: some View {
        VStack(spacing: 6) {
            if let event = live.event {
                Text(event.isCancelled ? "This event was cancelled" : "Thanks for listening")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                Text("\(event.title) by \(event.artist.name)")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.preview)
                    .lineLimit(2)
            }
            // The sound stops seconds after the artist does.
            if player.event != nil, player.state == .playing {
                HStack(spacing: 7) {
                    LiveBars()
                    Text("Playing the last moments")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.14))
                .clipShape(Capsule())
                .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if let event = live.event { EventBackdrop(event: event) }
        }
    }

    private var photo: some View {
        Color.black
            .overlay {
                if let url = live.event?.photo {
                    RemotePhoto(url: url, maxPixels: 1200)
                        .allowsHitTesting(false)
                }
            }
            .clipped()
    }
}

/// Makes its content again each second after `date`. Skip has no `TimelineView`.
struct Ticking<Content: View>: View {
    let date: Date
    let content: (Date) -> Content
    @State private var now = Date.now

    init(since date: Date, @ViewBuilder content: @escaping (Date) -> Content) {
        self.date = date
        self.content = content
    }

    var body: some View {
        content(now)
            .task(id: date) {
                while !Task.isCancelled {
                    now = .now
                    let part = now.timeIntervalSince(date).truncatingRemainder(dividingBy: 1)
                    try? await Task.sleep(for: .seconds(part < 0 ? -part : 1 - part))
                }
            }
    }
}
