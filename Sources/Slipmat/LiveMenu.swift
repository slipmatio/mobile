import SwiftUI

/// The menu of the live page.
struct LiveMenu: View {
    @Environment(LiveStore.self) private var live
    let open: (ChatScreen) -> Void
    /// Of the sheet, with its bar.
    static let height: CGFloat = 328
    @State private var problem: ActionProblem?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Button {
                    open(.listeners)
                } label: {
                    row("Listeners", symbol: "person.2.fill", note: live.chat?.audience?.listenerCount.formatted())
                }
                line
                Button {
                    open(.eventArtist)
                } label: {
                    row("Artist", symbol: "music.note", note: live.event?.artist.name)
                }
                line
                if let chat = live.chat {
                    ChatAlertMenu(chat: chat, live: true, problem: $problem) { mode in
                        row("Chat alerts", symbol: mode == .muted ? "bell.slash.fill" : "bell.fill",
                            note: mode.title, opensScreen: false)
                    }
                    line
                }
                ShareLink(item: live.page) {
                    row("Share", symbol: "square.and.arrow.up", opensScreen: false)
                }
            }
            .buttonStyle(.plain)
            .background(Theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .padding(16)
        }
        .themedScreen()
        .problemAlert($problem)
        .navigationTitle(live.event?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var line: some View {
        Theme.line
            .frame(height: 1)
            .padding(.leading, 56)
    }

    private func row(_ title: String, symbol: String, note: String? = nil, opensScreen: Bool = true) -> some View {
        HStack(spacing: 14) {
            Symbol(symbol, size: 18)
                .foregroundStyle(Theme.link)
                .frame(width: 26)
            Text(title)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note {
                Text(note)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.muted)
            }
            if opensScreen {
                Symbol("chevron.right", size: 13)
                    .foregroundStyle(Theme.muted)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .frame(height: 58)
        #if !os(Android)
        .contentShape(Rectangle())
        #endif
    }
}

/// Who is in the live event. It follows the people as they come and go.
struct ListenersView: View {
    @Environment(ChatSession.self) private var chats
    @Environment(LiveStore.self) private var live
    let openProfile: (_ pid: String) -> Void
    // Sorted once for each change of the audience, not each time a profile changes.
    @State private var listening: [Profile] = []
    @State private var offline: [Profile] = []

    var body: some View {
        let lurkers = audience?.lurkerCount ?? 0
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 18) {
                Section {
                    ForEach(listening) { cell($0) }
                } header: {
                    title("Listening now", count: audience?.listenerCount ?? 0) {
                        if lurkers > 0 {
                            HStack(spacing: 8) {
                                Symbol("eye.slash.fill", size: 14)
                                Text("\(lurkers.formatted()) \(lurkers == 1 ? "Lurker" : "Lurkers") without an account")
                                    .font(.system(size: 14))
                            }
                            .foregroundStyle(Theme.muted)
                        }
                    }
                }
                if !offline.isEmpty {
                    Section {
                        ForEach(offline) { cell($0, isOffline: true) }
                    } header: {
                        title("Offline", count: offline.count) {}
                            .padding(.top, 10)
                    }
                }
            }
            .padding(16)
        }
        .themedScreen()
        .navigationTitle("Listeners")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: audience) {
            show()
            guard let audience else { return }
            await chats.loadUnknownProfiles(audience.listeningPIDs + (audience.offline ?? []))
            if !Task.isCancelled { show() }
        }
    }

    private var audience: LiveAudience? { live.chat?.audience }

    private func show() {
        let bot = audience?.elvisbot == true ? [Profile.botPID] : []
        listening = sorted((audience?.listeningPIDs ?? []) + bot)
        offline = sorted(audience?.offline ?? [])
    }

    /// By name, so that people keep their places.
    private func sorted(_ pids: [String]) -> [Profile] {
        pids.compactMap { chats.profiles[$0] }
            .sorted { $0.nick.localizedCaseInsensitiveCompare($1.nick) == .orderedAscending }
    }

    private func title(_ title: String, count: Int, @ViewBuilder more: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Text(count.formatted())
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.muted)
            }
            more()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cell(_ person: Profile, isOffline: Bool = false) -> some View {
        Button {
            openProfile(person.pid)
        } label: {
            VStack(spacing: 6) {
                Avatar(person, size: 64)
                Text(person.nick)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.preview)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            #if !os(Android)
            // Otherwise the initials show through the photo.
            .compositingGroup()
            #endif
            .opacity(isOffline ? 0.45 : 1)
        }
        .buttonStyle(.plain)
    }
}
