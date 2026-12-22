import SwiftUI

/// The app after sign-in: one tab for each main part.
struct MainView: View {
    private enum Tab: Hashable {
        case events, chat, community
    }

    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State var chats: ChatSession
    @State private var tab = Tab.chat
    @State private var width = WindowWidthKey.defaultValue

    var body: some View {
        TabView(selection: $tab) {
            EventsView()
                .tabItem { SymbolLabel("Events", symbol: "waveform") }
                .badge(chats.events.live.count)
                .tag(Tab.events)
            ChatListView()
                .tabItem { SymbolLabel("Chat", symbol: "bubble.left.fill") }
                .badge(chats.unreadCount)
                .tag(Tab.chat)
            PlaceholderView(title: "Community", symbol: "person.2.fill")
                .tabItem { SymbolLabel("Community", symbol: "person.2.fill") }
                .tag(Tab.community)
        }
        .tint(Theme.accent)
        .environment(chats)
        .environment(chats.events)
        .environment(chats.requests)
        .environment(\.windowWidth, width)
        // Android cuts a long text without an ellipsis if this is not set.
        .truncationMode(.tail)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .alert("Could not save your RSVP", isPresented: hasRSVPProblem) {
            Button("OK") {}
        } message: {
            Text(chats.events.rsvpProblem ?? "")
        }
        .task(id: scenePhase == .background) {
            if scenePhase != .background { await chats.events.run() }
        }
        .onChange(of: tab) {
            if tab == .events { chats.events.refresh() }
        }
        // The system closes sockets in the background, so reconnect at once when the app returns.
        .task(id: scenePhase == .background) {
            guard scenePhase != .background else { return }
            do {
                try await chats.run()
            } catch let error as APIError {
                session.expire(error)
            } catch {}
        }
    }

    private var hasRSVPProblem: Binding<Bool> {
        Binding(get: { chats.events.rsvpProblem != nil }, set: { if !$0 { chats.events.rsvpProblem = nil } })
    }
}

private struct WindowWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 360
}

extension EnvironmentValues {
    /// For content that needs its size before the layout, such as a card with a photo.
    var windowWidth: CGFloat {
        get { self[WindowWidthKey.self] }
        set { self[WindowWidthKey.self] = newValue }
    }
}

struct PlaceholderView: View {
    let title: String
    let symbol: String

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Symbol(symbol, size: 44)
                Text("Coming soon")
                    .font(.headline)
            }
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .themedScreen()
            .navigationTitle(title)
        }
    }
}
