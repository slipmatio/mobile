import SwiftUI

/// A long list from A to Z, with an index at its edge. Other rows can be above it.
struct AlphabetList<Top: View, Item: View>: View {
    let alphabet: Alphabet
    /// The index would cover what is above the alphabet.
    var hidesIndex = false
    /// The cover of an item.
    let artwork: (Int) -> Artwork?
    @ViewBuilder let top: () -> Top
    @ViewBuilder let item: (Int) -> Item

    var body: some View {
        ScrollViewReader { proxy in
            List {
                top()
                // By number: Android looks for the target of `scrollTo` row by row, and numbers are the fastest.
                ForEach(0..<alphabet.rows.count, id: \.self) { row in
                    // The stack makes it one view, or iOS makes all rows at once to count them.
                    ZStack(alignment: .leading) {
                        switch alphabet.rows[row] {
                        case .letter(let letter):
                            Text(letter)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Theme.link)
                                .padding(.top, 14)
                                .padding(.bottom, 4)
                                .accessibilityAddTraits(.isHeader)
                        case .item(let number):
                            item(number)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onAppear {
                        ArtworkPrefetch.rowAppeared(row, of: alphabet.rows.count) { row in
                            if case .item(let number) = alphabet.rows[row] { artwork(number) } else { nil }
                        }
                    }
                    .requestRow(trailing: alphabet.letters.isEmpty ? 12 : 26)
                }
            }
            .requestList()
            .scrollIndicators(alphabet.letters.isEmpty ? .automatic : .hidden)
            .scrollDismissesKeyboard(.immediately)
            .overlay(alignment: .trailing) {
                if !alphabet.letters.isEmpty {
                    AlphabetIndex(letters: alphabet.letters.map(\.letter)) { index in
                        proxy.scrollTo(alphabet.letters[index].row, anchor: .top)
                    }
                    .opacity(hidesIndex ? 0 : 1)
                    .allowsHitTesting(!hidesIndex)
                    .animation(.easeOut(duration: 0.2), value: hidesIndex)
                }
            }
        }
    }
}

/// The letters at the edge of a long list. The user drags along them.
struct AlphabetIndex: View {
    let letters: [String]
    let scroll: (Int) -> Void
    @State private var current: Int?
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<letters.count, id: \.self) { index in
                Text(letters[index])
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(index == current ? .white : Theme.link)
                    .frame(width: 24)
                    .frame(maxHeight: 17)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        #if !os(Android)
        .contentShape(Rectangle())
        #endif
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { move(to: $0.location.y) }
                .onEnded { _ in current = nil }
        )
        .overlay(alignment: .topTrailing) {
            if let current, height > 0 {
                Text(letters[current])
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(Theme.accent)
                    .clipShape(Circle())
                    .offset(x: -46, y: height * (CGFloat(current) + 0.5) / CGFloat(letters.count) - 30)
                    .allowsHitTesting(false)
            }
        }
        .sensoryFeedback(.selection, trigger: current) { $1 != nil }
        .padding(.vertical, 8)
        // The list beside it has the same content for a screen reader.
        .accessibilityHidden(true)
    }

    private func move(to y: CGFloat) {
        guard height > 0 else { return }
        let index = min(max(Int(y / height * CGFloat(letters.count)), 0), letters.count - 1)
        guard index != current else { return }
        current = index
        scroll(index)
    }
}
