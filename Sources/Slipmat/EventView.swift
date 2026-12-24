import SwiftUI

/// The page of an event that has not started yet.
struct EventView: View {
    @Environment(EventStore.self) private var events
    @Environment(RequestStore.self) private var requests
    @Environment(LiveStore.self) private var live
    @Environment(ChatSession.self) private var chats
    @Environment(\.openURL) private var openURL
    @Environment(\.windowWidth) private var windowWidth
    @ScaledMetric private var textScale: CGFloat = 1
    /// As it was when the user opened the page.
    private let opened: Event
    /// As the lists last had it, because they drop an event that is over.
    @State private var event: Event
    @State private var info: EventInfo?
    @State private var loadProblem: String?
    @State private var problem: ActionProblem?
    @State private var requestRoom: RequestRoom?
    @State private var shoutoutRoom: RequestRoom?
    private static let buttonHeight: CGFloat = 50

    init(event: Event) {
        opened = event
        _event = State(initialValue: event)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                photo
                heading
                VStack(spacing: 12) { actions }
                LiveArtistStrip(artist: event.artist, problem: $problem) { openSite("\(event.artist.slug)/") }
                    .padding(.vertical, 12)
                    .background(Color.white.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                more
            }
            .frame(width: width)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
            .animation(.snappy(duration: 0.3), value: actionState)
        }
        .sheet(item: $shoutoutRoom) { ShoutoutSheet(room: $0) }
        .problemAlert($problem)
        .miniPlayerInset()
        .background(alignment: .top) { light }
        .themedScreen()
        #if os(Android)
        // The light of the photo is also behind the bar.
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .fullScreenCover(item: $requestRoom) { RequestsView(room: $0) }
        .onChange(of: listed, initial: true) {
            if let listed { event = listed }
        }
        // Only the page tells why an event is no longer in the lists.
        .task(id: isGone) { await load() }
        .task(id: RequestSource(event: event, loadCount: chats.loadCount)) { await requests.follow(event) }
        .task(id: chats.loadCount) { try? await chats.follows.load(event.artist.slug) }
    }

    private var listed: Event? { events.event(id: opened.id) }
    private var isGone: Bool { events.isLoaded && listed == nil }
    private var isCancelled: Bool { info?.status == "cancelled" }
    private var isOver: Bool { isCancelled || info?.status == "ended" || info?.status == "archived" }
    private var room: RequestRoom? { requests.openRoom(of: event) }
    private var wantsRSVPForRequests: Bool {
        info?.requestSession?.isOpen == true && event.interest?.myStatus == nil
    }

    private var width: CGFloat { min(windowWidth, 600) - 32 }
    private var isLarge: Bool { textScale > 1.3 }

    private var photo: some View {
        let shape = RoundedRectangle(cornerRadius: 22)
        return EventArtwork(url: event.photo, width: width, height: width * 9 / 16, isLarge: true)
            // Not the opacity of the photo, which would show the symbol behind it.
            .overlay { Theme.background.opacity(isOver ? 0.5 : 0) }
            .clipShape(shape)
            .overlay { shape.stroke(Color.white.opacity(0.14), lineWidth: 1) }
    }

    private var light: some View {
        EventBackdrop(event: event, zoom: 2.6)
            .frame(height: 520)
            .clipped()
            .mask { LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom) }
            .opacity(isOver ? 0.3 : 1)
            .ignoresSafeArea(edges: .top)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            if event.isOnAir, !isOver {
                HStack(spacing: 8) {
                    LiveBadge(isWarmup: event.isWarmup, font: font(13, .heavy))
                    if let time = event.airTime(at: events.now) {
                        Text(time)
                            .font(font(15, .semibold))
                            .foregroundStyle(Color(hex: 0xFFC9D3))
                    }
                }
            } else {
                Text(event.dayAndTime(events.now))
                    .font(font(16, .semibold))
                    .foregroundStyle(isOver ? Theme.muted : Theme.link)
            }
            Text(event.title)
                .font(font(28, .bold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            if !event.isOnAir, !isOver, let start = event.scheduledTime {
                Ticking(since: start) { now in
                    if let countdown = event.countdown(now) {
                        HStack(spacing: 6) {
                            Symbol("clock", size: 13)
                            Text(countdown)
                                .font(font(15, .medium))
                        }
                        .foregroundStyle(Theme.warning)
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var actions: some View {
        if isCancelled {
            notice("This event was cancelled", info?.cancellationNote ?? "")
        } else if isOver {
            notice("This event is over", "")
        } else if event.isOnAir {
            wideButton("Join now", color: .white, textColor: Color(hex: 0x6B0A22)) {
                live.open(event, openURL: openURL)
            }
        } else {
            if event.scheduledTime != opened.scheduledTime {
                notice("This event has moved", "It was planned for \(opened.dayAndTime(events.now)).")
            }
            if isLarge {
                rsvpButton
                goingCount
            } else {
                HStack(spacing: 16) {
                    rsvpButton
                    goingCount
                }
            }
            if let room {
                if room.session.takesSongs {
                    wideButton("Request songs", symbol: "music.note", color: .white.opacity(0.16)) {
                        requestRoom = room
                    }
                }
                if room.canShoutout {
                    wideButton("Send a shout-out", symbol: "megaphone.fill", color: .white.opacity(0.16)) {
                        shoutoutRoom = room
                    }
                }
            } else if wantsRSVPForRequests {
                let takesSongs = info?.requestSession?.takesSongs == true
                HStack(spacing: 6) {
                    Symbol(takesSongs ? "music.note" : "megaphone.fill", size: 12)
                    Text(takesSongs ? "RSVP to request songs" : "RSVP to send a shout-out")
                        .font(font(14, .medium))
                }
                .foregroundStyle(Theme.preview)
            }
        }
    }

    /// What moves the page when it changes.
    private var actionState: String {
        "\(event.status) \(isOver) \(room != nil) \(room?.canShoutout == true) \(wantsRSVPForRequests) \(event.interest?.goingCount ?? 0)"
    }

    private var rsvpButton: some View {
        RSVPButton(event: event, font: font(17, .semibold), isWide: true, minHeight: Self.buttonHeight)
    }

    @ViewBuilder private var goingCount: some View {
        if let count = event.interest?.goingCount, count > 0 {
            HStack(spacing: 7) {
                Symbol("person.2.fill", size: 15)
                Text("\(count.formatted()) going")
                    .font(font(16, .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Color(hex: 0xD0DBEA))
            .fixedSize()
        }
    }

    private func notice(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Symbol("exclamationmark.circle.fill", size: 19)
                .foregroundStyle(Theme.warning)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(font(16, .semibold))
                    .foregroundStyle(.white)
                if !detail.isEmpty {
                    Text(detail)
                        .font(font(15, .regular))
                        .foregroundStyle(Theme.preview)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Theme.warning.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func wideButton(
        _ title: String, symbol: String? = nil, color: Color, textColor: Color = .white, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Symbol(symbol, size: 16) }
                Text(title)
                    .font(font(17, .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(textColor)
            .eventButton(isWide: true, color: color, minHeight: Self.buttonHeight)
        }
        .buttonStyle(.plain)
    }

    /// Everything below the description waits for it, so that nothing moves when it comes.
    private var more: some View {
        ZStack(alignment: .top) {
            if info != nil || loadProblem != nil {
                VStack(alignment: .leading, spacing: 20) {
                    if let info {
                        let blocks = PostBlock.blocks(of: info.descriptionHtml)
                        if !blocks.isEmpty { PostBlocks(blocks: blocks) }
                        if let show = info.show { showRow(show) }
                    } else {
                        HStack(spacing: 12) {
                            Text("Could not load the description.")
                                .foregroundStyle(Theme.muted)
                            Button("Try again") {
                                Task { await load() }
                            }
                            .foregroundStyle(Theme.link)
                            .buttonStyle(.plain)
                        }
                        .font(font(15, .medium))
                    }
                    if !event.tags.isEmpty { tags }
                    if event.ticketPrice != nil, !isOver {
                        wideButton("Get a ticket on the website", symbol: "globe", color: Theme.accent) {
                            openURL(event.page)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
                .id("more")
            }
        }
        .animation(.easeOut(duration: 0.25), value: info == nil && loadProblem == nil)
    }

    private func showRow(_ show: EventInfo.Show) -> some View {
        Button {
            openSite(show.absoluteUrl)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Part of the show")
                        .font(font(13, .regular))
                        .foregroundStyle(Theme.muted)
                    Text(show.name)
                        .font(font(17, .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Symbol("chevron.right", size: 13)
                    .foregroundStyle(Theme.muted)
            }
            .padding(16)
            .background(Theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private var tags: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(event.tags, id: \.self) { tag in
                    Text(tag)
                        .font(font(14, .medium))
                        .foregroundStyle(Theme.preview)
                        .fixedSize()
                        .padding(.horizontal, 13)
                        .frame(minHeight: 34)
                        .background(Theme.panel)
                        .clipShape(Capsule())
                }
            }
        }
    }

    private var menu: some View {
        Menu {
            ShareLink(item: event.page) { SymbolLabel("Share", symbol: "square.and.arrow.up") }
            EventMenu(event: event)
        } label: {
            #if os(Android)
            Symbol("ellipsis", size: 24)
                .foregroundStyle(.white)
            #else
            Symbol("ellipsis", size: 17)
                .foregroundStyle(.white)
            #endif
        }
        #if os(Android)
        .composeModifier { MenuStyleModifier(hex: Theme.panelHex) }
        #endif
        .accessibilityLabel("More")
    }

    private func openSite(_ path: String) {
        openURL(API.site.appending(path: path))
    }

    private func load() async {
        loadProblem = nil
        do {
            info = try await events.info(of: event)
        } catch {
            if !Task.isCancelled { loadProblem = error.localizedDescription }
        }
    }

    private func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .event(size, weight, textScale: textScale)
    }
}
