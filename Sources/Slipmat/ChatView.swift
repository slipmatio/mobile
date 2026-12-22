import SwiftUI

struct ChatView: View {
    @Environment(ChatSession.self) private var chats
    @Environment(EventStore.self) private var events
    @Environment(RequestStore.self) private var requests
    let chat: Chat
    let open: (ChatScreen) -> Void
    @State private var problem: String?
    @State private var photo: PhotoItem?
    /// Here and not in the event header, because the event can end while the user is in the requests.
    @State private var requestRoom: RequestRoom?
    /// The place in the draft where the user types. See `ComposerField`.
    @State private var caret: Int?
    @State private var barHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    /// The list needs the height of the header when it opens, to find its place.
    @State private var isMeasured = false

    var body: some View {
        content
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.top) {
                barHeight = $0
                if event == nil { isMeasured = true }
            }
            .themedScreen()
            // The bar must not cover the picture of the event header, which lies behind it.
            #if os(Android)
            // Always, or the bar covers the picture while the header still fades out. The messages end below the bar.
            .toolbarBackground(.hidden, for: .navigationBar)
            #else
            .toolbarBackground(event == nil ? .automatic : .hidden, for: .navigationBar)
            #endif
            .navigationTitle(Self.barTitle(chat))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { infoButton { ChatTitle(chat: chat) } }
                avatarItem
            }
            .toolbar(.hidden, for: .tabBar)
            .fullScreenCover(item: $photo) { PhotoViewer(url: $0.url) }
            .fullScreenCover(item: $requestRoom) { RequestsView(room: $0) }
            .task(id: chats.loadCount) { await load() }
            .task(id: RequestSource(event: event, loadCount: chats.loadCount)) {
                if let event { await requests.follow(event) }
            }
    }

    private static func barTitle(_ chat: Chat) -> String {
        #if os(Android)
        // The bar shows this next to `ChatTitle`, not instead of it.
        ""
        #else
        chat.name
        #endif
    }

    @ViewBuilder private var content: some View {
        #if os(Android)
        // The keyboard must make the list smaller, or it covers the newest messages.
        VStack(spacing: 0) {
            messages
                .overlay(alignment: .bottom) { completions.padding(.top, topInset) }
            composer
        }
        .overlay(alignment: .top) { eventHeader }
        #else
        // For the reason of the stack, see "the keyboard closes when a list gets its first row" in `learnings.md`.
        ZStack { messages }
            .overlay(alignment: .bottom) { completions.padding(.top, topInset) }
            .chatBar { composer }
            .overlay(alignment: .top) { eventHeader }
        #endif
    }

    /// How much of the messages the event covers.
    private var topInset: CGFloat { max(0, headerHeight - barHeight) }

    private var event: Event? { chat.artist.flatMap { events.event(of: $0.slug) } }

    /// Lies over the messages. As an inset of the safe area, it would move them when it comes and goes.
    private var eventHeader: some View {
        ZStack(alignment: .top) {
            if let event, barHeight > 0 {
                EventHeader(event: event, barHeight: barHeight) { requestRoom = $0 }
                    .transition(.opacity.combined(with: .offset(y: -24)))
                    .id("event")
            }
        }
        // A chat opens with its header in place.
        .animation(isMeasured ? .snappy(duration: 0.35) : nil, value: event)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) {
            headerHeight = $0
            if $0 > 0 { isMeasured = true }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: .top)
    }

    private var composer: some View {
        MessageComposer(chat: chat, caret: $caret, open: open) { photo = PhotoItem(url: $0) }
    }

    /// At most one of them has something to show.
    private var completions: some View {
        ZStack(alignment: .bottom) {
            MentionList(chat: chat, caret: $caret)
            CommandList(chat: chat, caret: $caret)
        }
    }

    @ViewBuilder private var messages: some View {
        if !isMeasured {
            Color.clear
        } else if chat.hasHistory, !chat.messages.isEmpty {
            MessageList(
                chat: chat, topInset: topInset, openPhoto: { photo = PhotoItem(url: $0) },
                openProfile: { open(.profile(pid: $0)) }, openPost: { open(.post($0, in: chat)) })
        } else {
            VStack(spacing: 12) {
                if let problem, !chat.hasHistory {
                    Text(problem)
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        Task { await load() }
                    }
                    .foregroundStyle(Theme.accent)
                } else if chat.hasHistory {
                    Text("No messages yet")
                } else {
                    ProgressView()
                }
            }
            .foregroundStyle(Theme.muted)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ToolbarContentBuilder private var avatarItem: some ToolbarContent {
        #if os(iOS)
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarTrailing) { avatar }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) { avatar }
        }
        #else
        ToolbarItem(placement: .topBarTrailing) { avatar }
        #endif
    }

    private var avatar: some View {
        infoButton { ChatAvatar(chat: chat, size: 38) }
            .accessibilityLabel(Text(chat.isDirect ? "Profile" : "Channel info"))
    }

    private func infoButton(@ViewBuilder label: () -> some View) -> some View {
        Button {
            open(chat.infoScreen)
        } label: {
            label()
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        problem = nil
        do {
            try await chats.open(chat)
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// What can open or close the song requests of a chat. The rest comes over the socket.
private struct RequestSource: Equatable {
    let eventID: String?
    let status: String?
    let hasAnswered: Bool
    let loadCount: Int

    init(event: Event?, loadCount: Int) {
        eventID = event?.id
        status = event?.status
        hasAnswered = event?.interest?.myStatus != nil
        self.loadCount = loadCount
    }
}

struct PhotoItem: Identifiable {
    let url: URL
    /// The same photo in a smaller size, if there is one.
    var thumbnail: URL?
    var id: URL { url }
}

/// The name of the chat, with the presence of its people under it.
struct ChatTitle: View {
    @Environment(ChatSession.self) private var chats
    #if os(Android)
    @Environment(\.windowWidth) private var windowWidth
    #endif
    let chat: Chat

    var body: some View {
        VStack(alignment: Self.alignment, spacing: 0) {
            Text(chat.name)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            if let status = chats.status(of: chat) {
                Text(status)
                    .font(.system(size: 12))
                    .foregroundStyle(chat.personPID.map(chats.isOnline) == true ? Theme.link : Color(hex: 0xC3CEDD))
            }
        }
        .lineLimit(1)
        .titleGlass()
        #if os(Android)
        // Without this, a long name runs under the avatar.
        .frame(maxWidth: windowWidth - 136, alignment: .leading)
        #endif
    }

    private static var alignment: HorizontalAlignment {
        #if os(Android)
        .leading
        #else
        .center
        #endif
    }
}

struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var drag = CGSize.zero

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
                .ignoresSafeArea()
            RemotePhoto(url: url, maxPixels: 4096, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: drag.height)
                .gesture(
                    DragGesture()
                        .onChanged { drag = $0.translation }
                        .onEnded { value in
                            if abs(value.translation.height) > 120 {
                                dismiss()
                            } else {
                                withAnimation { drag = .zero }
                            }
                        }
                )
            Button {
                dismiss()
            } label: {
                Symbol("xmark", size: 15)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.18))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .padding(16)
        }
        .preferredColorScheme(.dark)
    }
}

private extension View {
    /// Keeps the title easy to read over photos, which scroll behind it.
    @ViewBuilder func titleGlass() -> some View {
        #if os(Android)
        self
        #else
        if #available(iOS 26, macOS 26, *) {
            padding(.horizontal, 18)
                .frame(minHeight: 44)
                .glassEffect(.regular, in: .capsule)
        } else {
            self
        }
        #endif
    }

    #if !os(Android)
    /// Puts a bar under the messages, which scroll behind it.
    @ViewBuilder func chatBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26, macOS 26, *) {
            // The avatar in the composer is not glass, so iOS would blur the end of the messages and the completions.
            scrollEdgeEffectHidden(true, for: .bottom)
                .safeAreaBar(edge: .bottom, spacing: 0, content: bar)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) {
                bar().background(Theme.background)
            }
        }
    }
    #endif
}
