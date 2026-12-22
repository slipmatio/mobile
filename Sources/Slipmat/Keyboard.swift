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
}

#if SKIP
import androidx.compose.runtime.LaunchedEffect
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
#endif
