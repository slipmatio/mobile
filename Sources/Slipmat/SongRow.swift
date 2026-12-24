import SwiftUI

/// Where the user is in the requests. All screens in there share it.
@MainActor @Observable final class RequestNavigation {
    enum Screen: Hashable, Identifiable {
        case artist(SongArtist)
        case genre(Genre)
        case artists

        /// For the reason, see "a pushed screen shows the screen that was there before" in `learnings.md`.
        var id: String {
            switch self {
            case .artist(let artist): "artist/\(artist.id)"
            case .genre(let genre): "genre/\(genre.id)"
            case .artists: "artists"
            }
        }
    }

    var path: [Screen] = []
    /// The song in the request sheet.
    var song: Song?
    /// The sheet for a shout-out without a song is open.
    var isShoutingOut = false
    /// Grows each time that the user leaves the search, whose keyboard would come back later.
    private(set) var leaveCount = 0

    func open(_ screen: Screen) {
        leaveCount += 1
        path.append(screen)
    }

    func open(_ song: Song) {
        leaveCount += 1
        self.song = song
    }
}

/// A song in a list. A tap opens the request sheet.
struct SongRow: View {
    @Environment(RequestNavigation.self) private var navigation
    let song: Song

    var body: some View {
        HStack(spacing: 4) {
            Button {
                navigation.open(song)
            } label: {
                HStack(spacing: 12) {
                    SongCover(song, size: .row, side: 48)
                    SongText(title: song.title, detail: song.detail)
                }
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(.plain)
            SongStateButton(song: song)
        }
        .songRowHeight()
    }
}

/// At the end of the row of a song: +, that the user has requested it, or the votes.
struct SongStateButton: View {
    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    let song: Song

    var body: some View {
        switch room.state(of: song) {
        case .available:
            if room.canRequest {
                Button {
                    navigation.open(song)
                } label: {
                    PlusBadge()
                        .frame(width: 44, height: 44, alignment: .trailing)
                        #if !os(Android)
                        .contentShape(Rectangle())
                        #endif
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Request \(song.title)")
            }
        case .requested, .wanted:
            SongBadge(song: song)
        }
    }
}

struct PlusBadge: View {
    var body: some View {
        Symbol("plus", size: 15)
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(Color.white.opacity(0.1))
            .clipShape(Circle())
    }
}

/// The votes for a song that someone has requested, or that the user has.
struct SongBadge: View {
    @Environment(RequestRoom.self) private var room
    let song: Song

    var body: some View {
        if let request = room.request(for: song) {
            if room.isOwn(request) { RequestedBadge() } else { VoteButton(request: request) }
        }
    }
}

/// The two lines beside a cover.
struct SongText: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
            }
        }
        .lineLimit(1)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RequestedBadge: View {
    var body: some View {
        HStack(spacing: 5) {
            Symbol("checkmark", size: 11)
            Text("Requested")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(Theme.friend)
        .padding(.horizontal, 10)
        .frame(minHeight: 32)
        .background(Theme.friend.opacity(0.14))
        .clipShape(Capsule())
    }
}

/// The votes for a request. A tap adds the vote of the user, or takes it back.
struct VoteButton: View {
    @Environment(RequestRoom.self) private var room
    let request: SongRequest

    var body: some View {
        Button {
            Task { await room.toggleVote(request) }
        } label: {
            HStack(spacing: 5) {
                Symbol("arrow.up", size: 12)
                Text(request.votes == 0 ? "Vote" : "\(request.votes)")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(minWidth: 52, minHeight: 32)
            .background(request.hasVoted ? Theme.accent : Color.white.opacity(0.1))
            .clipShape(Capsule())
            .frame(minHeight: 44)
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: request.hasVoted)
        .accessibilityLabel("\(request.hasVoted ? "Remove vote" : "Vote") for \(request.target.title), \(request.votes)")
    }
}

/// An artist in a list. A tap opens their page.
struct ArtistRow: View {
    @Environment(RequestNavigation.self) private var navigation
    let artist: SongArtist

    var body: some View {
        Button {
            navigation.open(.artist(artist))
        } label: {
            HStack(spacing: 12) {
                SongCover(artist, size: .row, side: 48)
                SongText(title: artist.name, detail: "Artist · \(artist.songCount)")
                Symbol("chevron.right", size: 13)
                    .foregroundStyle(Theme.muted)
                    .padding(.trailing, 8)
            }
            .songRowHeight()
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// A row of a list in the requests, which has no lines.
    func requestRow(leading: CGFloat = 16, trailing: CGFloat = 16, background: Color = .clear) -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: leading, bottom: 0, trailing: trailing))
            .listRowBackground(background)
            .listRowSeparator(.hidden)
    }

    /// All rows of songs and artists have the same height. The space keeps large text apart from the next row.
    func songRowHeight() -> some View {
        frame(minHeight: 54).padding(.vertical, 5)
    }

    func requestList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            #if !os(Android)
            .environment(\.defaultMinListRowHeight, 1)
            .softTopEdge()
            #endif
    }

    #if !os(Android)
    /// Without this, iOS draws a line below the bar of some lists.
    @ViewBuilder private func softTopEdge() -> some View {
        if #available(iOS 26, macOS 26, *) { scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }
    #endif
}
