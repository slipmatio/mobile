import SwiftUI

struct ChannelInfoView: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    let openProfile: (_ pid: String) -> Void
    @State private var loadProblem: String?
    @State private var problem: ActionProblem?
    @State private var asksToLeave = false
    @State private var isLeaving = false
    @State private var photo: PhotoItem?

    var body: some View {
        InfoList(title: chat.name, backdrop: (Theme.avatarColor(chat.slug), chat.photoURL), photo: $photo, problem: $problem) {
            InfoHeader(
                name: chat.name, status: chats.status(of: chat),
                openPhoto: chat.photoURL.map { url in { photo = PhotoItem(url: url) } }
            ) {
                ChatAvatar(chat: chat, size: 112)
            } actions: {
                actions
            }
        } content: {
            about
            // Not a condition: see "a gap where a list leaves out a section" in `learnings.md`.
            ForEach(chat.recentPhotos.isEmpty ? [] : ["Recent photos"], id: \.self) { title in
                PhotoSection(title: title, photos: chat.recentPhotos) { photo = $0 }
            }
            members
        }
        .task(id: chats.loadCount) { await load() }
    }

    @ViewBuilder private var actions: some View {
        ChatAlertMenu(chat: chat, problem: $problem) { mode in
            ActionTile(
                title: mode == .mentions ? "Mentions" : mode == .muted ? "Muted" : "Alerts",
                symbol: mode == .muted ? "bell.slash.fill" : "bell.fill")
        }
        PinButton(chat: chat, problem: $problem)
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

    private var about: some View {
        Section {
            if let topic = chat.room?.topic, !topic.isEmpty {
                InfoRow(label: "Topic", value: topic)
                    .contextMenu {
                        Button("Copy") { Clipboard.copy(topic) }
                    }
                    .infoCard()
            }
            CopyRow(label: "Link", value: link.shortText, text: link.absoluteString)
                .infoCard()
            if let date = chat.room?.createdAt {
                InfoRow(label: "Created", value: date.formatted(date: .long, time: .omitted))
                    .infoCard()
            }
        }
    }

    @ViewBuilder private var members: some View {
        if let room = chat.room {
            let people = sorted(room.members ?? [])
            let operators = Set(room.ops ?? [])
            Section {
                ForEach(people, id: \.pid) { person in
                    PersonRow(person: person, note: operators.contains(person.pid) ? "admin" : nil) {
                        openProfile(person.pid)
                    }
                }
            } header: {
                InfoTitle(people.count == 1 ? "1 member" : "\(people.count) members")
            }
        } else {
            LoadingSection(problem: loadProblem) { await load() }
        }
    }

    private var link: URL { API.site.appending(path: "chat/\(chat.slug)") }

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

    private func load() async {
        loadProblem = nil
        do {
            try await chats.loadRoom(of: chat)
        } catch {
            loadProblem = error.localizedDescription
        }
    }

    private func leave() {
        isLeaving = true
        $problem.attempt(orSay: "Could not leave \(chat.name)") {
            defer { isLeaving = false }
            try await chats.leave(chat)
        }
    }
}

struct ChatAlertMenu<Label: View>: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    var live = false
    @Binding var problem: ActionProblem?
    @ViewBuilder let label: (ChatAlerts.Mode) -> Label

    var body: some View {
        let current = live ? chat.alerts.live : chat.alerts.regular
        Menu {
            ForEach(ChatAlerts.Mode.allCases, id: \.self) { mode in
                Button {
                    $problem.attempt { try await chats.setAlerts(mode, in: chat, live: live) }
                } label: {
                    if mode == current {
                        SymbolLabel(mode.title, symbol: "checkmark")
                    } else {
                        Text(mode.title)
                    }
                }
            }
        } label: {
            label(current)
        }
        #if os(Android)
        .composeModifier { MenuStyleModifier(hex: Theme.panelHex) }
        #endif
        .disabled(chat.savingAlerts)
        .accessibilityLabel(Text("Chat alerts: \(current.title)"))
    }
}

struct MuteButton: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    @Binding var problem: ActionProblem?

    var body: some View {
        Button {
            $problem.attempt { try await chats.toggleMute(chat) }
        } label: {
            ActionTile(
                title: chat.isMuted ? "Unmute" : "Mute",
                symbol: chat.isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill")
        }
    }
}

struct PinButton: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    @Binding var problem: ActionProblem?

    var body: some View {
        let isPinned = chats.pinnedSlugs.contains(chat.slug)
        Button {
            $problem.attempt { try await chats.togglePin(chat) }
        } label: {
            ActionTile(title: isPinned ? "Unpin" : "Pin", symbol: isPinned ? "pin.slash.fill" : "pin.fill")
        }
    }
}

@MainActor extension Binding<ActionProblem?> {
    /// Does what the user asked for, and shows why if it fails.
    func attempt(
        orSay title: String = "Could not save the change", _ action: @escaping @MainActor () async throws -> Void
    ) {
        Task {
            do {
                try await action()
            } catch {
                wrappedValue = ActionProblem(title: title, reason: error.localizedDescription)
            }
        }
    }
}

extension URL {
    /// The address as people write it, such as "slipmat.io/chat".
    var shortText: String {
        let text = absoluteString.replacing(/^https?:\/\/(www\.)?/, with: "")
        return text.hasSuffix("/") ? String(text.dropLast()) : text
    }
}
