import Foundation

struct ServiceLink: Decodable, Hashable {
    let service: String?
    let kind: String?
    let url: String

    var name: String {
        switch service ?? kind {
        case "apple", "apple_music": "Apple Music"
        case "tidal": "TIDAL"
        case "youtube": kind == "youtube" ? "YouTube" : "YouTube Music"
        case "soundcloud": "SoundCloud"
        case "musicbrainz": "MusicBrainz"
        case "homepage": "Website"
        case let name?: name.capitalized
        case nil: URL(string: url)?.host() ?? url
        }
    }
}

struct MarkdownPost: Decodable, Equatable {
    let kind: String
    let title: String?
    let lang: String?
    let lines: Int?
}

struct SongPreview: Decodable {
    let queryUrl: String?
    let title: String
    let artists: [String]?
    let releaseYear: Int?
    let imageUrl: String?
    let links: [ServiceLink]?
}

struct ReleasePreview: Decodable {
    let title: String
    let artistNames: [String]?
    let releaseYear: Int?
    let imageUrl: String?
    let links: [ServiceLink]?
}

struct ArtistPreview: Decodable {
    let name: String
    let genres: [String]?
    let country: String?
    let imageUrl: String?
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

/// What a link in a message leads to: a song, a person or a web page.
struct LinkCard: Equatable {
    enum Style: String {
        case music, person, page, video
    }

    let style: Style
    let title: String
    var detail = ""
    var site: String?
    var image: URL?
    var url: URL?
    var links: [ServiceLink] = []
}

/// A part of a message with one look.
struct TextRun {
    var text: String
    var url: URL?
    var isMention = false
}

extension ChatMessage {
    /// The content is escaped text with links and mentions in HTML tags.
    var runs: [TextRun] {
        var runs: [TextRun] = []
        var url: URL?
        var isMention = false
        var rest = content[...]
        while !rest.isEmpty {
            let tagStart = rest.firstIndex(of: "<") ?? rest.endIndex
            if tagStart > rest.startIndex {
                runs.append(TextRun(text: Self.unescape(rest[..<tagStart]), url: url, isMention: isMention))
            }
            guard let tagEnd = rest[tagStart...].firstIndex(of: ">") else { break }
            let tag = rest[tagStart...tagEnd]
            if tag.hasPrefix("<a ") {
                url = tag.firstMatch(of: /href="([^"]*)"/).flatMap { URL(web: Self.unescape($0.1)) }
            } else if tag == "</a>" {
                url = nil
            } else if tag.hasPrefix("<span") {
                isMention = tag.contains(#"class="mention""#)
            } else if tag == "</span>" {
                isMention = false
            }
            rest = rest[rest.index(after: tagEnd)...]
        }
        return runs
    }

    /// The text to show beside the photo and the cards. A link that is the whole message gives way to its card.
    var visibleRuns: [TextRun] {
        var runs = runs
        if let photo, runs.count == 1, runs[0].text == photo.url { return [] }
        for card in cards {
            guard let index = runs.firstIndex(where: { $0.url != nil && $0.url == card.url && $0.text == $0.url?.absoluteString })
            else { continue }
            if runs.count == 1 { return [] }
            runs[index].text = card.site ?? card.title
        }
        return runs
    }

    private static func unescape(_ text: Substring) -> String {
        guard text.contains("&") else { return String(text) }
        return String(text).replacing(/&(?:#x([0-9A-Fa-f]+)|#([0-9]+)|([a-z]+));/) { match in
            let named = ["lt": "<", "gt": ">", "quot": "\"", "apos": "'", "amp": "&"]
            let code = match.1.flatMap { UInt32($0, radix: 16) } ?? match.2.flatMap { UInt32($0) }
            return code.flatMap(Unicode.Scalar.init).map(String.init)
                ?? match.3.flatMap { named[String($0)] } ?? String(match.0)
        }
    }
}

/// The links of a message as the API describes them.
struct LinkPreviews: Decodable {
    let songPreviews: [SongPreview]?
    let releasePreviews: [ReleasePreview]?
    let artistPreviews: [ArtistPreview]?
    let communityPreviews: [MemberPreview]?
    let urlPreviews: [PagePreview]?

    var cards: [LinkCard] {
        var cards: [LinkCard] = []
        for song in songPreviews ?? [] {
            cards.append(LinkCard(
                style: .music, title: song.title, detail: Self.detail(song.artists, nil, song.releaseYear),
                image: URL(web: song.imageUrl), url: URL(web: song.queryUrl), links: song.links ?? []))
        }
        for release in releasePreviews ?? [] {
            cards.append(LinkCard(
                style: .music, title: release.title, detail: Self.detail(release.artistNames, nil, release.releaseYear),
                image: URL(web: release.imageUrl), links: release.links ?? []))
        }
        for artist in artistPreviews ?? [] {
            cards.append(LinkCard(
                style: .person, title: artist.name, detail: Self.detail(artist.genres, artist.country, nil),
                image: URL(web: artist.imageUrl), url: URL(web: artist.slipmatUrl), links: artist.links ?? []))
        }
        for member in communityPreviews ?? [] {
            cards.append(LinkCard(
                style: .person, title: member.nick, detail: "Slipmat Community", image: URL(web: member.photoUrl),
                url: URL(web: member.url)))
        }
        for page in urlPreviews ?? [] {
            guard let url = URL(web: page.url), let host = url.host()?.lowercased() else { continue }
            let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            let isVideo = site == "youtu.be" || site == "youtube.com" || site.hasSuffix(".youtube.com")
            cards.append(LinkCard(
                style: isVideo ? .video : .page, title: page.title ?? site, detail: page.description ?? "",
                site: isVideo ? "YouTube" : site, image: URL(web: page.ogImageUrl), url: url))
        }
        return cards
    }

    private static func detail(_ names: [String]?, _ place: String?, _ year: Int?) -> String {
        [names?.joined(separator: ", "), place, year.map { String($0) }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private extension URL {
    init?(web text: String?) {
        guard let text, let url = URL(string: text), url.scheme == "https" || url.scheme == "http" else { return nil }
        self = url
    }
}
