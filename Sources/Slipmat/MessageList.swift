import SwiftUI

struct MessageList: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    /// See `ChatPane`.
    let isLive: Bool
    /// How much of the top of the list is behind the header.
    let topInset: CGFloat
    let openPhoto: (URL) -> Void
    let openProfile: (_ pid: String) -> Void
    let openPost: (ChatMessage) -> Void
    @State private var problem: ActionProblem?
    /// The message under the "Unread messages" line. It stays while the user reads.
    @State private var firstUnreadID: String?
    @State private var hasOpened = false
    /// The message of `startID` has been on screen.
    @State private var hasReachedStart = false
    @State private var isAtEnd: Bool
    /// The list opened at the "Unread messages" line, and nothing has scrolled it since. New messages first come in
    /// below a list that is at its end, so without this the list goes back there.
    @State private var holdsUnread: Bool
    @State private var isScrolling = false
    /// The user scrolls toward the newest message. Only Android reports it.
    @State private var isReturning = false
    @State private var isLoadingOlder = false
    @State private var jumpID: String?
    /// The part of `topInset` that moves all rows, so that the "Unread messages" line is below the header when the list
    /// opens. A header must not move the messages that the user reads, so the rest only adds space above the first row.
    @State private var openingInset: CGFloat
    /// `topInset`, a moment later. See `isInsetChanging`.
    @State private var shownInset: CGFloat
    /// The list keeps its distance to the end, so that the space above the first row does not move the others. This must
    /// be set before the space changes.
    @State private var isInsetChanging = false
    /// The list is at its end if the distance is not larger.
    private static let endMargin: CGFloat = 60

    init(
        chat: Chat, isLive: Bool, topInset: CGFloat, openPhoto: @escaping (URL) -> Void,
        openProfile: @escaping (_ pid: String) -> Void, openPost: @escaping (ChatMessage) -> Void
    ) {
        self.chat = chat
        self.isLive = isLive
        self.topInset = topInset
        self.openPhoto = openPhoto
        self.openProfile = openProfile
        self.openPost = openPost
        let unread = isLive ? nil : chat.messages.first { $0.id == chat.readState?.firstUnreadId }
        _firstUnreadID = State(initialValue: unread?.id)
        _isAtEnd = State(initialValue: unread == nil)
        _holdsUnread = State(initialValue: unread != nil)
        _openingInset = State(initialValue: unread == nil ? 0 : topInset)
        _shownInset = State(initialValue: topInset)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        content(of: row)
                            // In the row, because `scrollTo` ends at the edge of the row.
                            .padding(.bottom, row.id == messages.last?.id ? 8 : 0)
                            .padding(.top, row.id == messages.first?.id ? max(0, shownInset - openingInset) : 0)
                            .onAppear { appeared(row.message, proxy) }
                            .task(id: row.id == messages.first?.id) { await loadOlder(from: row.message) }
                    }
                }
                .padding(.top, 8)
            }
            .chatScrolling(
                opensAtEnd: firstUnreadID == nil,
                keepsEnd: isAtEnd && !holdsUnread || isLoadingOlder || isInsetChanging, isScrolling: $isScrolling
            ) { distance in
                // The end also moves when rows get their real heights and when bars, the keyboard or a new line in the
                // composer come in.
                if isScrolling { holdsUnread = false }
                #if !os(Android)
                if holdsUnread, hasReachedStart, distance <= 1 {
                    holdsUnread = false
                    isAtEnd = true
                }
                #endif
                if isScrolling || holdsUnread || !isAtEnd {
                    // On Android, a new message is first below the end. It must not stop a user who scrolls back to the
                    // end of a busy chat.
                    isAtEnd = distance <= Self.endMargin || isAtEnd && isReturning
                } else if abs(distance) > 1 {
                    scrollToEnd(proxy)
                }
            }
            #if os(Android)
            .composeModifier {
                UserScroll { isUp in
                    if !isScrolling { isScrolling = true }
                    if isReturning == isUp { isReturning = !isUp }
                } onEnd: {
                    // The system refuses each scroll of the app while a finger moves the list.
                    if isReturning, isAtEnd { scrollToEnd(proxy) }
                    isScrolling = false
                    isReturning = false
                }
            }
            #endif
            .contentMargins(.top, openingInset)
            .task(id: topInset) {
                guard shownInset != topInset else { return }
                isInsetChanging = true
                try? await Task.sleep(for: .milliseconds(20))
                shownInset = topInset
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled { isInsetChanging = false }
            }
            .scrollDismissesKeyboard(.immediately)
            .softEdges()
            .overlay(alignment: .bottomTrailing) {
                ZStack {
                    if !isAtEnd { endButton { scrollToEnd(proxy) } }
                }
                .animation(.easeOut(duration: 0.2), value: isAtEnd)
            }
            .onChange(of: isScrolling) {
                if isLive { chats.live.heartbeat.markActivity() }
            }
            .onAppear {
                if !hasReachedStart { scrollToStart(proxy) }
            }
            .task(id: jumpID) {
                if let jumpID { await loadOriginal(jumpID) }
            }
            .onChange(of: loadedOriginal) {
                guard let id = loadedOriginal else { return }
                jumpID = nil
                holdsUnread = false
                isAtEnd = false
                proxy.scrollTo(id, anchor: .center)
            }
            .onAppear { reportEnd() }
            .onDisappear { chats.setAtEnd(false, of: chat) }
            .onChange(of: showsEnd) { reportEnd() }
            .onChange(of: messages.last?.id) {
                if isAtEnd || messages.last?.delivery != nil { scrollToEnd(proxy) }
            }
            // The unread messages can come after the list opens, below or above the saved ones.
            .onChange(of: chat.gapID) { goToUnread(proxy) }
            .onChange(of: messages.first?.id) { goToUnread(proxy) }
            // A message that fails gets one more line, and Slipmat adds cards some seconds after the message.
            .onChange(of: messages) {
                if isAtEnd { scrollToEnd(proxy) }
            }
        }
        .problemAlert($problem)
    }

    private func react(_ reaction: Reaction, to message: ChatMessage) {
        $problem.attempt(orSay: "Could not save your reaction") {
            try await chats.toggle(reaction, on: message, in: chat)
        }
    }

    /// The user sees the newest message, and the list does not go to an unread one next. See `goToUnread`.
    private var showsEnd: Bool {
        // The live page can cover a chat of the Chat tab.
        guard isAtEnd, !holdsUnread, isLive || !chats.live.isPageOpen else { return false }
        guard !isLive, let id = chat.readState?.firstUnreadId else { return true }
        return chat.gapID == nil && chat.messages.contains { $0.id == id }
    }

    private func reportEnd() { chats.setAtEnd(showsEnd, of: chat) }

    private var messages: [ChatMessage] { isLive ? chat.allMessages : chat.messages }

    private var rows: [MessageRow.Item] {
        let ownPID = chats.account.pid
        if isLive { return messages.map { MessageRow.Item(message: $0, isOwn: $0.pid == ownPID) } }
        return MessageRow.Item.items(of: chat, firstUnreadID: firstUnreadID, ownPID: ownPID)
    }

    /// In a stack, so that each row is one view.
    private func content(of row: MessageRow.Item) -> some View {
        VStack(spacing: 0) {
            if isLive {
                LiveMessageRow(
                    row: row, chat: chat, openPhoto: openPhoto, openProfile: openProfile,
                    openPost: { openPost(row.message) })
            } else {
                MessageRow(
                    row: row, chat: chat, openPhoto: openPhoto, openProfile: openProfile, openPost: openPost,
                    react: react, jump: { jumpID = $0 })
            }
        }
    }

    /// The message where the list opens.
    private var startID: String? { firstUnreadID ?? messages.last?.id }

    private func appeared(_ message: ChatMessage, _ proxy: ScrollViewProxy) {
        if message.id == startID, !hasReachedStart {
            hasReachedStart = true
            #if !os(Android)
            // The first scroll uses estimated row heights. Once the row exists, align it or the end if it fits.
            if holdsUnread {
                if isAtEnd { scrollToEnd(proxy) } else { scrollToStart(proxy) }
            }
            #endif
        }
        #if os(Android)
        // The list starts at the oldest message, and `proxy` does nothing before the first row.
        guard hasOpened else {
            hasOpened = true
            scrollToStart(proxy)
            return
        }
        #else
        // A message that arrives while the list is still can be on screen behind the composer.
        guard isAtEnd || holdsUnread || isScrolling else { return }
        #endif
        chats.saw(message, in: chat)
    }

    private var loadedOriginal: String? {
        guard let jumpID, messages.contains(where: { $0.id == jumpID }) else { return nil }
        return jumpID
    }

    private func loadOriginal(_ id: String) async {
        do {
            while !Task.isCancelled, jumpID == id, loadedOriginal == nil {
                guard chat.olderCursor != nil else { throw Failure(errorDescription: "Message unavailable.") }
                try await chats.loadOlder(in: chat)
            }
        } catch {
            guard !Task.isCancelled else { return }
            jumpID = nil
            problem = ActionProblem(title: "Could not open message", reason: error.localizedDescription)
        }
    }

    private func loadOlder(from message: ChatMessage) async {
        guard message.id == messages.first?.id else { return }
        // While the list opens, it shows the oldest row for a moment. The task ends when the row goes off screen, but
        // on a slow device the wait can end first.
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled, hasReachedStart, chat.olderCursor != nil, !isLoadingOlder, jumpID == nil else { return }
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

    private func goToUnread(_ proxy: ScrollViewProxy) {
        guard !isLive, chat.gapID == nil, isAtEnd, let id = chat.readState?.firstUnreadId,
              chat.messages.contains(where: { $0.id == id })
        else { return }
        firstUnreadID = id
        holdsUnread = true
        // The messages change at the same time, and must not take the list back to its end.
        isAtEnd = false
        // At once, because the next update of the view can come after `ChatSession` saves the read position.
        reportEnd()
        scrollToStart(proxy)
    }

    private func scrollToStart(_ proxy: ScrollViewProxy) {
        guard let startID else { return }
        proxy.scrollTo(startID, anchor: firstUnreadID == nil ? .bottom : .top)
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        holdsUnread = false
        #if os(Android)
        // The scroll starts some frames later. Until then, new messages must not turn this off again.
        isAtEnd = true
        // The scroll stops a fling, which then has no `onEnd`.
        isScrolling = false
        #endif
        // An animated scroll over rows of unknown height stops before the end.
        if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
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
                    // The button is not as wide as a long number.
                    .fixedSize()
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
    /// Reports the distance to the newest message each time it changes. For the reason of `opensAtEnd`, see
    /// "`ScrollViewProxy.scrollTo` does nothing, or stops at the wrong place" in `learnings.md`.
    @ViewBuilder func chatScrolling(
        opensAtEnd: Bool, keepsEnd: Bool, isScrolling: Binding<Bool>, onMove: @escaping (_ distance: CGFloat) -> Void
    ) -> some View {
        #if os(Android)
        onScrollGeometryChange(for: CGFloat.self, of: \.distanceToEnd) { onMove($1) }
        #else
        if #available(iOS 18, macOS 15, *) {
            defaultScrollAnchor(opensAtEnd ? .bottom : .top, for: .initialOffset)
                .defaultScrollAnchor(.top, for: .alignment)
                // The distance to the end stays the same when messages come above, and the distance to the top when
                // they come below.
                .defaultScrollAnchor(keepsEnd ? .bottom : .top, for: .sizeChanges)
                .onScrollPhaseChange { isScrolling.wrappedValue = $1.isScrolling }
                .onScrollGeometryChange(for: CGFloat.self, of: \.distanceToEnd) { onMove($1) }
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
}

extension View {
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
private extension ScrollGeometry {
    var distanceToEnd: CGFloat {
        #if os(Android)
        return max(0, contentSize.height - visibleRect.maxY + contentInsets.bottom)
        #else
        let height = max(contentSize.height, visibleRect.height - contentInsets.top - contentInsets.bottom)
        return height - visibleRect.maxY + contentInsets.bottom
        #endif
    }
}

#if SKIP
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.unit.Velocity

/// Reports the drags and flings of the user. `ScrollViewProxy` does not cause a report, and neither do new rows.
struct UserScroll: ContentModifier {
    let onMove: (_ isUp: Bool) -> Void
    let onEnd: () -> Void

    init(onMove: @escaping (_ isUp: Bool) -> Void, onEnd: @escaping () -> Void) {
        self.onMove = onMove
        self.onEnd = onEnd
    }

    func modify(view: any View) -> any View {
        ComposeView { context in
            let currentMove = rememberUpdatedState(onMove)
            let currentEnd = rememberUpdatedState(onEnd)
            let connection = remember {
                UserScrollConnection(onMove: { currentMove.value($0) }, onEnd: { currentEnd.value() })
            }
            view.Compose(context: context.content(modifier: context.modifier.nestedScroll(connection)))
        }
    }
}

private final class UserScrollConnection: NestedScrollConnection {
    let onMove: (Bool) -> Void
    let onEnd: () -> Void

    init(onMove: @escaping (Bool) -> Void, onEnd: @escaping () -> Void) {
        self.onMove = onMove
        self.onEnd = onEnd
    }

    override func onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource) -> Offset {
        if consumed.y != Float(0.0) { onMove(consumed.y > Float(0.0)) }
        return Offset.Zero
    }

    // SKIP DECLARE: override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity
    override func onPostFling(consumed: Velocity, available: Velocity) -> Velocity {
        onEnd()
        return Velocity.Zero
    }
}
#endif
