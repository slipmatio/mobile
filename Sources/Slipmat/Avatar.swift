import SwiftUI

/// The photo of a person or a channel. Initials, or a wave for a channel, show until the photo loads.
struct Avatar: View {
    let photoURL: URL?
    /// `nil` for a channel.
    let initials: String?
    let colorKey: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Theme.avatarColor(colorKey)
            LinearGradient(
                colors: [.clear, Color(hex: 0x0D113C).opacity(0.52)], startPoint: .top, endPoint: .bottom)
            if let initials {
                Text(initials)
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            } else {
                Symbol("waveform", size: size * 0.44)
                    .foregroundStyle(.white)
            }
            if let photoURL {
                RemotePhoto(url: photoURL, maxPixels: maxPixels)
                    .id(photoURL)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    /// Two sizes only, so that the cache has few copies. The small one is sharp at 64 points on a 3x screen.
    private var maxPixels: Int { size > 64 ? 384 : 192 }

    #if !os(Android)
    /// The avatar for a menu, which shows no other views than images.
    func image() async -> Image? {
        if let photoURL { await RemotePhoto.prepare(photoURL, maxPixels: maxPixels) }
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        return renderer.cgImage.map { Image(decorative: $0, scale: 3) }
    }
    #endif

    static func initials(of name: String) -> String {
        let words = name.split(separator: " ")
        let letters = [words.first?.first, words.count > 1 ? words.last?.first : nil]
        return String(letters.compactMap { $0 }).uppercased()
    }
}

extension Avatar {
    init(_ person: Profile, size: CGFloat) {
        self.init(photoURL: person.photo, initials: Self.initials(of: person.nick), colorKey: person.pid, size: size)
    }

    init(_ account: Account, size: CGFloat) {
        self.init(
            photoURL: account.photoUrl.flatMap { URL(string: $0) }, initials: Self.initials(of: account.username),
            colorKey: account.pid, size: size)
    }

    /// The artist whose channel a chat is.
    @MainActor init(artist name: String, of chat: Chat, size: CGFloat) {
        self.init(photoURL: chat.photoURL, initials: Self.initials(of: name), colorKey: name, size: size)
    }

    /// The person or the artist who wrote a message.
    @MainActor init(writerOf message: ChatMessage, in chat: Chat, _ chats: ChatSession, size: CGFloat) {
        if chat.isFromArtist(message) {
            self.init(artist: message.nick, of: chat, size: size)
        } else {
            self.init(
                photoURL: chats.profiles[message.pid]?.photo, initials: Self.initials(of: message.nick),
                colorKey: message.pid, size: size)
        }
    }
}

struct ChatAvatar: View {
    let chat: Chat
    let size: CGFloat

    var body: some View {
        Avatar(
            photoURL: chat.photoURL, initials: chat.isDirect ? Avatar.initials(of: chat.name) : nil,
            colorKey: chat.personPID ?? chat.slug, size: size)
    }
}
