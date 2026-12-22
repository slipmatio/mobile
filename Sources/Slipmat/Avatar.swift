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
                // Two sizes only, so that the cache has few copies. The small one is sharp at 64 points on a 3x screen.
                RemotePhoto(url: photoURL, maxPixels: size > 64 ? 384 : 192)
                    .id(photoURL)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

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
