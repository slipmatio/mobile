import SwiftUI

/// A system symbol. Android has none, so there it is the image of the same name in the asset catalog.
struct Symbol: View {
    private let name: String
    private let size: CGFloat

    init(_ name: String, size: CGFloat) {
        self.name = name
        self.size = size
    }

    var body: some View {
        #if os(Android)
        Image(name, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
        #else
        Image(systemName: name)
            .font(.system(size: size, weight: .semibold))
        #endif
    }
}

/// A label for a tab or a swipe action.
struct SymbolLabel: View {
    private let title: String
    private let symbol: String

    init(_ title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        #if os(Android)
        // Skip draws a tab icon 1.5 times larger than its size.
        Label { Text(title) } icon: { Symbol(symbol, size: 16) }
        #else
        // The system sets the size of these icons, but only if they are plain images.
        Label(title, systemImage: symbol)
        #endif
    }
}
