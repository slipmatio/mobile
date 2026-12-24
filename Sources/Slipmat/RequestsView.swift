import SwiftUI

/// The song requests of an event, over the whole screen: the collection of the artist, and the queue. If the artist takes
/// only shout-outs, it is the form for one.
struct RequestsView: View {
    private enum Tab: Hashable {
        case songs, queue
    }

    private let room: RequestRoom
    /// As it was at the start, or a change by the artist would take away what the user writes.
    @State private var takesSongs: Bool
    @State private var tab = Tab.songs
    @State private var songs = RequestNavigation()
    @State private var queue = RequestNavigation()
    @State private var width: CGFloat = 0

    init(room: RequestRoom) {
        self.room = room
        _takesSongs = State(initialValue: room.session.takesSongs)
    }

    var body: some View {
        ZStack {
            if takesSongs { tabs } else { ShoutoutSheet(room: room) }
        }
        .environment(room)
        .environment(\.windowWidth, width)
        .truncationMode(.tail)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .preferredColorScheme(.dark)
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            RequestStack(navigation: songs) { BrowseView() }
                .tabItem { SymbolLabel("Songs", symbol: "music.note") }
                .tag(Tab.songs)
            RequestStack(navigation: queue) { QueueView { tab = .songs } }
                .tabItem { SymbolLabel("Queue", symbol: "list.bullet") }
                .badge(room.requests.filter(\.isOpen).count)
                .tag(Tab.queue)
        }
        .tint(Theme.accent)
    }
}

/// One tab with its own path and its own request sheet.
struct RequestStack<Root: View>: View {
    @Environment(RequestRoom.self) private var room
    @State var navigation: RequestNavigation
    @ViewBuilder let root: () -> Root

    var body: some View {
        NavigationStack(path: $navigation.path) {
            root()
                .navigationDestination(for: RequestNavigation.Screen.self) { screen in
                    switch screen {
                    case .artist(let artist):
                        ArtistPage(artist: artist)
                    case .genre(let genre):
                        GenrePage(genre: genre)
                    case .artists:
                        ArtistsPage()
                    }
                }
                // Not beside the other sheet, because a view can have only one on Android.
                .sheet(isPresented: $navigation.isShoutingOut) { ShoutoutSheet(room: room) }
        }
        #if os(Android)
        // For the back arrow, which is also on the photos of artists.
        .tint(.white)
        #endif
        .closesKeyboard(trigger: navigation.leaveCount)
        .sheet(item: $navigation.song) { RequestSheet(song: $0) }
        .alert(room.problem?.title ?? "", isPresented: hasProblem) {
            Button("OK") {}
        } message: {
            Text(room.problem?.reason ?? "")
        }
        // Last, because the sheet needs it too.
        .environment(navigation)
        .environment(room)
    }

    private var hasProblem: Binding<Bool> {
        // The sheet shows its problems itself.
        Binding(
            get: { room.problem != nil && navigation.song == nil }, set: { if !$0 { room.problem = nil } })
    }
}

/// Tells above the tab bar why the user cannot request songs now.
struct RequestStatusBar: View {
    @Environment(RequestRoom.self) private var room
    @Environment(ChatSession.self) private var chats

    var body: some View {
        ZStack {
            if let status {
                HStack(spacing: 12) {
                    Symbol(status.symbol, size: 17)
                        .foregroundStyle(status.color)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(status.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(status.detail)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.preview)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(Theme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.1), lineWidth: 1) }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .transition(.opacity)
                .id(status.title)
            }
        }
        .animation(.default, value: status?.title)
    }

    private var status: (symbol: String, color: Color, title: String, detail: String)? {
        if !room.session.takesSongs {
            return ("lock.fill", Theme.warning, "Requests are closed", "You can still browse and vote.")
        }
        if !chats.isConnected {
            return (
                "exclamationmark.circle.fill", Theme.warning, "No connection", "Reconnecting. You can still browse.")
        }
        if room.requestsLeft == 0 {
            return ("checkmark", Theme.friend, "You have used all your requests", "Vote for songs in the queue.")
        }
        return nil
    }
}

extension View {
    /// What all screens of the requests have in common.
    func requestScreen() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { RequestStatusBar() }
            .themedScreen()
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Closes the requests.
struct CloseButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            dismiss()
        } label: {
            Symbol("xmark", size: 15)
                .foregroundStyle(.white)
                #if os(Android)
                .frame(width: 40, height: 40)
                #endif
        }
        .accessibilityLabel("Close")
    }
}
