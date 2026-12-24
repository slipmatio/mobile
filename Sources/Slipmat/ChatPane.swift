import SwiftUI

/// The messages of a chat and the composer, for the Chat tab and the live page.
struct ChatPane: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    /// Shows the messages in the look of the live page.
    var isLive = false
    var showsHype = false
    /// How much of the messages a header covers.
    var topInset: CGFloat = 0
    /// Whether `topInset` is known.
    var isReady = true
    /// Gets the height of the composer and the hype buttons.
    var composerResized: (CGFloat) -> Void = { _ in }
    let open: (ChatScreen) -> Void
    @State private var problem: String?
    @State private var photo: PhotoItem?
    /// The place in the draft where the user types. See `ComposerField`.
    @State private var caret: Int?

    var body: some View {
        content
            .fullScreenCover(item: $photo) { PhotoViewer(url: $0.url) }
            .task(id: chats.loadCount) { await load() }
    }

    @ViewBuilder private var content: some View {
        #if os(Android)
        // The keyboard must make the list smaller, or it covers the newest messages.
        VStack(spacing: 0) {
            messages
                .closesKeyboardOnTap()
                .overlay(alignment: .bottom) { completions.padding(.top, topInset) }
            composer
        }
        #else
        // For the reason of the stack, see "the keyboard closes when a list gets its first row" in `learnings.md`.
        ZStack { messages }
            .closesKeyboardOnTap()
            .overlay(alignment: .bottom) { completions.padding(.top, topInset) }
            .chatBar { composer }
        #endif
    }

    private var composer: some View {
        VStack(spacing: 0) {
            // For the reason of this stack, see "a text field loses the focus" in `learnings.md`.
            VStack(spacing: 0) {
                if showsHype { HypeBar() }
            }
            MessageComposer(
                chat: chat, caret: $caret, open: open, openPhoto: { photo = PhotoItem(url: $0) },
                openMenu: isLive ? { open(.eventMenu) } : nil, sendsOnReturn: isLive)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { composerResized($0) }
        .onChange(of: chat.draft) {
            if isLive { chats.live.heartbeat.markActivity() }
        }
    }

    /// At most one of them has something to show.
    private var completions: some View {
        ZStack(alignment: .bottom) {
            MentionList(chat: chat, caret: $caret)
            CommandList(chat: chat, caret: $caret)
        }
    }

    @ViewBuilder private var messages: some View {
        if !isReady {
            Color.clear
        } else if chat.hasHistory, !(isLive ? chat.allMessages : chat.messages).isEmpty {
            MessageList(
                chat: chat, isLive: isLive, topInset: topInset, openPhoto: { photo = PhotoItem(url: $0) },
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

    private func load() async {
        problem = nil
        do {
            try await chats.open(chat, withUnread: !isLive)
        } catch {
            problem = error.localizedDescription
        }
    }
}

#if !os(Android)
private extension View {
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
}
#endif
