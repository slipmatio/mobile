import SwiftUI

/// All requests, those with the most votes first.
struct QueueView: View {
    private enum Row: Identifiable {
        case caption
        case heading(String)
        case item(QueueItem)

        var id: String {
            switch self {
            case .caption: "caption"
            case .heading(let title): "heading/\(title)"
            case .item(let item): item.id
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
                                if case .item(let item) = row { room.song(of: item).artwork } else { nil }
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
        let soon = room.queue.filter { $0.status == .queued }
        let pending = room.queue.filter { $0.status == .pending }
        let handled = room.queue.filter {
            $0.status == .completed || !$0.own.isEmpty && ($0.status == .unavailable || $0.status == .dismissed)
        }.sorted { $0.requests[0].createdAt > $1.requests[0].createdAt }
        var rows = [Row.caption]
        for (title, items) in [("Playing soon", soon), ("Up for votes", pending), ("Played", handled)]
        where !items.isEmpty {
            rows.append(.heading(title))
            rows += items.map(Row.item)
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
        case .item(let item):
            QueueRow(item: item)
        }
    }
}

struct QueueRow: View {
    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    @Environment(ChatSession.self) private var chats
    let item: QueueItem
    @State private var asksToWithdraw = false

    var body: some View {
        let song = room.song(of: item)
        HStack(spacing: 8) {
            Button {
                navigation.open(song)
            } label: {
                HStack(spacing: 12) {
                    SongCover(song, size: .row, side: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        SongText(
                            title: song.title,
                            detail: song.target.isArtist
                                ? "Any song"
                                : [song.target.credit, item.versions].filter { !$0.isEmpty }.joined(separator: " · "))
                        Text(requesters)
                            .font(.system(size: 13))
                            .foregroundStyle(!item.own.isEmpty ? Theme.friend : Theme.muted)
                            .lineLimit(1)
                    }
                }
                .opacity(item.isOpen ? 1 : 0.6)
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

    private var requesters: String {
        if !item.own.isEmpty {
            // Without the user.
            return switch item.wants - 1 {
            case 0: "Your request"
            case 1: "Your request · 1 vote"
            default: "Your request · \(item.wants - 1) votes"
            }
        }
        if item.requests.allSatisfy(\.isFromArtist) { return "Added by \(room.event.artist.name)" }
        var names: [String] = []
        for request in item.requests where !request.isFromArtist {
            let name = chats.profiles[request.requesterPID]?.nick ?? request.guestName
            if !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        // A space keeps the height until the names are known.
        return names.isEmpty ? " " : "By \(names.joined(separator: ", "))"
    }

    @ViewBuilder private var trailing: some View {
        if !item.isOpen {
            Text(item.status == .completed ? "Played" : "Not available")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.muted)
        } else if item.own.isEmpty {
            VoteButton(item: item)
        } else if !item.withdrawable.isEmpty {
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
            .withdrawDialog(isPresented: $asksToWithdraw, title: item.lead.target.title) {
                _ = await room.withdraw(item)
            }
        }
    }
}
