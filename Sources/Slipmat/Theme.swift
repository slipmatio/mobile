import SwiftUI

enum Theme {
    static let background = Color(hex: 0x0D1117)
    static let line = Color(hex: 0x292D33)
    static let muted = Color(hex: 0x99A8BB)
    static let preview = Color(hex: 0xADBACA)
    static let accent = Color(hex: 0x388BFF)
    static let danger = Color(hex: 0xFF453A)
    static let warning = Color(hex: 0xFFD07A)
    static let friend = Color(hex: 0x4FD08A)
    static let supporter = Color(hex: 0xFF7088)
    static let quietBadge = Color(hex: 0x4A5668)
    static let link = Color(hex: linkHex)
    static let linkHex = 0x7AB8FF
    static let panel = Color(hex: panelHex)
    /// For Kotlin code, which cannot take a `Color`.
    static let panelHex = 0x1B222C
    /// A panel that lies over the dimmed app.
    static let raised = Color(hex: 0x323D4B)
    static let bubble = Color(hex: 0x202A36)
    static let ownBubble = Color(hex: 0x2067CC)
    /// Small text on `ownBubble`.
    static let ownMuted = Color(hex: 0xC9E2FF)
    /// Behind code.
    static let codeBackground = Color(hex: 0x161D27)
    static let photoPlaceholder = Color(hex: 0x2A3542)

    /// The color of the name of a person: `avatarColor`, lighter so that it is easy to read on `bubble`.
    static func nameColor(_ key: String) -> Color {
        Color(hex: avatarHex(key), whitened: 0.26)
    }

    static func avatarColor(_ key: String) -> Color {
        Color(hex: avatarHex(key))
    }

    /// The same key has the same color in every Slipmat app: the 32-bit FNV-1a hash of the key picks it.
    private static func avatarHex(_ key: String) -> Int {
        let colors = [0x9362F5, 0x40BCA8, 0xF57790, 0xE6984D, 0xA488F6, 0x398FEF, 0xE87B45]
        let hash = key.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return colors[Int(hash % UInt32(colors.count))]
    }
}

extension Color {
    init(hex: Int, whitened: Double = 0) {
        let parts = [hex >> 16, hex >> 8, hex].map { part in
            let value = Double(part & 0xFF) / 255
            return value + (1 - value) * whitened
        }
        self.init(red: parts[0], green: parts[1], blue: parts[2])
    }
}

extension View {
    /// Shows the Slipmat logo in the bar of the main screen of a tab.
    func logoInBar() -> some View {
        let logo = Image("SlipmatLogo", bundle: .module)
            .resizable()
            .scaledToFit()
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)
        return toolbar {
            #if os(iOS)
            if #available(iOS 26, *) {
                // It is not a button, so it has no glass around it.
                ToolbarItem(placement: .topBarLeading) { logo.padding(.leading, -5) }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarLeading) { logo }
            }
            #else
            ToolbarItem(placement: .topBarLeading) { logo }
            #endif
        }
    }

    func themedScreen() -> some View {
        let screen = background(Theme.background.ignoresSafeArea())
        #if os(Android)
        return screen.tint(Theme.accent).toolbarBackground(Theme.background, for: .navigationBar, .tabBar)
        #else
        // A background would hide the glass of the bars.
        return screen
        #endif
    }
}
