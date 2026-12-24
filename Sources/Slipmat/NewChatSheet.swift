import SwiftUI

/// The public channels and the friends that are not in the chat list.
struct NewChatSheet: View {
    private enum Part {
        case channels, friends
    }

    @Environment(ChatSession.self) private var chats
    @Environment(\.openURL) private var openURL
    let open: (Chat) -> Void
    @State private var directory: ChatDirectory?
    @State private var search = ""
    @State private var loadProblem: String?
    @State private var problem: ActionProblem?
    @State private var isOpening = false

    var body: some View {
        NavigationStack {
            list
                .themedScreen()
                .navigationTitle("New chat")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { CloseButton() }
                }
        }
        #if os(Android)
        // Skip draws the handle above the sheet.
        .presentationDragIndicator(.hidden)
        #endif
        .preferredColorScheme(.dark)
        .problemAlert($problem)
        .task { await load() }
    }

    private var list: some View {
        let channels = channels
        let friends = friends
        // While the user searches, only the parts that have a result.
        let parts: [Part] = [.channels, .friends].filter {
            query.isEmpty || !($0 == .channels ? channels.isEmpty : friends.isEmpty)
        }
        return List {
            if directory == nil {
                LoadingSection(problem: loadProblem) { await load() }
            } else {
                ForEach(parts, id: \.self) { part in
                    switch part {
                    case .channels: channelSection(channels)
                    case .friends: friendSection(friends)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        #if os(Android)
        .listSectionCornerRadius(20)
        #endif
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .searchable(text: $search, placement: .alwaysVisible, prompt: "Search")
        .disabled(isOpening)
        .overlay {
            if directory != nil, parts.isEmpty {
                Text("No channels or friends match “\(query)”")
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(32)
            }
        }
    }

    private var query: String { search.trimmingCharacters(in: .whitespaces) }

    private var channels: [PublicChannel] {
        (directory?.channels ?? []).filter { channel in
            chats.chat(channel.slug) == nil
                && (query.isEmpty || [channel.name, channel.slug, channel.topic ?? ""].contains {
                    $0.localizedCaseInsensitiveContains(query)
                })
        }
    }

    private var friends: [Friend] {
        (directory?.friends ?? []).filter {
            chats.directChat(with: $0.pid) == nil
                && (query.isEmpty || $0.username.localizedCaseInsensitiveContains(query))
        }
    }

    private func channelSection(_ channels: [PublicChannel]) -> some View {
        Section {
            ForEach(channels) { channel in
                Button {
                    enter(orSay: "Could not join \(channel.name)") { try await chats.join(channel.slug) }
                } label: {
                    ItemRow(
                        title: channel.name, status: channel.topic,
                        note: channel.memberCount == 1 ? "1 member" : "\(channel.memberCount) members"
                    ) {
                        Avatar(photoURL: nil, initials: nil, colorKey: channel.slug, size: 42)
                    }
                }
                .itemCard()
            }
            if channels.isEmpty { emptyRow("You are in all public channels.") }
        } header: {
            InfoTitle("Channels")
        }
    }

    private func friendSection(_ friends: [Friend]) -> some View {
        Section {
            ForEach(friends) { friend in
                Button {
                    enter(orSay: "Could not open the chat") { try await chats.startDirectChat(with: friend.pid) }
                } label: {
                    ItemRow(title: friend.username, status: nil) {
                        Avatar(friend, size: 42)
                            .onlineDot(chats.isOnline(friend.pid), on: Theme.panel)
                    }
                }
                .itemCard()
            }
            if directory?.friends.isEmpty == true {
                emptyRow("You have no friends on Slipmat yet.")
                Button {
                    openURL(API.site.appending(path: "account/friends/"))
                } label: {
                    Text("Find friends on the website")
                        .foregroundStyle(Theme.link)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .infoCard()
            } else if friends.isEmpty {
                emptyRow("You have a chat with each of your friends.")
            }
        } header: {
            InfoTitle("Friends")
        }
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .infoCard()
    }

    private func load() async {
        loadProblem = nil
        do {
            directory = try await chats.directory()
        } catch {
            if !Task.isCancelled { loadProblem = error.localizedDescription }
        }
    }

    private func enter(orSay title: String, _ chat: @escaping @MainActor () async throws -> Chat) {
        isOpening = true
        $problem.attempt(orSay: title) {
            defer { isOpening = false }
            open(try await chat())
        }
    }
}
