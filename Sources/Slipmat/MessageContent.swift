import Foundation

/// A longer text or a piece of code that a person shared, without its content. See `Post`.
struct MarkdownPost: Decodable, Equatable {
    let kind: String
    let title: String?
    let lang: String?
    let lines: Int?

    var isSnippet: Bool { kind == "snippet" }

    var name: String {
        if isSnippet { return language ?? "Code" }
        return [title, language].compactMap { $0 }.first { !$0.isEmpty } ?? "Document"
    }

    private var language: String? {
        guard let lang, !lang.isEmpty else { return nil }
        let names = [
            "c++": "C++", "cpp": "C++", "cs": "C#", "csharp": "C#", "css": "CSS", "html": "HTML",
            "javascript": "JavaScript", "js": "JavaScript", "json": "JSON", "md": "Markdown", "php": "PHP",
            "py": "Python", "rb": "Ruby", "rs": "Rust", "sh": "Shell", "sql": "SQL", "text": "Plain text",
            "toml": "TOML", "ts": "TypeScript", "txt": "Plain text", "typescript": "TypeScript", "xml": "XML",
            "yaml": "YAML", "yml": "YAML",
        ]
        return names[lang] ?? lang.capitalized
    }

    var length: String? { lines.map { "\($0) \($0 == 1 ? "line" : "lines")" } }
}

struct SongPreview: Decodable {
    let queryUrl: String?
    let title: String
    let artists: [String]?
    let albumTitle: String?
    let releaseYear: Int?
    let durationSeconds: Int?
    let links: [ServiceLink]?
}

struct ReleasePreview: Decodable {
    let title: String
    let artistNames: [String]?
    let releaseYear: Int?
    let links: [ServiceLink]?
}

struct ArtistPreview: Decodable {
    let name: String
    let genres: [String]?
    let country: String?
    let slipmatUrl: String?
    let links: [ServiceLink]?
}

struct MemberPreview: Decodable {
    let nick: String
    let photoUrl: String?
    let url: String
}

struct PagePreview: Decodable {
    let url: String
    let title: String?
    let description: String?
    let ogImageUrl: String?
}

/// What a link in a message leads to: music, a person or a web page.
struct LinkCard: Equatable {
    enum Style: String {
        case music, person, page, video
    }

    let style: Style
    let title: String
    var detail = ""
    /// Less important than `detail`, such as the album and the year of a song.
    var note = ""
    var durationSeconds: Int?
    var site: String?
    /// Only of music.
    var artwork: Artwork?
    /// The photo of a person, or the picture of a page or a video.
    var image: URL?
    var url: URL?
    var links: [ServiceLink] = []

    static func trackNote(title: String, album: String?, year: Int?) -> String {
        [album == title ? nil : album, year.map(String.init)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The card in one line.
    var caption: String { style == .music && !detail.isEmpty ? "\(title) – \(detail)" : title }
}

/// A part of a text with one look.
struct TextRun: Equatable {
    var text: String
    var url: URL?
    var isMention = false
    var isBold = false
    var isItalic = false
    var isStruck = false
    var isCode = false
}

extension ChatMessage {
    /// The content is escaped text with links and mentions in HTML tags.
    var runs: [TextRun] {
        var runs: [TextRun] = []
        var url: URL?
        var isMention = false
        for token in HTMLToken.tokens(of: content) {
            switch token {
            case .text(let text): runs.append(TextRun(text: text, url: url, isMention: isMention))
            case .open("a", let tag): url = HTMLToken.link(in: tag)
            case .close("a"): url = nil
            case .open("span", let tag): isMention = tag.contains(#"class="mention""#)
            case .close("span"): isMention = false
            default: break
            }
        }
        return runs
    }

    /// The text to show beside the photo and the cards. They replace a link at the start or the end of the text. Other
    /// links become the titles of their cards.
    /// - Parameter showsCards: Whether the user wants link previews. Without them, only the photo replaces its link.
    func visibleRuns(showsCards: Bool) -> [TextRun] {
        if post != nil { return [] }
        var runs = runs
        let titles = linkTitles(isCaption: !showsCards)
        let photoURL = URL(web: photo?.url)
        func isLink(_ run: TextRun?) -> Bool { run?.url.map { titles[$0] != nil && run?.text == $0.absoluteString } == true }
        func isReplaced(_ run: TextRun?) -> Bool { isLink(run) && (showsCards || run?.url == photoURL) }
        func isBlank(_ run: TextRun?) -> Bool { run?.text.allSatisfy(\.isWhitespace) == true }
        guard runs.contains(where: isLink) else { return runs }
        // Two links can be parts of one sentence, such as "A and B".
        if runs.filter(isLink).count == 1 || runs.allSatisfy({ isLink($0) || isBlank($0) }) {
            while isReplaced(runs.last) || isBlank(runs.last) { runs.removeLast() }
            while isReplaced(runs.first) || isBlank(runs.first) { runs.removeFirst() }
        }
        for index in runs.indices where isLink(runs[index]) { runs[index].text = titles[runs[index].url!]! }
        if let first = runs.first { runs[0].text = String(first.text.drop(while: \.isWhitespace)) }
        while runs.last?.text.last?.isWhitespace == true { runs[runs.count - 1].text.removeLast() }
        return runs
    }

    /// The titles of the links of the photo and the cards.
    /// - Parameter isCaption: Adds the artist to a song, for a title without its card.
    private func linkTitles(isCaption: Bool) -> [URL: String] {
        var titles: [URL: String] = [:]
        if let url = URL(web: photo?.url) { titles[url] = "Photo" }
        for card in cards { if let url = card.url { titles[url] = isCaption ? card.caption : card.title } }
        return titles
    }
}

/// The links of a message as the API describes them.
struct LinkPreviews: Decodable {
    let songPreviews: [Pictured<SongPreview>]?
    let releasePreviews: [Pictured<ReleasePreview>]?
    let artistPreviews: [Pictured<ArtistPreview>]?
    let communityPreviews: [MemberPreview]?
    let urlPreviews: [PagePreview]?

    var cards: [LinkCard] {
        var cards: [LinkCard] = []
        for song in songPreviews ?? [] {
            cards.append(LinkCard(
                style: .music, title: song.title, detail: Self.list(song.artists),
                note: LinkCard.trackNote(title: song.title, album: song.albumTitle, year: song.releaseYear),
                durationSeconds: song.durationSeconds, artwork: song.artwork, url: URL(web: song.queryUrl),
                links: song.links ?? []))
        }
        for release in releasePreviews ?? [] {
            cards.append(LinkCard(
                style: .music, title: release.title, detail: Self.list(release.artistNames),
                note: release.releaseYear.map(String.init) ?? "", artwork: release.artwork,
                links: release.links ?? []))
        }
        for artist in artistPreviews ?? [] {
            let country = artist.country.flatMap { Locale.current.localizedString(forRegionCode: $0) }
            cards.append(LinkCard(
                style: .music, title: artist.name, detail: Self.list(artist.genres.map { Array($0.prefix(3)) }),
                note: country ?? "", artwork: artist.artwork, url: URL(web: artist.slipmatUrl),
                links: artist.links ?? []))
        }
        for member in communityPreviews ?? [] {
            cards.append(LinkCard(
                style: .person, title: member.nick, detail: "Slipmat Community", image: URL(web: member.photoUrl),
                url: URL(web: member.url)))
        }
        for page in urlPreviews ?? [] {
            guard let url = URL(web: page.url), let host = url.host()?.lowercased(),
                  page.title != nil || page.description != nil || page.ogImageUrl != nil
            else { continue }
            let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            let isVideo = site == "youtu.be" || site == "youtube.com" || site.hasSuffix(".youtube.com")
            cards.append(LinkCard(
                style: isVideo ? .video : .page, title: page.title ?? site, detail: page.description ?? "",
                site: isVideo ? "YouTube" : site, image: URL(web: page.ogImageUrl), url: url))
        }
        return cards
    }

    private static func list(_ names: [String]?) -> String { (names ?? []).joined(separator: ", ") }
}

extension URL {
    init?(web text: String?) {
        guard let text, let url = URL(string: text), url.scheme == "https" || url.scheme == "http" else { return nil }
        self = url
    }
}
