import SwiftUI

struct ChannelInfoView: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    @State private var loadProblem: String?
    @State private var actionProblem: String?
    @State private var actionProblemTitle = ""
    @State private var asksToLeave = false
    @State private var isLeaving = false
    @State private var hasCopiedLink = false
    @State private var hasScrolledPastName = false
    @State private var photo: PhotoItem?
    private static let rowInsets = EdgeInsets(top: 11, leading: 16, bottom: 11, trailing: 16)

    var body: some View {
        List {
            Section {
                header
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            about
            photos
            members
        }
        .listStyle(.insetGrouped)
        #if os(Android)
        .listSectionCornerRadius(20)
        #else
        .listSectionSpacing(20)
        #endif
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .themedScreen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(chat.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .opacity(hasScrolledPastName ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: hasScrolledPastName)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .onScroll(past: 150, isPast: $hasScrolledPastName)
        .fullScreenCover(item: $photo) { PhotoViewer(url: $0.url) }
        .alert(actionProblemTitle, isPresented: hasActionProblem) {
            Button("OK") {}
        } message: {
            Text(actionProblem ?? "")
        }
        .task(id: chats.loadCount) { await load() }
    }

    private var header: some View {
        VStack(spacing: 0) {
            if let url = chat.photoURL {
                Button {
                    photo = PhotoItem(url: url)
                } label: {
                    ChatAvatar(chat: chat, size: 112)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Photo")
            } else {
                ChatAvatar(chat: chat, size: 112)
            }
            Text(chat.name)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            // A space keeps the height until the members load.
            Text(chats.status(of: chat) ?? " ")
                .font(.system(size: 16))
                .foregroundStyle(Theme.muted)
                .padding(.top, 3)
            actions
                .padding(.top, 22)
                #if !os(Android)
                // The list rounds the corners of the row, which would cut the tiles.
                .padding(.bottom, 12)
                #endif
        }
        .frame(maxWidth: .infinity)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            let isPinned = chats.pinnedSlugs.contains(chat.slug)
            Button {
                change { try await chats.toggleMute(chat) }
            } label: {
                ActionTile(
                    title: chat.isMuted ? "Unmute" : "Mute",
                    symbol: chat.isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill")
            }
            Button {
                change { try await chats.togglePin(chat) }
            } label: {
                ActionTile(title: isPinned ? "Unpin" : "Pin", symbol: isPinned ? "pin.slash.fill" : "pin.fill")
            }
            ShareLink(item: link) {
                ActionTile(title: "Share", symbol: "square.and.arrow.up")
            }
            Button {
                asksToLeave = true
            } label: {
                ActionTile(title: "Leave", symbol: "rectangle.portrait.and.arrow.right", color: Theme.danger)
            }
            .disabled(isLeaving)
            .confirmationDialog("Leave \(chat.name)?", isPresented: $asksToLeave, titleVisibility: .visible) {
                Button("Leave Channel", role: .destructive) { leave() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You will no longer get its messages. You can join it again later.")
            }
        }
        // Without a style of their own, all buttons of a list row react to one tap.
        .buttonStyle(.plain)
    }

    private var about: some View {
        Section {
            if let topic = chat.room?.topic, !topic.isEmpty {
                InfoRow(label: "Topic", value: topic)
                    .contextMenu {
                        Button("Copy") { Clipboard.copy(topic) }
                    }
                    .listRowInsets(Self.rowInsets)
                    .infoCard()
            }
            Button(action: copyLink) {
                InfoRow(
                    label: hasCopiedLink ? "Copied" : "Link", value: link.absoluteString.replacing("https://", with: ""),
                    color: Theme.link)
            }
            .buttonStyle(.plain)
            .listRowInsets(Self.rowInsets)
            .infoCard()
            if let date = chat.room?.createdAt {
                InfoRow(label: "Created", value: date.formatted(date: .long, time: .omitted))
                    .listRowInsets(Self.rowInsets)
                    .infoCard()
            }
        }
    }

    @ViewBuilder private var photos: some View {
        let recent = recentPhotos
        if !recent.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 6) {
                        ForEach(recent) { item in
                            Button {
                                photo = item
                            } label: {
                                RemotePhoto(url: item.url, maxPixels: 300)
                                    .frame(width: 92, height: 92)
                                    .background(Theme.photoPlaceholder)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Photo")
                        }
                    }
                    .padding(12)
                }
                .frame(height: 116)
                .listRowInsets(EdgeInsets())
                .infoCard()
            } header: {
                sectionTitle("Recent photos")
            }
        }
    }

    @ViewBuilder private var members: some View {
        if let room = chat.room {
            let people = sorted(room.members ?? [])
            let operators = Set(room.ops ?? [])
            Section {
                ForEach(people, id: \.pid) { person in
                    MemberRow(person: person, isOperator: operators.contains(person.pid))
                        .listRowInsets(EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 16))
                        .infoCard()
                }
            } header: {
                sectionTitle(people.count == 1 ? "1 member" : "\(people.count) members")
            }
        } else {
            Section {
                VStack(spacing: 12) {
                    if let loadProblem {
                        Text(loadProblem)
                            .multilineTextAlignment(.center)
                        Button("Try again") {
                            Task { await load() }
                        }
                        .foregroundStyle(Theme.accent)
                    } else {
                        ProgressView()
                    }
                }
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowBackground(Color.clear)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.muted)
            .textCase(nil)
    }

    private var link: URL { API.site.appending(path: "chat/\(chat.slug)") }

    /// The newest photos of the messages that are loaded, because Slipmat has no list of all photos.
    private var recentPhotos: [PhotoItem] {
        var seen: Set<URL> = []
        let urls = chat.messages.reversed().compactMap { $0.meta?.imagePreviews?.first?.url.flatMap { URL(string: $0) } }
        return urls.filter { seen.insert($0).inserted }.prefix(20).map { PhotoItem(url: $0) }
    }

    /// Online members first, then those seen most recently.
    private func sorted(_ pids: [String]) -> [Profile] {
        pids.compactMap { chats.profiles[$0] }.sorted { a, b in
            let isOnline = chats.isOnline(a.pid)
            if isOnline != chats.isOnline(b.pid) { return isOnline }
            // ISO 8601 times of one zone sort as text.
            if !isOnline, a.lastSeen != b.lastSeen { return (a.lastSeen ?? "") > (b.lastSeen ?? "") }
            return a.nick.localizedCaseInsensitiveCompare(b.nick) == .orderedAscending
        }
    }

    private var hasActionProblem: Binding<Bool> {
        Binding(get: { actionProblem != nil }, set: { if !$0 { actionProblem = nil } })
    }

    private func load() async {
        loadProblem = nil
        do {
            try await chats.loadRoom(of: chat)
        } catch {
            loadProblem = error.localizedDescription
        }
    }

    private func change(
        orSay title: String = "Could not save the change", _ action: @escaping @MainActor () async throws -> Void
    ) {
        Task {
            do {
                try await action()
            } catch {
                actionProblemTitle = title
                actionProblem = error.localizedDescription
            }
        }
    }

    private func leave() {
        isLeaving = true
        change(orSay: "Could not leave \(chat.name)") {
            defer { isLeaving = false }
            try await chats.leave(chat)
        }
    }

    private func copyLink() {
        Clipboard.copy(link.absoluteString)
        hasCopiedLink = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            hasCopiedLink = false
        }
    }
}

struct ActionTile: View {
    let title: String
    let symbol: String
    var color = Theme.link

    var body: some View {
        VStack(spacing: 5) {
            Symbol(symbol, size: 19)
                .frame(height: 24)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
        .frame(height: 62)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var color = Color.white

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(Theme.muted)
            Text(value)
                .font(.system(size: 17))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if !os(Android)
        // Android takes a tap anywhere in the row without this.
        .contentShape(Rectangle())
        #endif
    }
}

struct MemberRow: View {
    @Environment(ChatSession.self) private var chats
    let person: Profile
    let isOperator: Bool

    var body: some View {
        HStack(spacing: 12) {
            Avatar(
                photoURL: person.photoUrl.flatMap { URL(string: $0) }, initials: Avatar.initials(of: person.nick),
                colorKey: person.pid, size: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.nick)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                Text(chats.status(of: person.pid))
                    .font(.system(size: 14))
                    .foregroundStyle(chats.isOnline(person.pid) ? Theme.link : Theme.muted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            if isOperator {
                Text("admin")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(height: 60)
        #if !os(Android)
        .accessibilityElement(children: .combine)
        #endif
    }
}

private extension View {
    func infoCard() -> some View {
        let row = listRowBackground(Theme.panel)
        #if os(Android)
        // Skip cannot tint a separator.
        return row
        #else
        return row.listRowSeparatorTint(Theme.line)
        #endif
    }

    @ViewBuilder func onScroll(past distance: CGFloat, isPast: Binding<Bool>) -> some View {
        if #available(iOS 18, macOS 15, *) {
            onScrollGeometryChange(for: Bool.self, of: { $0.contentOffset.y + $0.contentInsets.top > distance }) {
                isPast.wrappedValue = $1
            }
        } else {
            self
        }
    }
}
