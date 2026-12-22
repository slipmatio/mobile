import SwiftUI

/// A link to a song or an artist on another site.
struct ServiceLink: Decodable, Hashable {
    let service: String?
    let kind: String?
    let url: String

    /// `nil` for a site that describes music but does not play it.
    var player: MusicService? {
        switch service ?? kind {
        case "apple", "apple_music": .apple
        case "youtube": kind == "youtube" ? .youtube : .youtubeMusic
        case let name?: MusicService(rawValue: name)
        case nil: nil
        }
    }

    var name: String {
        if let player { return player.name }
        return switch service ?? kind {
        case "musicbrainz": "MusicBrainz"
        case "homepage": "Website"
        case "tiktok": "TikTok"
        case let name?: name.capitalized
        case nil: URL(string: url)?.host() ?? url
        }
    }
}

/// A place to listen to music. The cases are in the order of the buttons, so that each button keeps its place from card
/// to card.
enum MusicService: String, CaseIterable {
    case spotify, apple, youtubeMusic, tidal, deezer, bandcamp, soundcloud, youtube

    var name: String {
        switch self {
        case .spotify: "Spotify"
        case .apple: "Apple Music"
        case .youtubeMusic: "YouTube Music"
        case .tidal: "TIDAL"
        case .deezer: "Deezer"
        case .bandcamp: "Bandcamp"
        case .soundcloud: "SoundCloud"
        case .youtube: "YouTube"
        }
    }

    /// The name for a narrow button.
    var shortName: String {
        switch self {
        case .apple: "Apple"
        case .youtubeMusic: "YouTube"
        default: name
        }
    }

    /// The color of the logo on white.
    var color: Color {
        switch self {
        case .spotify: Color(hex: 0x1AB351)
        case .apple: Color(hex: 0xFA243C)
        case .youtubeMusic, .youtube: Color(hex: 0xFF0033)
        case .tidal: .black
        case .deezer: Color(hex: 0xA238FF)
        case .bandcamp: Color(hex: 0x1DA0C3)
        case .soundcloud: Color(hex: 0xFF5500)
        }
    }

    func logo(size: CGFloat) -> some View {
        Image("logo.\(rawValue.lowercased())", bundle: .module)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
