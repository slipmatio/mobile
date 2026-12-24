import SwiftUI

/// The picture of a song, a release or an artist, with the names of the API. The URLs are signed: use them as they are.
struct Artwork: Codable, Hashable, Sendable {
    enum Size: CaseIterable {
        case row, card, hero

        /// The longer edge of the file.
        var pixels: Int {
            switch self {
            case .row: 160
            case .card: 480
            case .hero: 960
            }
        }
    }

    // Text, because making thousands of URLs takes time.
    var thumbnailUrl: String?
    var imageUrl: String?
    var heroUrl: String?
    /// The main color, such as `#a1b2c3`.
    var color: String?

    /// `nil` if there is no picture. For some of them, the API sends empty texts.
    var ifAny: Artwork? {
        [thumbnailUrl, imageUrl, heroUrl].contains { $0?.isEmpty == false } ? self : nil
    }

    /// A row never gets a larger file. The other sizes take the closest one, because a request in the queue has no
    /// `imageUrl`.
    func url(_ size: Size) -> URL? {
        switch size {
        case .row: URL(web: thumbnailUrl)
        case .card: URL(web: imageUrl ?? heroUrl ?? thumbnailUrl)
        case .hero: URL(web: heroUrl ?? imageUrl ?? thumbnailUrl)
        }
    }
}

/// A value of the API that has the fields of `Artwork` among its own.
@dynamicMemberLookup struct Pictured<Value: Decodable>: Decodable {
    let value: Value
    let artwork: Artwork?

    init(from decoder: Decoder) throws {
        value = try Value(from: decoder)
        artwork = try Artwork(from: decoder).ifAny
    }

    subscript<Field>(dynamicMember path: KeyPath<Value, Field>) -> Field { value[keyPath: path] }
}

extension Pictured: Sendable where Value: Sendable {}

extension Theme {
    /// Behind a cover, and in place of a blurred copy of it. Slipmat can send a picture before it knows the color.
    static func coverColor(_ artwork: Artwork?, key: String) -> Color {
        artwork?.color.flatMap { Int($0.dropFirst(), radix: 16) }.map { Color(hex: $0) } ?? avatarColor(key)
    }
}

/// Loads the covers of the rows that come next in a long list, before the user scrolls to them.
@MainActor enum ArtworkPrefetch {
    /// About one screen.
    private static let rowCount = 12
    private static var waiting: [URL] = []
    private static var loading: Set<URL> = []
    private static var lastRow = 0
    private static var start: Task<Void, Never>?

    /// Call it when a row comes on screen. It replaces what still waits, so a jump in the list drops it.
    static func rowAppeared(_ row: Int, of count: Int, artwork: (Int) -> Artwork?) {
        let next = row < lastRow
            ? Array((max(0, row - rowCount)..<row).reversed()) : Array((row + 1)..<max(row + 1, min(row + 1 + rowCount, count)))
        lastRow = row
        waiting = next.compactMap { artwork($0)?.url(.row) }
        guard start == nil else { return }
        start = Task {
            // The rows on screen load their covers first.
            try? await Task.sleep(for: .milliseconds(50))
            start = nil
            loadNext()
        }
    }

    static func drop() { waiting = [] }

    private static func loadNext() {
        while loading.count < 4, !waiting.isEmpty {
            let url = waiting.removeFirst()
            guard !RemotePhoto.isLoaded(url, maxPixels: Artwork.Size.row.pixels), loading.insert(url).inserted
            else { continue }
            Task {
                await RemotePhoto.prefetch(url, maxPixels: Artwork.Size.row.pixels)
                loading.remove(url)
                loadNext()
            }
        }
    }
}

extension View {
    /// For a row of a long list. It loads the covers of the rows after it.
    func prefetchesCovers<Row: Identifiable>(
        after row: Row, in rows: [Row], artwork: @escaping (Row) -> Artwork?
    ) -> some View {
        onAppear {
            guard let index = rows.firstIndex(where: { $0.id == row.id }) else { return }
            ArtworkPrefetch.rowAppeared(index, of: rows.count) { artwork(rows[$0]) }
        }
    }
}
