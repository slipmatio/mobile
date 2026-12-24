import SwiftUI

/// All requests, those with the most votes first.
struct QueueView: View {
    private enum Row: Identifiable {
        case caption
        case heading(String)
        case request(SongRequest)

        var id: String {
            switch self {
            case .caption: "caption"
            case .heading(let title): "heading/\(title)"
            case .request(let request): request.id
            }
        }
    }

    @Environment(RequestRoom.self) private var room
    @Environment(ChatSession.self) private var chats
    let browse: () -> Void

    var body: some View {
        content
            .requestScreen()
            .navigationTitle("Queue")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { CloseButton() }
            }
            .task(id: room.requests.count) {
                await chats.loadUnknownProfiles(room.requests.map(\.requesterPID).filter { !$0.isEmpty })
            }
    }

    private var content: some View {
        let rows = rows
        return ZStack {
            if rows.count > 1 {
                List {
                    ForEach(rows) { row in
                        ZStack(alignment: .leading) { view(of: row) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .prefetchesCovers(after: row, in: rows) { row in
                                if case .request(let request) = row { room.song(of: request).artwork } else { nil }
                            }
                            .requestRow(trailing: 12)
                    }
                }
                .requestList()
                .animation(.default, value: rows.map(\.id))
                .refreshable { await room.loadQueue() }
            } else if room.hasQueue {
                VStack(spacing: 20) {
                    RequestMessage(
                        symbol: "list.bullet", title: "Nothing here yet",
                        detail: room.canRequest
                            ? "Be the first to request a song from \(room.event.artist.name)."
                            : "\(room.event.artist.name) has no requests in the queue.")
                        .fixedSize(horizontal: false, vertical: true)
                    if room.canRequest {
                        Button(action: browse) {
                            Text("Find a song")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 22)
                                .frame(height: 44)
                                .background(Theme.accent)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if let problem = room.queueProblem {
                RequestMessage(symbol: "exclamationmark.circle.fill", title: "Could not get the queue", detail: problem)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var rows: [Row] {
        let soon = room.requests.filter { $0.status == .queued }
        let pending = room.requests.filter { $0.status == .pending }
        let handled = room.requests.filter {
            $0.status == .completed || room.isOwn($0) && ($0.status == .unavailable || $0.status == .dismissed)
        }.sorted { $0.createdAt > $1.createdAt }
        var rows = [Row.caption]
        for (title, requests) in [("Playing soon", soon), ("Up for votes", pending), ("Played", handled)]
        where !requests.isEmpty {
            rows.append(.heading(title))
            rows += requests.map(Row.request)
        }
        return rows
    }

    @ViewBuilder private func view(of row: Row) -> some View {
        switch row {
        case .caption:
            EventCaption()
                .padding(.leading, -16)
        case .heading(let title):
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 22)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
        case .request(let request):
            QueueRow(request: request)
        }
    }
}

struct QueueRow: View {
    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    @Environment(ChatSession.self) private var chats
    let request: SongRequest
    @State private var asksToWithdraw = false

    var body: some View {
        let song = room.song(of: request)
        HStack(spacing: 8) {
            Button {
                navigation.open(song)
            } label: {
                HStack(spacing: 12) {
                    SongCover(song, size: .row, side: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        SongText(title: song.title, detail: song.target.isArtist ? "Any song" : song.target.credit)
                        Text(requester)
                            .font(.system(size: 13))
                            .foregroundStyle(room.isOwn(request) ? Theme.friend : Theme.muted)
                            .lineLimit(1)
                    }
                }
                .opacity(request.isOpen ? 1 : 0.6)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(.plain)
            trailing
        }
        .frame(minHeight: 62)
        // Keeps large text apart from the next row.
        .padding(.vertical, 8)
    }

    private var requester: String {
        if room.isOwn(request) {
            return switch request.votes {
            case 0: "Your request"
            case 1: "Your request · 1 vote"
            default: "Your request · \(request.votes) votes"
            }
        }
        if request.isFromArtist { return "Added by \(room.event.artist.name)" }
        let name = chats.profiles[request.requesterPID]?.nick ?? request.guestName
        // A space keeps the height until the name is known.
        return name.isEmpty ? " " : "By \(name)"
    }

    @ViewBuilder private var trailing: some View {
        if !request.isOpen {
            Text(request.status == .completed ? "Played" : "Not available")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.muted)
        } else if !room.isOwn(request) {
            VoteButton(request: request)
        } else if request.status == .pending {
            Button {
                asksToWithdraw = true
            } label: {
                Text("Withdraw")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Capsule())
                    .frame(minHeight: 44)
                    #if !os(Android)
                    .contentShape(Rectangle())
                    #endif
            }
            .buttonStyle(.plain)
            .withdrawDialog(isPresented: $asksToWithdraw, title: request.target.title) {
                _ = await room.withdraw(request)
            }
        }
    }
}
