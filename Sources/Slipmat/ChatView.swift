import SwiftUI

struct ChatView: View {
    @Environment(ChatSession.self) private var chats
    @Environment(EventStore.self) private var events
    @Environment(RequestStore.self) private var requests
    let chat: Chat
    let open: (ChatScreen) -> Void
    /// Here and not in the event header, because the event can end while the user is in the requests.
    @State private var requestRoom: RequestRoom?
    @State private var barHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    /// The list needs the height of the header when it opens, to find its place.
    @State private var isMeasured = false

    var body: some View {
        ChatPane(chat: chat, topInset: topInset, isReady: isMeasured, open: open)
            .overlay(alignment: .top) { eventHeader }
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
            .fullScreenCover(item: $requestRoom) { RequestsView(room: $0) }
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

    /// How much of the messages the event covers.
    private var topInset: CGFloat { max(0, headerHeight - barHeight) }

    private var event: Event? { chat.artist.flatMap { events.event(of: $0.slug) } }

    /// Lies over the messages. As an inset of the safe area, it would move them when it comes and goes.
    private var eventHeader: some View {
        ZStack(alignment: .top) {
            if let event, barHeight > 0 {
                EventHeader(event: event, barHeight: barHeight, openPage: { open(.event(event)) }) { requestRoom = $0 }
                    .closesKeyboardOnTap()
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
}

/// What can open or close the song requests of a chat. The rest comes over the socket.
struct RequestSource: Equatable {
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
    @State private var saving = false
    @State private var saved = false
    @State private var problem: ActionProblem?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
                .ignoresSafeArea()
            ZoomablePhoto(url: url, dismiss: { dismiss() })
                .ignoresSafeArea()
            HStack(spacing: 12) {
                Button {
                    saving = true
                    $problem.attempt(orSay: "Could not save photo") {
                        defer { saving = false }
                        try await RemotePhoto.save(url)
                        saved = true
                    }
                } label: {
                    if saving {
                        ProgressView().frame(width: 40, height: 40)
                    } else {
                        icon(saved ? "checkmark" : "arrow.down.to.line")
                    }
                }
                .accessibilityLabel(Text(saved ? "Photo saved" : "Save photo"))
                .disabled(saving || saved)
                Button { dismiss() } label: { icon("xmark") }
                    .accessibilityLabel("Close")
            }
            .buttonStyle(.plain)
            .padding(16)
        }
        .preferredColorScheme(.dark)
        .problemAlert($problem)
    }

    private func icon(_ name: String) -> some View {
        Symbol(name, size: 15)
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(Color.black.opacity(0.5))
            .clipShape(Circle())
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
}
