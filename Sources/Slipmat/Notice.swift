import SwiftUI

/// Tells why a screen has nothing else to show.
struct Notice<Actions: View>: View {
    private let title: String
    private let text: String
    private let symbol: String
    private let actions: Actions

    init(_ title: String, _ text: String, symbol: String, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.text = text
        self.symbol = symbol
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                ForEach(1..<4) { ring in
                    Circle()
                        .stroke(Theme.accent.opacity(0.32 / Double(ring)), lineWidth: 1)
                        .frame(width: 104 + CGFloat(ring) * 40, height: 104 + CGFloat(ring) * 40)
                }
                LinearGradient(
                    colors: [Theme.accent.opacity(0.4), Theme.accent.opacity(0.08)], startPoint: .top, endPoint: .bottom)
                    .frame(width: 104, height: 104)
                    .clipShape(Circle())
                Symbol(symbol, size: 40)
                    .foregroundStyle(Theme.link)
            }
            .padding(.bottom, 14)
            .accessibilityHidden(true)
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text(text)
                .foregroundStyle(Theme.muted)
            actions
        }
    }
}
