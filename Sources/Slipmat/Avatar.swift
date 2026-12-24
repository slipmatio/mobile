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
        await prepare()
        return drawn()
    }

    /// Loads the photo, so that `drawn` can show it.
    func prepare() async {
        if let photoURL { await RemotePhoto.prepare(photoURL, maxPixels: maxPixels) }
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

    init(_ friend: Friend, size: CGFloat) {
        self.init(
            photoURL: friend.photoUrl.flatMap { URL(string: $0) }, initials: Self.initials(of: friend.username),
            colorKey: friend.pid, size: size)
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

/// The avatar of the user in the tab bar. The ring tells that the tab is selected.
struct AccountIcon: View {
    let account: Account
    let isSelected: Bool
    /// With the room for the ring.
    let size: CGFloat

    var body: some View {
        ZStack {
            Avatar(account, size: size * 0.8)
            if isSelected {
                Circle()
                    .stroke(Theme.accent, lineWidth: size * 0.06)
                    .frame(width: size * 0.94, height: size * 0.94)
            }
        }
        .frame(width: size, height: size)
    }
}

extension View {
    /// A green dot at the edge of an avatar. `background` is the color behind the avatar.
    func onlineDot(_ isOnline: Bool, on background: Color = Theme.background) -> some View {
        overlay(alignment: .bottomTrailing) {
            if isOnline {
                Circle()
                    .fill(.green)
                    .frame(width: 13, height: 13)
                    .padding(2.5)
                    .background(background)
                    .clipShape(Circle())
            }
        }
    }

    #if !os(Android)
    /// The view as an image, for menus and tabs.
    func drawn() -> Image? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        return renderer.cgImage.map { Image(decorative: $0, scale: 3) }
    }
    #endif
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
