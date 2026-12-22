#if canImport(UIKit) || os(Android)
import SwiftUI
#else
import AppKit
#endif

enum Clipboard {
    @MainActor static func copy(_ text: String) {
        #if canImport(UIKit) || os(Android)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
