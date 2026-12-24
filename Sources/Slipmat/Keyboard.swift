import SwiftUI

@MainActor enum Keyboard {
    static func close() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }
}

extension View {
    /// Closes the keyboard each time that the trigger changes. Android can do it only from a view.
    func closesKeyboard(trigger: Int) -> some View {
        #if os(Android)
        composeModifier { FocusModifier(trigger: trigger) }
        #else
        onChange(of: trigger) { Keyboard.close() }
        #endif
    }

    /// Closes the keyboard when the user taps this view. The links and buttons in the view get the tap too, and so would
    /// a text field.
    @ViewBuilder func closesKeyboardOnTap() -> some View {
        #if os(Android)
        composeModifier { FocusTapModifier() }
        #elseif os(iOS)
        if #available(iOS 18, *) {
            contentShape(Rectangle())
                .gesture(KeyboardTap())
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// The `simultaneousGesture` of SwiftUI takes the taps from the rows of a `List`.
@available(iOS 18, *)
private struct KeyboardTap: UIGestureRecognizerRepresentable {
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        // After the tap: the page moves when the keyboard closes, and a link in it would lose the tap.
        Task { Keyboard.close() }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}
#endif

#if SKIP
import android.content.res.Configuration
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager

struct FocusModifier: ContentModifier {
    let trigger: Int

    func modify(view: any View) -> any View {
        return ComposeView { context in
            let focusManager = LocalFocusManager.current
            LaunchedEffect(trigger) {
                if trigger > 0 { focusManager.clearFocus() }
            }
            view.Compose(context: context)
        }
    }
}

/// Sees each touch before the content does, and does not consume it. A gesture of Skip gets no tap that a link consumes.
struct FocusTapModifier: ContentModifier {
    func modify(view: any View) -> any View {
        return ComposeView { context in
            let focusManager = LocalFocusManager.current
            view.Compose(context: context.content(modifier: context.modifier.pointerInput(true) {
                awaitEachGesture {
                    let start = awaitFirstDown(requireUnconsumed: false, pass: PointerEventPass.Initial)
                    var isPressed = true
                    while isPressed {
                        let change = awaitPointerEvent(pass: PointerEventPass.Initial).changes.first()
                        isPressed = change.pressed
                        let isTap = (change.position - start.position).getDistance() < viewConfiguration.touchSlop
                            && change.uptimeMillis - start.uptimeMillis < viewConfiguration.longPressTimeoutMillis
                        if !isTap { break }
                        if !isPressed { focusManager.clearFocus() }
                    }
                }
            }))
        }
    }
}

/// Tells the orientation, and whether the keyboard is open. The size of a page cannot tell them, because the keyboard
/// makes the page smaller.
struct WindowState: ContentComposer {
    let onChange: (_ isLandscape: Bool, _ isKeyboardOpen: Bool) -> Void

    init(onChange: @escaping (_ isLandscape: Bool, _ isKeyboardOpen: Bool) -> Void) {
        self.onChange = onChange
    }

    @Composable func Compose(context: ComposeContext) {
        let isLandscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
        let isKeyboardOpen = WindowInsets.ime.getBottom(LocalDensity.current) > 0
        LaunchedEffect(isLandscape, isKeyboardOpen) { onChange(isLandscape, isKeyboardOpen) }
    }
}
#endif
