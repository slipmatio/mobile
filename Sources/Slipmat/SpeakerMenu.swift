import SwiftUI

/// Shows who speaks in the channel of an artist, and lets the user choose between the artist and themselves.
struct SpeakerMenu: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    let artist: ChatArtist
    #if !os(Android)
    @State private var artistIcon: Image?
    @State private var ownIcon: Image?
    #endif
    private static let size: CGFloat = 34

    var body: some View {
        Menu {
            options
        } label: {
            face
        }
        .buttonStyle(.plain)
        #if os(Android)
        .composeModifier { MenuStyleModifier(hex: Theme.panelHex) }
        #else
        .task(id: chat.photoURL) { artistIcon = await Avatar(artist: artist.name, of: chat, size: 26).image() }
        .task(id: chats.account.photoUrl) { ownIcon = await Avatar(chats.account, size: 26).image() }
        #endif
        .accessibilityLabel(Text("Posting as \(isArtist ? artist.name : chats.account.handle)"))
        .sensoryFeedback(.selection, trigger: isArtist)
    }

    private var isArtist: Bool { chats.speakingArtist(in: chat) != nil }

    /// The avatars roll like a wheel. Both are always here, so that the photo of the other one is ready.
    private var face: some View {
        ZStack {
            Avatar(artist: artist.name, of: chat, size: Self.size)
                .offset(y: isArtist ? 0 : -Self.size)
            Avatar(chats.account, size: Self.size)
                .offset(y: isArtist ? Self.size : 0)
        }
        .frame(width: Self.size, height: Self.size)
        .clipShape(Circle())
        .animation(.snappy(duration: 0.35), value: isArtist)
    }

    @ViewBuilder private var options: some View {
        #if os(Android)
        option(artist.name, isChosen: isArtist, Avatar(artist: artist.name, of: chat, size: 30)) {
            chats.post(asArtist: true, in: chat)
        }
        option(chats.account.handle, isChosen: !isArtist, Avatar(chats.account, size: 30)) {
            chats.post(asArtist: false, in: chat)
        }
        #else
        Picker("Post as", selection: Binding(get: { isArtist }, set: { chats.post(asArtist: $0, in: chat) })) {
            Label { Text(artist.name) } icon: { artistIcon }
                .tag(true)
            Label { Text(chats.account.handle) } icon: { ownIcon }
                .tag(false)
        }
        .pickerStyle(.inline)
        #endif
    }

    #if os(Android)
    private func option(_ name: String, isChosen: Bool, _ avatar: Avatar, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 12) {
                avatar
                Text(name)
                    .fontWeight(isChosen ? .semibold : .regular)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if isChosen {
                    Symbol("checkmark", size: 16)
                        .foregroundStyle(Theme.link)
                }
            }
        }
    }
    #endif
}
