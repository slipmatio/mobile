import SwiftUI

struct MessageList: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    let openPhoto: (URL) -> Void
    /// The message under the "Unread messages" line. It stays while the user reads.
    @State private var firstUnreadID: String?
    @State private var hasOpened = false
    @State private var isAtEnd: Bool
    @State private var isLoadingOlder = false

    init(chat: Chat, openPhoto: @escaping (URL) -> Void) {
        self.chat = chat
        self.openPhoto = openPhoto
        let unread = chat.messages.first { $0.id == chat.readState?.firstUnreadId }
        _firstUnreadID = State(initialValue: unread?.id)
        _isAtEnd = State(initialValue: unread == nil)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        MessageRow(row: row, chat: chat, openPhoto: openPhoto)
                            // In the row, because `scrollTo` ends at the edge of the row.
                            .padding(.bottom, row.id == chat.messages.last?.id ? 8 : 0)
                            .onAppear { appeared(row.message, proxy) }
                    }
                }
                .padding(.top, 8)
            }
            .chatScrolling(keepsEnd: isAtEnd || isLoadingOlder, isAtEnd: $isAtEnd)
            #if os(Android)
            .onScrollGeometryChange(for: ScrollEnd.self, of: { ScrollEnd($0) }) { old, new in
                if old.height == new.height {
                    isAtEnd = new.isNear
                } else if isAtEnd {
                    // The keyboard makes the list smaller, and covers the newest messages.
                    scrollToEnd(proxy)
                }
            }
            #endif
            .scrollDismissesKeyboard(.interactively)
            .softEdges()
            .overlay(alignment: .bottomTrailing) {
                if !isAtEnd { endButton { scrollToEnd(proxy) } }
            }
            .animation(.easeOut(duration: 0.2), value: isAtEnd)
            .onAppear { scrollToStart(proxy) }
            .onChange(of: chat.messages.last?.id) {
                if isAtEnd || chat.messages.last?.delivery != nil { scrollToEnd(proxy) }
            }
            // A message that fails gets one more line.
            .onChange(of: chat.messages.last?.delivery) {
                if isAtEnd { scrollToEnd(proxy) }
            }
        }
    }

    private var rows: [MessageRow.Item] {
        MessageRow.Item.items(chat.messages, firstUnreadID: firstUnreadID, ownPID: chats.account.pid)
    }

    private func appeared(_ message: ChatMessage, _ proxy: ScrollViewProxy) {
        #if os(Android)
        // The list starts at the oldest message, and `proxy` does nothing before the first row. That row must not load
        // older messages, because new rows above would move the start.
        guard hasOpened else {
            hasOpened = true
            scrollToStart(proxy)
            return
        }
        #endif
        chats.saw(message, in: chat)
        guard chat.olderCursor != nil, !isLoadingOlder, message.id == chat.messages.first?.id else { return }
        isLoadingOlder = true
        Task {
            do {
                try await chats.loadOlder(in: chat)
            } catch {
                Log.error("Could not load older messages: \(error)")
            }
            isLoadingOlder = false
        }
    }

    private func scrollToStart(_ proxy: ScrollViewProxy) {
        guard let startID = firstUnreadID ?? chat.messages.last?.id else { return }
        proxy.scrollTo(startID, anchor: firstUnreadID == nil ? .bottom : .top)
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        // An animated scroll over rows of unknown height stops before the end.
        if let last = chat.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
    }

    private func endButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Symbol("chevron.down", size: 16)
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .glassCircle()
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            if chat.unreadCount > 0 {
                Text("\(chat.unreadCount)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Theme.accent)
                    .clipShape(Capsule())
                    .offset(y: -10)
            }
        }
        .accessibilityLabel("Newest messages")
        .padding(.trailing, 12)
        .padding(.bottom, 10)
    }
}

private extension View {
    /// Starts at the newest message, and reports whether the user is there.
    @ViewBuilder func chatScrolling(keepsEnd: Bool, isAtEnd: Binding<Bool>) -> some View {
        #if os(Android)
        self
        #else
        if #available(iOS 18, macOS 15, *) {
            defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.top, for: .alignment)
                // The distance to the end stays the same when messages come above, and the distance to the top when
                // they come below.
                .defaultScrollAnchor(keepsEnd ? .bottom : .top, for: .sizeChanges)
                .onScrollGeometryChange(for: Bool.self, of: { ScrollEnd($0).isNear }) { isAtEnd.wrappedValue = $1 }
        } else {
            defaultScrollAnchor(.bottom)
        }
        #endif
    }

    @ViewBuilder func softEdges() -> some View {
        #if os(Android)
        self
        #else
        if #available(iOS 26, macOS 26, *) {
            scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            self
        }
        #endif
    }

    @ViewBuilder func glassCircle() -> some View {
        #if os(Android)
        background(Theme.panel).clipShape(Circle())
        #else
        if #available(iOS 26, macOS 26, *) {
            glassEffect(.regular.interactive(), in: .circle)
        } else {
            background(.regularMaterial, in: Circle())
        }
        #endif
    }
}

@available(iOS 18, macOS 15, *)
private struct ScrollEnd: Equatable {
    let isNear: Bool
    let height: CGFloat

    init(_ geometry: ScrollGeometry) {
        isNear = geometry.visibleRect.maxY - geometry.contentInsets.bottom >= geometry.contentSize.height - 60
        height = geometry.containerSize.height
    }
}
