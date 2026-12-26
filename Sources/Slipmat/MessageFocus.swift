import SwiftUI

/// The message that the user holds. It comes out of the chat and lies over the whole app, with the reactions above it
/// and its actions below it.
@MainActor @Observable final class MessageFocus {
    struct Item {
        let bubble: MessageBubble
        let place: BubblePlace
        /// The largest width that the bubble can have in its row. The same one here breaks its lines at the same places.
        let maxWidth: CGFloat
        let actions: [MessageAction]
    }

    private(set) var item: Item?
    /// The bubble in front is visible.
    private(set) var isShown = false
    /// The bubble in the chat is hidden. This changes only while the one in front covers it, or the message blinks.
    private(set) var isLifted = false
    /// The message is in front of the chat, or on its way there.
    private(set) var isOpen = false
    /// Where the message comes from and goes back to.
    private(set) var source = CGRect.zero
    /// Closes the keyboard, which would cover the actions.
    private(set) var showCount = 0
    private var isClosing = false

    func show(_ item: Item) {
        guard self.item == nil else { return }
        source = item.place.frame
        self.item = item
        showCount += 1
    }

    func open() async {
        #if os(Android)
        // Android animates nothing in a new view, and its photos need a moment to load.
        try? await Task.sleep(for: .milliseconds(60))
        isShown = true
        try? await Task.sleep(for: .milliseconds(40))
        #endif
        isShown = true
        isLifted = true
        withAnimation(.spring(duration: 0.38, bounce: 0.22)) { isOpen = true }
    }

    func close() {
        guard let item, isOpen, !isClosing else { return }
        isClosing = true
        Task {
            // A new reaction changes the height of the row first.
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(.smooth(duration: 0.26)) {
                source = item.place.frame
                isOpen = false
            }
            try? await Task.sleep(for: .milliseconds(280))
            isLifted = false
            try? await Task.sleep(for: .milliseconds(60))
            self.item = nil
            isShown = false
            isClosing = false
        }
    }
}

/// Where a bubble is on the screen. It is not observable, because it changes with each step of a scroll.
@MainActor final class BubblePlace {
    var frame = CGRect.zero
}

struct MessageAction: Identifiable {
    let title: String
    let symbol: String
    var service: MusicService?
    var isDestructive = false
    let perform: () -> Void

    let id = UUID()
}

struct FocusedMessage: View {
    @Environment(ChatSession.self) private var chats
    let focus: MessageFocus
    let item: MessageFocus.Item

    private static let barHeight: CGFloat = 58
    private static let actionHeight: CGFloat = 48
    private static let actionsWidth: CGFloat = 280
    private static let gap: CGFloat = 8

    var body: some View {
        ZStack {
            backdrop
                .opacity(focus.isOpen ? 1 : 0)
                .ignoresSafeArea()
                .onTapGesture { focus.close() }
                .accessibilityLabel("Close")
            GeometryReader { proxy in
                content(size: proxy.size, origin: proxy.frame(in: .global).origin)
            }
            // A second tap would take the reaction back.
            .allowsHitTesting(focus.isOpen)
            #if !os(Android)
            .ignoresSafeArea(.keyboard)
            #endif
        }
        #if os(Android)
        .composeModifier { BackModifier { focus.close() } }
        #else
        .accessibilityAddTraits(.isModal)
        #endif
        .sensoryFeedback(trigger: focus.isOpen) { $1 ? .impact : nil }
        .task { await focus.open() }
    }

    @ViewBuilder private var backdrop: some View {
        #if os(Android)
        // `MainView` blurs the app. Older systems cannot, so this must be dark enough without it.
        Color.black.opacity(0.6)
        #else
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay { Color.black.opacity(0.35) }
        #endif
    }

    private var bubble: MessageBubble {
        var bubble = item.bubble
        if let current = bubble.chat.messages.first(where: { $0.id == bubble.row.id }) { bubble.row.message = current }
        return bubble
    }

    private func content(size: CGSize, origin: CGPoint) -> some View {
        let isOwn = item.bubble.row.isOwn
        let isOpen = focus.isOpen
        let source = focus.source.offsetBy(dx: -origin.x, dy: -origin.y)
        let hasReactions = item.bubble.row.message.delivery == nil
        let above = hasReactions ? Self.barHeight + Self.gap : 0
        let listHeight = CGFloat(item.actions.count) * Self.actionHeight
        let actionsHeight = min(listHeight, size.height * 0.45)
        let below = item.actions.isEmpty ? 0 : actionsHeight + Self.gap
        let room = size.height - 2 * Self.gap - above - below
        let isTall = source.height > room
        let top = max(Self.gap + above, min(source.minY, size.height - Self.gap - below - source.height))
        let y = isOpen ? isTall ? Self.gap + above : top : source.minY
        let height = isOpen && isTall ? room : source.height
        let slot = min(48, (size.width - 2 * Self.gap - 12) / CGFloat(Reaction.allCases.count))
        let barWidth = slot * CGFloat(Reaction.allCases.count) + 12

        /// Keeps a panel at the side of the bubble, and on the screen.
        func x(width: CGFloat) -> CGFloat {
            max(Self.gap, min(isOwn ? source.maxX - width : source.minX, size.width - Self.gap - width))
        }

        return ZStack(alignment: .topLeading) {
            Color.clear
                .allowsHitTesting(false)
            bubbleBody(isOwn: isOwn, isTall: isTall, height: height)
                .opacity(focus.isShown ? 1 : 0)
                .offset(x: isOwn ? source.maxX - item.maxWidth : source.minX, y: y)
                .animated(isOpen)
            if hasReactions {
                reactionBar(slot: slot)
                    .frame(width: barWidth, height: Self.barHeight)
                    .raised(radius: Self.barHeight / 2)
                    .scaleEffect(isOpen ? 1 : 0.3, anchor: isOwn ? .bottomTrailing : .bottomLeading)
                    .opacity(isOpen ? 1 : 0)
                    .offset(x: x(width: barWidth), y: y - above)
                    .animated(isOpen)
            }
            if !item.actions.isEmpty {
                Group {
                    if listHeight > actionsHeight {
                        ScrollView { actionList }
                    } else {
                        actionList
                    }
                }
                    .frame(width: Self.actionsWidth, height: actionsHeight)
                    .raised(radius: 22)
                    .scaleEffect(isOpen ? 1 : 0.3, anchor: isOwn ? .topTrailing : .topLeading)
                    .opacity(isOpen ? 1 : 0)
                    .offset(x: x(width: Self.actionsWidth), y: y + height + Self.gap)
                    .animated(isOpen)
            }
        }
    }

    @ViewBuilder private func bubbleBody(isOwn: Bool, isTall: Bool, height: CGFloat) -> some View {
        let alignment = isOwn ? Alignment.topTrailing : .topLeading
        if isTall {
            ScrollView {
                bubble
                    .allowsHitTesting(false)
                    .frame(width: item.maxWidth, alignment: alignment)
            }
            .scrollIndicators(.hidden)
            .frame(width: item.maxWidth, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .onTapGesture { focus.close() }
        } else {
            bubble
                .frame(width: item.maxWidth, alignment: alignment)
                .allowsHitTesting(false)
        }
    }

    private func reactionBar(slot: CGFloat) -> some View {
        let mine = bubble.row.message.reactions?[chats.account.pid]
        return HStack(spacing: 0) {
            ForEach(Reaction.allCases, id: \.self) { kind in
                Button {
                    item.bubble.react(kind)
                    focus.close()
                } label: {
                    Text(kind.emoji)
                        .font(.system(size: 33))
                        .fixedSize()
                        .frame(width: slot, height: slot)
                        .background(mine == kind.rawValue ? Theme.accent : .clear)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(mine == kind.rawValue ? "Remove reaction" : "React") \(kind.emoji)"))
            }
        }
    }

    private var actionList: some View {
        VStack(spacing: 0) {
            ForEach(item.actions) { action in
                Button {
                    action.perform()
                    focus.close()
                } label: {
                    HStack(spacing: 14) {
                        if let service = action.service {
                            service.logo(size: 22).frame(width: 24)
                        } else {
                            Symbol(action.symbol, size: 17).frame(width: 24)
                        }
                        Text(action.title)
                            .font(.system(size: 17))
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(action.isDestructive ? Theme.danger : .white)
                    .padding(.horizontal, 18)
                    .frame(width: Self.actionsWidth, height: Self.actionHeight)
                    #if !os(Android)
                    .contentShape(Rectangle())
                    #endif
                }
                .buttonStyle(.plain)
            }
        }
    }
}

extension View {
    /// Runs the action when the user holds the bubble, and keeps `place` up to date.
    /// - Parameter isHeld: Whether the bubble is in front of the chat.
    func onHold(_ place: BubblePlace, isHeld: Bool, perform action: @escaping () -> Void) -> some View {
        #if os(Android)
        composeModifier {
            HoldModifier(
                isHeld: isHeld,
                move: { x, y, width, height in place.frame = CGRect(x: x, y: y, width: width, height: height) },
                hold: action)
        }
        #else
        onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { place.frame = $0 }
            .longPress(action)
            .accessibilityAction(named: "React and more", action)
        #endif
    }

    #if !os(Android)
    @ViewBuilder private func longPress(_ action: @escaping () -> Void) -> some View {
        #if os(iOS)
        if #available(iOS 18, *) {
            gesture(LongPress(action: action))
        } else {
            highPriorityGesture(LongPressGesture(minimumDuration: 0.3).onEnded { _ in action() })
        }
        #else
        onLongPressGesture(perform: action)
        #endif
    }
    #endif

    /// On Android, `withAnimation` has no effect on a value that comes from `isOpen` through a constant. The animation
    /// must not bounce: Android cuts off a view that is larger than its frame while it fades.
    @ViewBuilder fileprivate func animated(_ isOpen: Bool) -> some View {
        #if os(Android)
        animation(.easeOut(duration: 0.24), value: isOpen)
        #else
        self
        #endif
    }

    @ViewBuilder fileprivate func raised(radius: CGFloat) -> some View {
        #if os(Android)
        background(Theme.raised).clipShape(RoundedRectangle(cornerRadius: radius))
        #else
        if #available(iOS 26, macOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: radius))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius))
        }
        #endif
    }
}

#if os(iOS)
/// The long press of SwiftUI does not work over the buttons in a bubble.
@available(iOS 18, *)
private struct LongPress: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.3
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.state == .began { action() }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Without this, a button under the finger stops the long press.
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            !(other is UIPanGestureRecognizer)
        }
    }
}
#endif

#if SKIP
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.math.abs

/// `onLongPressGesture` does not work over the buttons in the view, and `onGeometryChange` gives only the visible part.
struct HoldModifier: ContentModifier {
    let isHeld: Bool
    let move: (Double, Double, Double, Double) -> Void
    let hold: () -> Void

    init(isHeld: Bool, move: @escaping (Double, Double, Double, Double) -> Void, hold: @escaping () -> Void) {
        self.isHeld = isHeld
        self.move = move
        self.hold = hold
    }

    func modify(view: any View) -> any View {
        ComposeView { context in
            let density = LocalDensity.current.density
            let coordinates = remember { mutableStateOf<LayoutCoordinates?>(nil) }
            let reportsMoves = rememberUpdatedState(isHeld)
            let currentHold = rememberUpdatedState(hold)
            let report: (LayoutCoordinates) -> Void = { place in
                let position = place.positionInRoot()
                move(
                    Double(position.x / density), Double(position.y / density), Double(place.size.width / density),
                    Double(place.size.height / density))
            }
            let modifier = context.modifier
                .onGloballyPositioned {
                    coordinates.value = $0
                    if reportsMoves.value { report($0) }
                }
                .pointerInput(true) {
                    let slop = viewConfiguration.touchSlop
                    awaitEachGesture {
                        // The first pass comes before the buttons in the view, and leaves their taps alone.
                        let down = awaitPointerEvent(pass: PointerEventPass.Initial)
                        if let start = down.changes.firstOrNull({ $0.pressed })?.position {
                            let isLong = withTimeoutOrNull(viewConfiguration.longPressTimeoutMillis) {
                                var isStill = true
                                while isStill {
                                    let change = awaitPointerEvent(pass: PointerEventPass.Initial).changes.first()
                                    isStill = change.pressed && abs(change.position.x - start.x) <= slop
                                        && abs(change.position.y - start.y) <= slop
                                }
                            } == nil
                            if isLong {
                                if let place = coordinates.value { report(place) }
                                currentHold.value()
                                // The end of the touch must not tap a button.
                                var isPressed = true
                                while isPressed {
                                    let event = awaitPointerEvent(pass: PointerEventPass.Initial)
                                    event.changes.forEach { $0.consume() }
                                    isPressed = event.changes.any({ $0.pressed })
                                }
                            }
                        }
                    }
                }
            Box(modifier: modifier) { view.Compose(context: context.content()) }
        }
    }
}

struct BackModifier: ContentModifier {
    let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func modify(view: any View) -> any View {
        ComposeView { context in
            BackHandler { action() }
            view.Compose(context: context)
        }
    }
}
#endif
