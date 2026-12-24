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
import android.content.res.Configuration
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
