import SwiftUI

enum AlphabetItem {
    case song(Song)
    case artist(SongArtist)

    var artwork: Artwork? {
        switch self {
        case .song(let song): song.artwork
        case .artist(let artist): artist.artwork
        }
    }
}

/// A long list from A to Z, with an index at its edge.
struct AlphabetList<Top: View>: View {
    let catalog: Catalog
    let alphabet: Alphabet
    let item: (Int) -> AlphabetItem
    /// The row above the alphabet.
    var top: Top?
    @State private var place = AlphabetPlace()
    #if os(iOS)
    @State private var scroller = SongTableScroller()

    var body: some View {
        let first = top == nil ? 0 : 1
        ZStack(alignment: .trailing) {
            SongTable(
                id: ObjectIdentifier(catalog), count: alphabet.rows.count + first,
                row: { row in
                    if row < first { return .view(id: "top", AnyView(top)) }
                    return switch alphabet.rows[row - first] {
                    case .letter(let letter): .letter(letter)
                    case .item(let number):
                        switch item(number) {
                        case .song(let song): .song(song)
                        case .artist(let artist): .artist(artist)
                        }
                    }
                },
                trailing: trailing, scroller: alphabet.letters.isEmpty ? nil : scroller,
                onScroll: { end in
                    let isAtTop = first > 0 && end > 0
                    if isAtTop != place.isAtTop { place.isAtTop = isAtTop }
                })
                .ignoresSafeArea()
            if !alphabet.letters.isEmpty {
                AlphabetIndex(letters: alphabet.letters.map(\.letter), place: place) { index in
                    scroller.scroll(to: alphabet.letters[index].row + first)
                }
            }
        }
        .onAppear { if first == 0 { place.isAtTop = false } }
    }
    #else
    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let top {
                    top
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onAppear { place.isAtTop = true }
                        .onDisappear { place.isAtTop = false }
                        .requestRow(leading: 0, trailing: 0)
                }
                // By number: Android looks for the target of `scrollTo` row by row, and numbers are the fastest.
                ForEach(0..<alphabet.rows.count, id: \.self) { row in
                    ZStack(alignment: .leading) { view(of: alphabet.rows[row]) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onAppear {
                            ArtworkPrefetch.rowAppeared(row, of: alphabet.rows.count) { row in
                                if case .item(let number) = alphabet.rows[row] { item(number).artwork } else { nil }
                            }
                        }
                        .requestRow(trailing: trailing)
                }
            }
            .requestList()
            .scrollIndicators(alphabet.letters.isEmpty ? .automatic : .hidden)
            .scrollDismissesKeyboard(.immediately)
            .overlay(alignment: .trailing) {
                if !alphabet.letters.isEmpty {
                    AlphabetIndex(letters: alphabet.letters.map(\.letter), place: place) { index in
                        proxy.scrollTo(alphabet.letters[index].row, anchor: .top)
                    }
                }
            }
        }
        .onAppear { if top == nil { place.isAtTop = false } }
    }

    @ViewBuilder private func view(of row: Alphabet.Row) -> some View {
        switch row {
        case .letter(let letter):
            Text(letter)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.link)
                .padding(.top, 14)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
        case .item(let number):
            switch item(number) {
            case .song(let song): SongRow(song: song)
            case .artist(let artist): ArtistRow(artist: artist)
            }
        }
    }
    #endif

    private var trailing: CGFloat { alphabet.letters.isEmpty ? 12 : 26 }
}

/// An object, so that only the index is drawn again when it changes, and not the list.
@MainActor @Observable final class AlphabetPlace {
    /// The row above the alphabet is on screen. The index would cover it.
    var isAtTop = true
}

/// The letters at the edge of a long list. The user drags along them.
struct AlphabetIndex: View {
    let letters: [String]
    let place: AlphabetPlace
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
        .opacity(place.isAtTop ? 0 : 1)
        .allowsHitTesting(!place.isAtTop)
        .animation(.easeOut(duration: 0.2), value: place.isAtTop)
    }

    private func move(to y: CGFloat) {
        guard height > 0 else { return }
        let index = min(max(Int(y / height * CGFloat(letters.count)), 0), letters.count - 1)
        guard index != current else { return }
        current = index
        scroll(index)
    }
}
