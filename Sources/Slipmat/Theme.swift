import SwiftUI

enum Theme {
    static let background = Color(hex: 0x0D1117)
    static let line = Color(hex: 0x292D33)
    static let muted = Color(hex: 0x99A8BB)
    static let preview = Color(hex: 0xADBACA)
    static let accent = Color(hex: 0x388BFF)
    static let quietBadge = Color(hex: 0x4A5668)

    /// The same key has the same color in every Slipmat app: the 32-bit FNV-1a hash of the key picks it.
    static func avatarColor(_ key: String) -> Color {
        let colors = [0x9362F5, 0x40BCA8, 0xF57790, 0xE6984D, 0xA488F6, 0x398FEF, 0xE87B45]
        let hash = key.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return Color(hex: colors[Int(hash % UInt32(colors.count))])
    }
}

extension Color {
    init(hex: Int) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    func themedScreen() -> some View {
        let screen = background(Theme.background.ignoresSafeArea())
        #if os(Android)
        return screen.toolbarBackground(Theme.background, for: .navigationBar, .tabBar)
        #else
        // A background would hide the glass of the bars.
        return screen
        #endif
    }
}
