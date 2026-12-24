import SwiftUI

/// The artist of the live event: a large photo, Follow and the links to their sites.
struct LiveArtistView: View {
    @Environment(LiveStore.self) private var live

    var body: some View {
        GeometryReader { geometry in
            let top = geometry.safeAreaInsets.top
            ScrollView {
                if let artist = live.event?.artist {
                    if geometry.size.width > geometry.size.height {
                        let side = min(geometry.size.height, geometry.size.width * 0.4)
                        HStack(alignment: .top, spacing: 24) {
                            photo(artist, width: side, height: side)
                                .clipShape(RoundedRectangle(cornerRadius: 20))
                            VStack(alignment: .leading, spacing: 18) {
                                ArtistTitle(artist: artist)
                                ArtistDetails(artist: artist)
                            }
                        }
                        .padding(.top, top)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                    } else {
                        VStack(alignment: .leading, spacing: 18) {
                            photo(artist, width: geometry.size.width, height: min(geometry.size.width, 460))
                                .overlay(alignment: .bottomLeading) {
                                    ArtistTitle(artist: artist)
                                        .padding(.horizontal, 20)
                                        .padding(.top, 90)
                                        .background {
                                            LinearGradient(
                                                colors: [.clear, Theme.background.opacity(0.75), Theme.background],
                                                startPoint: .top, endPoint: .bottom)
                                        }
                                }
                            ArtistDetails(artist: artist)
                                .padding(.horizontal, 20)
                        }
                        .padding(.bottom, 24)
                    }
                }
            }
            .withoutTopBlur()
            .ignoresSafeArea(edges: .top)
        }
        .themedScreen()
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func photo(_ artist: Event.Artist, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Theme.avatarColor(artist.slug)
            LinearGradient(
                colors: [.clear, Color(hex: 0x0D113C).opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(Avatar.initials(of: artist.name))
                .font(.system(size: 120, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
            if let url = artist.photo {
                RemotePhoto(url: url.forLargeView, maxPixels: 1200)
                    #if !os(Android)
                    .allowsHitTesting(false)
                    #endif
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .accessibilityHidden(true)
    }
}

struct ArtistTitle: View {
    @Environment(ChatSession.self) private var chats
    let artist: Event.Artist

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(artist.name)
                .font(.system(size: 34, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            // A space keeps the height until the count is known.
            Text(followers ?? " ")
                .font(.system(size: 16))
                .foregroundStyle(Theme.preview)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var followers: String? {
        chats.follows.artists[artist.slug].map { detail in
            detail.followerCount == 1 ? "1 follower" : "\(detail.followerCount.formatted()) followers"
        }
    }
}

/// Follow and the links, when they have loaded.
struct ArtistDetails: View {
    @Environment(ChatSession.self) private var chats
    let artist: Event.Artist
    @State private var loadProblem: String?
    @State private var problem: ActionProblem?
    @State private var asksToUnfollow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) { content }
            .problemAlert($problem)
            .task(id: artist.slug) { await load() }
    }

    @ViewBuilder private var content: some View {
        if let detail = chats.follows.artists[artist.slug] {
            followButton
            if !detail.links.isEmpty { ServiceLinkButtons(links: detail.links) }
        } else {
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
        }
    }

    private var followButton: some View {
        let isFollowing = chats.follows.isFollowing(artist.slug) == true
        return Button {
            if isFollowing { asksToUnfollow = true } else { chats.follow(artist, problem: $problem) }
        } label: {
            HStack(spacing: 8) {
                Symbol(isFollowing ? "checkmark" : "person.badge.plus", size: 16)
                Text(isFollowing ? "Following" : "Follow")
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(isFollowing ? Color.white.opacity(0.12) : Theme.accent)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(chats.follows.isSaving)
        .sensoryFeedback(.success, trigger: isFollowing) { !$0 && $1 }
        .alert("Unfollow \(artist.name)?", isPresented: $asksToUnfollow) {
            Button("Unfollow", role: .destructive) {
                $problem.attempt(orSay: "Could not unfollow \(artist.name)") {
                    try await chats.follows.setFollowing(false, artist.slug)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Their channel stays in your chats.")
        }
    }

    private func load() async {
        loadProblem = nil
        do {
            try await chats.follows.load(artist.slug)
        } catch {
            if !Task.isCancelled { loadProblem = error.localizedDescription }
        }
    }
}

/// Only for artists whom the user does not follow yet.
struct FollowButton: View {
    @Environment(ChatSession.self) private var chats
    let artist: Event.Artist
    /// Of the page, because this button is gone while Slipmat answers.
    @Binding var problem: ActionProblem?

    var body: some View {
        // For the reason of the stack, see "a view appears without its transition" in `learnings.md`.
        HStack(spacing: 0) {
            if chats.follows.isFollowing(artist.slug) == false {
                Button {
                    chats.follow(artist, problem: $problem)
                } label: {
                    HStack(spacing: 6) {
                        Symbol("plus", size: 12)
                        Text("Follow")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .fixedSize()
                    .eventButton(isWide: false, color: Theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Follow \(artist.name)")
                .transition(.opacity)
                .id("follow")
            }
        }
        .animation(.easeOut(duration: 0.2), value: chats.follows.isFollowing(artist.slug))
        .sensoryFeedback(.success, trigger: chats.follows.isFollowing(artist.slug)) { $0 == false && $1 == true }
    }
}

private extension ChatSession {
    func follow(_ artist: Event.Artist, problem: Binding<ActionProblem?>) {
        problem.attempt(orSay: "Could not follow \(artist.name)") {
            try await self.follows.setFollowing(true, artist.slug)
        }
    }
}
