import SwiftUI

struct ProfileView: View {
    private enum Card {
        case friendRequest, facts, links, communityPhotos, chatPhotos, channels, friends, loading
    }

    @Environment(ChatSession.self) private var chats
    @Environment(\.openURL) private var openURL
    let pid: String
    /// Whether the user came here from the direct messages with the person.
    let isFromDirectChat: Bool
    let open: (ChatScreen) -> Void
    @State private var page: ProfilePage?
    @State private var community: CommunityPage?
    @State private var friends: [Friend] = []
    @State private var now = Date.now
    @State private var loadProblem: String?
    @State private var problem: ActionProblem?
    @State private var isSaving = false
    @State private var asksToBlock = false
    @State private var asksToUnfriend = false
    @State private var photo: PhotoItem?

    var body: some View {
        InfoList(title: person?.title ?? "", backdrop: (Theme.avatarColor(pid), person?.photo), photo: $photo, problem: $problem) {
            if let person { header(person) }
        } content: {
            ForEach(cards, id: \.self) { section($0) }
        }
        .sensoryFeedback(.success, trigger: page?.friendshipStatus, condition: isWelcome)
        .task(id: chats.loadCount) { await load() }
        .task { await keepTime() }
    }

    private func isWelcome(_ old: Friendship?, _ new: Friendship?) -> Bool {
        old != nil && (new == .friend || new == .requestSent)
    }

    private var person: Profile? { chats.profiles[pid] }
    private var isOwn: Bool { pid == chats.account.pid }
    private var isBot: Bool { pid == Profile.botPID }
    /// A block also hides the messages, but the user can hide them without a block.
    private var isIgnored: Bool { chats.ignoredPIDs.contains(pid) }
    private var isBlocked: Bool { page?.friendshipStatus == .blocked }
    private var directChat: Chat? { chats.directChat(with: pid) }

    // MARK: Header

    private func header(_ person: Profile) -> some View {
        InfoHeader(
            name: person.title, status: isBot ? "bot" : chats.status(of: pid), isOnline: !isBot && chats.isOnline(pid),
            isSupporter: person.isSupporter == true, openPhoto: largePhoto.map { url in { photo = PhotoItem(url: url) } }
        ) {
            Avatar(person, size: 112)
        } actions: {
            if isOwn {
                Button {
                    openURL(API.site.appending(path: "account/profile/"))
                } label: {
                    ActionTile(title: "Edit Profile", symbol: "pencil")
                }
            } else if isBlocked || isIgnored {
                Button {
                    change(orSay: "Could not show the messages of \(person.nick)") {
                        if isBlocked { try await chats.unblock(pid) } else { try await chats.unignore(pid) }
                    }
                } label: {
                    // Only the page tells which of the two it is.
                    let isKnown = page != nil && !isSaving
                    ActionTile(
                        title: !isKnown ? " " : isBlocked ? "Unblock" : "Unignore", symbol: "hand.raised.slash.fill")
                }
                .disabled(isSaving || page == nil)
            } else if !isBot {
                actions(person)
            }
        }
    }

    /// The Community has the profile photo in a larger size.
    private var largePhoto: URL? {
        community?.photos?.first { $0.id == community?.profilePhotoId }.flatMap { URL(web: $0.url) } ?? person?.photo
    }

    @ViewBuilder private func actions(_ person: Profile) -> some View {
        if !isFromDirectChat {
            Button {
                $problem.attempt(orSay: "Could not open the chat") { open(.chat(try await chats.startDirectChat(with: pid))) }
            } label: {
                ActionTile(title: "Message", symbol: "bubble.left.fill")
            }
        }
        if let directChat {
            MuteButton(chat: directChat, problem: $problem)
            if isFromDirectChat { PinButton(chat: directChat, problem: $problem) }
        }
        friendButton(person)
        Button {
            asksToBlock = true
        } label: {
            ActionTile(title: "Block", symbol: "hand.raised.fill", color: Theme.danger)
        }
        .disabled(isSaving)
        .confirmationDialog("Block \(person.nick)?", isPresented: $asksToBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                change(orSay: "Could not block \(person.nick)") { try await chats.block(pid) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You will not see their messages, and they cannot send you direct messages. Slipmat does not tell them.")
        }
    }

    @ViewBuilder private func friendButton(_ person: Profile) -> some View {
        switch page?.friendshipStatus {
        case .notFriends, .declinedByUser:
            Button {
                change(orSay: "Could not send the friend request") {
                    if page?.friendshipStatus == .declinedByUser {
                        // Slipmat refuses a new request while the declined one exists.
                        try await chats.answerFriendRequest(of: pid, accept: true)
                    } else {
                        try await chats.askToBeFriends(pid)
                    }
                }
            } label: {
                ActionTile(title: "Add Friend", symbol: "person.badge.plus")
            }
            .disabled(isSaving)
        case .requestSent:
            ActionTile(title: "Requested", symbol: "clock", color: Theme.muted)
        case .friend:
            Button {
                asksToUnfriend = true
            } label: {
                ActionTile(title: "Friends", symbol: "person.fill.checkmark", color: Theme.friend)
            }
            .disabled(isSaving)
            .confirmationDialog(
                "Remove \(person.nick) from your friends?", isPresented: $asksToUnfriend, titleVisibility: .visible
            ) {
                Button("Remove Friend", role: .destructive) {
                    change(orSay: "Could not remove \(person.nick)") { try await chats.removeFriend(pid) }
                }
                Button("Cancel", role: .cancel) {}
            }
        case .requestReceived, .declined, .blocked, .own:
            EmptyView()
        case nil:
            // Keeps the place of the button until the status loads.
            if loadProblem == nil { ActionTile(title: " ", symbol: "clock", color: .clear) }
        }
    }

    // MARK: Cards

    /// The cards that have content. See "a gap where a list leaves out a section" in `learnings.md`.
    private var cards: [Card] {
        guard person != nil else { return [.loading] }
        var cards: [Card] = page?.friendshipStatus == .requestReceived ? [.friendRequest, .facts] : [.facts]
        if !links.isEmpty { cards.append(.links) }
        if !communityPhotos.isEmpty { cards.append(.communityPhotos) }
        if !chatPhotos.isEmpty { cards.append(.chatPhotos) }
        if !sharedChannels.isEmpty { cards.append(.channels) }
        if !friends.isEmpty { cards.append(.friends) }
        if loadProblem != nil { cards.append(.loading) }
        return cards
    }

    @ViewBuilder private func section(_ card: Card) -> some View {
        switch card {
        case .friendRequest: friendRequest
        case .facts: facts
        case .links: linkSection
        case .communityPhotos: PhotoSection(title: "Community photos", photos: communityPhotos) { photo = $0 }
        case .chatPhotos: PhotoSection(title: "Photos in your chat", photos: chatPhotos) { photo = $0 }
        case .channels: channelSection
        case .friends: friendSection
        case .loading: LoadingSection(problem: loadProblem) { await load() }
        }
    }

    private var friendRequest: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Symbol("person.badge.plus", size: 18)
                        .foregroundStyle(Theme.friend)
                        .frame(width: 42, height: 42)
                        .background(Theme.friend.opacity(0.16))
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Friend request")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("\(person?.nick ?? "") wants to be friends")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.muted)
                    }
                }
                HStack(spacing: 8) {
                    answerButton("Decline", accept: false)
                    answerButton("Accept", accept: true)
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            }
            .card(EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
        }
    }

    private func answerButton(_ title: String, accept: Bool) -> some View {
        Button {
            change(orSay: "Could not answer the friend request") {
                try await chats.answerFriendRequest(of: pid, accept: accept)
            }
        } label: {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(accept ? Theme.accent : Color.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private var facts: some View {
        Section {
            if let person, person.title != person.nick {
                CopyRow(label: "Username", value: "@\(person.nick)", text: "@\(person.nick)")
                    .infoCard()
            }
            if let place = person?.place {
                InfoRow(label: "Location", value: place)
                    .infoCard()
            }
            if !isOwn, let time = person?.localTime(at: now) {
                InfoRow(label: "Local time", value: time)
                    .infoCard()
            }
            if let birthday = community?.birthday(at: now) {
                InfoRow(label: "Birthday", value: birthday)
                    .infoCard()
            }
            if let date = person?.dateJoined {
                InfoRow(label: "Joined Slipmat", value: date.formatted(.dateTime.month(.wide).year()))
                    .infoCard()
            }
        }
    }

    private var links: [URL] {
        guard let person, person.isCommunityMember == true else { return [] }
        return [API.site.appending(path: "community/\(person.nick)")] + (community?.links ?? [])
    }

    private var linkSection: some View {
        Section {
            ForEach(links, id: \.self) { url in
                Button {
                    openURL(url)
                } label: {
                    Text(url.shortText)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.link)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contextMenu {
                    Button("Copy") { Clipboard.copy(url.absoluteString) }
                }
                .infoCard()
            }
        } header: {
            InfoTitle("Links")
        }
    }

    private var communityPhotos: [PhotoItem] {
        (community?.photos ?? []).filter { $0.id != community?.profilePhotoId }.compactMap { photo in
            URL(web: photo.url).map { PhotoItem(url: $0, thumbnail: URL(web: photo.thumbnailUrl)) }
        }
    }

    private var chatPhotos: [PhotoItem] { directChat?.recentPhotos ?? [] }

    private var sharedChannels: [Chat] { isOwn ? [] : chats.sharedChannels(with: pid, community) }

    private var channelSection: some View {
        let channels = sharedChannels
        return Section {
            ForEach(channels) { chat in
                Button {
                    open(.chat(chat))
                } label: {
                    ItemRow(title: chat.name, status: chat.room == nil ? nil : chats.status(of: chat)) {
                        ChatAvatar(chat: chat, size: 42)
                    }
                }
                .itemCard()
            }
        } header: {
            InfoTitle(channels.count == 1 ? "1 channel in common" : "\(channels.count) channels in common")
        }
    }

    private var friendSection: some View {
        let count = page?.commonFriendCount ?? 0
        return Section {
            ForEach(friends) { friend in
                if let person = chats.profiles[friend.pid] {
                    PersonRow(person: person) { open(.profile(pid: friend.pid)) }
                }
            }
            if friends.count < count {
                Button {
                    $problem.attempt(orSay: "Could not load the friends") { try await showAllFriends() }
                } label: {
                    Text("Show all \(count)")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.link)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .infoCard()
            }
        } header: {
            InfoTitle(count == 1 ? "1 friend in common" : "\(count) friends in common")
        }
    }

    // MARK: Actions

    private func load() async {
        loadProblem = nil
        guard !isBot else { return await chats.loadUnknownProfiles([pid]) }
        do {
            let page = try await chats.profilePage(of: pid)
            withAnimation { self.page = page }
            async let known: Void = chats.loadUnknownProfiles(page.commonFriendsPreview.map(\.pid))
            let community = page.profile.isCommunityMember == true
                ? try await chats.communityPage(of: page.profile.nick) : nil
            await known
            withAnimation {
                self.community = community
                friends = page.commonFriendsPreview
            }
        } catch {
            if !Task.isCancelled { loadProblem = error.localizedDescription }
        }
    }

    /// Does what the user asked for, and shows what Slipmat makes of it.
    private func change(orSay title: String, _ action: @escaping @MainActor () async throws -> Void) {
        isSaving = true
        $problem.attempt(orSay: title) {
            defer { isSaving = false }
            try await action()
            await load()
        }
    }

    private func showAllFriends() async throws {
        let all = try await chats.commonFriends(with: pid)
        await chats.loadUnknownProfiles(all.map(\.pid))
        withAnimation { friends = all }
    }

    /// Moves the clock of the person at each full minute.
    private func keepTime() async {
        while !Task.isCancelled {
            now = .now
            let seconds = 60 - now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
            try? await Task.sleep(for: .seconds(seconds))
        }
    }
}
