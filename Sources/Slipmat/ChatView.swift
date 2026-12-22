import SwiftUI

struct ChatView: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    let open: (ChatScreen) -> Void
    @State private var problem: String?
    @State private var photo: PhotoItem?
    /// The place in the draft where the user types. See `ComposerField`.
    @State private var caret: Int?

    var body: some View {
        content
            .themedScreen()
            .navigationTitle(Self.barTitle(chat))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { infoButton { ChatTitle(chat: chat) } }
                avatarItem
            }
            .toolbar(.hidden, for: .tabBar)
            .fullScreenCover(item: $photo) { PhotoViewer(url: $0.url) }
            .task(id: chats.loadCount) { await load() }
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
                .overlay(alignment: .bottom) { completions }
            composer
        }
        #else
        // For the reason of the stack, see "the keyboard closes when a list gets its first row" in `learnings.md`.
        ZStack { messages }
            .overlay(alignment: .bottom) { completions }
            .chatBar { composer }
        #endif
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
        if chat.hasHistory, !chat.messages.isEmpty {
            MessageList(
                chat: chat, openPhoto: { photo = PhotoItem(url: $0) }, openProfile: { open(.profile(pid: $0)) },
                openPost: { open(.post($0)) })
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

struct PhotoItem: Identifiable {
    let url: URL
    /// The same photo in a smaller size, if there is one.
    var thumbnail: URL?
    var id: URL { url }
}

/// The name of the chat, with the presence of its people under it.
struct ChatTitle: View {
    @Environment(ChatSession.self) private var chats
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
            safeAreaBar(edge: .bottom, spacing: 0, content: bar)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) {
                bar().background(Theme.background)
            }
        }
    }
    #endif
}
