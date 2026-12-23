import SwiftUI

/// The live events, and the events of the next days.
struct EventsView: View {
    @Environment(EventStore.self) private var events
    @Environment(\.windowWidth) private var windowWidth

    var body: some View {
        NavigationStack {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) { problemBar }
                .miniPlayerInset()
                .themedScreen()
                .navigationTitle("Events")
        }
    }

    // The stack keeps the old and the new view in one place while they change.
    private var content: some View {
        let rows = events.rows
        return ZStack {
            if !rows.isEmpty {
                list(rows)
                    .transition(.opacity)
                    .id("list")
            } else {
                EmptyEventsView()
                    .transition(.opacity)
                    .id("empty")
            }
        }
        .animation(.default, value: rows.isEmpty)
    }

    /// A list, because it keeps the visible rows in place when others come or go above them. A scroll view does not.
    private func list(_ rows: [EventRow]) -> some View {
        List {
            ForEach(rows) { row in
                view(of: row)
                    .listRowInsets(EdgeInsets())
                    // Clear, so that the glow of a live card can reach into the next row.
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if !os(Android)
        .environment(\.defaultMinListRowHeight, 1)
        #endif
        .animation(.default, value: rows.map(\.id))
        .refreshable { await events.refresh().value }
    }

    @ViewBuilder private func view(of row: EventRow) -> some View {
        switch row {
        case .top:
            Color.clear.frame(height: Self.topHeight)
        case .first(let event):
            #if os(Android)
            card(event)
            #else
            let id = "\(event.isOnAir) \(event.id)"
            // The old and the new card fade into each other.
            ZStack(alignment: .top) {
                card(event)
                    .transition(.opacity)
                    .id(id)
            }
            .animation(.default, value: id)
            #endif
        case .live(let event):
            card(event)
        case .heading:
            UpcomingHeading()
                .frame(width: width)
                .frame(maxWidth: .infinity)
        case .upcoming(let event):
            UpcomingEventRow(event: event)
                .frame(width: width)
                .frame(maxWidth: .infinity)
        }
    }

    private func card(_ event: Event) -> some View {
        EventCard(event: event, width: width)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity)
    }

    #if os(Android)
    // The large title has enough space below it.
    private static let topHeight: CGFloat = 1
    #else
    private static let topHeight: CGFloat = 8
    #endif

    private var width: CGFloat { min(windowWidth, 600) - 32 }

    private var problemBar: some View {
        ZStack {
            if let problem = events.problem, !events.rows.isEmpty {
                HStack(spacing: 12) {
                    Symbol("exclamationmark.circle.fill", size: 18)
                        .foregroundStyle(Theme.warning)
                    Text(problem)
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Try again") { events.refresh() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.link)
                        .buttonStyle(.plain)
                }
                .padding(14)
                .background(Theme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.1), lineWidth: 1) }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .transition(.opacity)
                .id("problem")
            }
        }
        .animation(.default, value: events.problem)
    }
}

/// One row of the Events tab. The ID of an event changes with its place, or a list on Android would follow the first
/// visible event when that goes live and moves to the top.
enum EventRow: Identifiable, Equatable {
    /// While this row is visible, new rows do not push the list down out of sight.
    case top
    /// The first live event, or else the next event. Its row stays when the event changes, because Android removes a row
    /// at once, and the screen would be empty until the new card is there.
    case first(Event)
    case live(Event)
    case heading
    case upcoming(Event)

    var id: String {
        switch self {
        case .top: "top"
        case .first: "first"
        case .live(let event): "live/\(event.id)"
        case .heading: "heading"
        case .upcoming(let event): "upcoming/\(event.id)"
        }
    }
}

extension EventStore {
    static let upcomingDays = 14

    /// What the Events tab shows. Empty if there are no events.
    var rows: [EventRow] {
        let end = now.addingTimeInterval(Double(Self.upcomingDays) * 86400)
        var later = upcoming.filter { event in
            guard let time = event.scheduledTime else { return false }
            return time <= end && !live.contains { $0.id == event.id }
        }
        guard let first = live.first ?? later.first else { return [] }
        if live.isEmpty { later.removeFirst() }
        return [.top, .first(first)] + live.dropFirst().map(EventRow.live)
            + (later.isEmpty ? [] : [.heading] + later.map(EventRow.upcoming))
    }
}

struct UpcomingHeading: View {
    @ScaledMetric private var textScale: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Upcoming")
                .font(.event(22, .bold, textScale: textScale))
                .foregroundStyle(.white)
            Text("Next \(EventStore.upcomingDays) days, in your local time")
                .font(.event(13, .regular, textScale: textScale))
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }
}

/// A live event, or the next one if nothing is live.
struct EventCard: View {
    @Environment(EventStore.self) private var events
    @Environment(LivePlayer.self) private var player
    @Environment(\.openURL) private var openURL
    @ScaledMetric private var textScale: CGFloat = 1
    let event: Event
    let width: CGFloat
    private static let buttonHeight: CGFloat = 46

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24)
        return Button {
            player.open(event, openURL: openURL)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                artwork
                summary
                action
            }
            .frame(width: width)
            .background { EventBackdrop(event: event, zoom: 2.8) }
            .clipShape(shape)
            .overlay { shape.stroke(Color.white.opacity(event.isOnAir ? 0.22 : 0.12), lineWidth: 1) }
            #if !os(Android)
            // Without this, the light behind the photo makes the button wider than the card.
            .contentShape(shape)
            #endif
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            if !event.isOnAir {
                RSVPButton(event: event, font: font(16, .semibold), isWide: true, minHeight: Self.buttonHeight)
                    .padding(16)
            }
        }
        .eventMenu(event, shape: shape)
        .background {
            // Not a shadow of the card itself: Android would draw the whole card twice.
            if event.isOnAir {
                shape.fill(Color(hex: 0x6B0A22))
                    .shadow(color: Color(hex: 0xFF2D55).opacity(0.36), radius: 16, y: 4)
            }
        }
    }

    private var artwork: some View {
        EventArtwork(url: event.photo, width: width, height: width / EventArtwork.ratio, isLarge: true)
            // The photo runs into its own light below it.
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                    startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .topLeading) {
                badge.padding(12)
            }
    }

    @ViewBuilder private var badge: some View {
        if event.isOnAir {
            HStack(spacing: 8) {
                LiveBadge(isWarmup: event.isWarmup, font: font(13, .heavy))
                if let time = event.airTime(at: events.now) {
                    Text(time)
                        .font(font(13, .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.trailing, 10)
                }
            }
            .padding(3)
            .background(Color.black.opacity(0.62))
            .clipShape(Capsule())
        } else {
            Text("UP NEXT")
                .font(font(12, .heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.62))
                .clipShape(Capsule())
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !event.isOnAir {
                Text(event.dayAndTime(events.now))
                    .font(font(15, .semibold))
                    .foregroundStyle(Theme.link)
            }
            Text(event.title)
                .font(font(23, .bold))
                .foregroundStyle(.white)
                .lineLimit(textScale > 1.3 ? 5 : 3)
            Text(event.artist.name)
                .font(font(16, .medium))
                .foregroundStyle(event.isOnAir ? Color(hex: 0xFFDCE3) : Color(hex: 0xD0DBEA))
                .lineLimit(1)
            EventDetails(event: event, color: event.isOnAir ? Color(hex: 0xFFC9D3) : Theme.preview, size: 13)
                .padding(.top, 2)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var action: some View {
        if event.isOnAir {
            // The whole card is the button.
            Text("Join now")
                .font(font(16, .semibold))
                .foregroundStyle(Color(hex: 0x6B0A22))
                .eventButton(isWide: true, color: .white, minHeight: Self.buttonHeight)
                .padding(16)
        } else {
            // The place of the RSVP, which cannot be inside another button.
            Color.clear.frame(height: Self.buttonHeight + 32)
        }
    }

    private func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .event(size, weight, textScale: textScale)
    }
}

struct UpcomingEventRow: View {
    @Environment(EventStore.self) private var events
    @Environment(\.openURL) private var openURL
    @ScaledMetric private var textScale: CGFloat = 1
    let event: Event
    private static let buttonHeight: CGFloat = 36

    var body: some View {
        Button {
            openURL(event.page)
        } label: {
            VStack(spacing: 10) {
                HStack(alignment: .top, spacing: 14) {
                    summary
                    EventArtwork(url: event.photo, width: photoWidth, height: photoHeight)
                        .padding(.bottom, isLarge ? 0 : Self.buttonHeight + 8)
                }
                if isLarge { Color.clear.frame(height: Self.buttonHeight) }
            }
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.plain)
        // The RSVP cannot be inside another button.
        .overlay(alignment: isLarge ? .bottom : .topTrailing) {
            RSVPButton(event: event, font: font(14, .semibold), isWide: true, isQuiet: true)
                .frame(width: isLarge ? nil : photoWidth)
                .padding(.top, isLarge ? 0 : photoHeight + 8)
        }
        .padding(.vertical, 16)
        .eventMenu(event, shape: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(event.dayAndTime(events.now))
                .font(font(14, .semibold))
                .foregroundStyle(Theme.link)
            Text(event.title)
                .font(font(17, .semibold))
                .foregroundStyle(.white)
                .lineLimit(isLarge ? 5 : 2)
            Text(event.artist.name)
                .font(font(14, .medium))
                .foregroundStyle(Color(hex: 0xD0DBEA))
                .lineLimit(1)
            EventDetails(event: event, color: Theme.muted, size: 12)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The title needs the width of the button.
    private var isLarge: Bool { textScale > 1.3 }

    /// The button below the photo has the same width, and its text needs the room.
    private var photoWidth: CGFloat { isLarge ? 112 : 112 * max(textScale, 1) }
    private var photoHeight: CGFloat { photoWidth / EventArtwork.ratio }

    private func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .event(size, weight, textScale: textScale)
    }
}

/// Ticket, people and tags.
struct EventDetails: View {
    @ScaledMetric private var textScale: CGFloat = 1
    let event: Event
    let color: Color
    let size: CGFloat

    var body: some View {
        let details = event.details
        if !details.isEmpty {
            Text(details.joined(separator: "  ·  "))
                .font(.event(size, .regular, textScale: textScale))
                .foregroundStyle(color)
                .lineLimit(textScale > 1.3 ? 2 : 1)
        }
    }
}

/// Nothing to show: no events, none yet, or no connection.
struct EmptyEventsView: View {
    @Environment(EventStore.self) private var events
    @State private var isSlow = false

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                content
                    .multilineTextAlignment(.center)
                    .padding(32)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .refreshable { await events.refresh().value }
        }
    }

    @ViewBuilder private var content: some View {
        if let problem = events.problem {
            message("Could not load the events", problem, symbol: "exclamationmark.circle.fill") {
                Button {
                    events.refresh()
                } label: {
                    Text("Try again")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .eventButton(isWide: false, color: Theme.accent, minHeight: 44)
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
            }
        } else if events.isLoaded {
            message(
                "No live events right now", "Nothing scheduled in the next \(EventStore.upcomingDays) days.",
                symbol: "waveform") {}
        } else {
            ProgressView()
                .opacity(isSlow ? 1 : 0)
                .task {
                    try? await Task.sleep(for: .milliseconds(350))
                    isSlow = true
                }
        }
    }

    private func message(
        _ title: String, _ text: String, symbol: String, @ViewBuilder button: () -> some View
    ) -> some View {
        VStack(spacing: 8) {
            ZStack {
                ForEach(1..<4) { ring in
                    Circle()
                        .stroke(Theme.accent.opacity(0.32 / Double(ring)), lineWidth: 1)
                        .frame(width: 104 + CGFloat(ring) * 40, height: 104 + CGFloat(ring) * 40)
                }
                LinearGradient(
                    colors: [Theme.accent.opacity(0.4), Theme.accent.opacity(0.08)], startPoint: .top, endPoint: .bottom)
                    .frame(width: 104, height: 104)
                    .clipShape(Circle())
                Symbol(symbol, size: 40)
                    .foregroundStyle(Theme.link)
            }
            .padding(.bottom, 14)
            .accessibilityHidden(true)
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text(text)
                .foregroundStyle(Theme.muted)
            button()
        }
    }
}

private extension View {
    /// What a long press on an event offers. `shape` is the shape of the event while the menu is open.
    func eventMenu(_ event: Event, shape: some Shape) -> some View {
        menuPreviewShape(shape)
            .contextMenu { EventMenu(event: event) }
            #if os(Android)
            .composeModifier { MenuStyleModifier(hex: Theme.panelHex) }
            #endif
    }
}

struct EventMenu: View {
    @Environment(\.openURL) private var openURL
    let event: Event

    var body: some View {
        Button {
            openURL(event.page)
        } label: {
            SymbolLabel("Open in browser", symbol: "globe")
        }
        Button {
            Clipboard.copy(event.page.absoluteString)
        } label: {
            SymbolLabel("Copy link", symbol: "doc.on.doc")
        }
    }
}

private extension View {
    /// The shape of the view while its context menu is open.
    @ViewBuilder func menuPreviewShape(_ shape: some Shape) -> some View {
        #if os(iOS)
        contentShape(.contextMenuPreview, shape)
        #else
        self
        #endif
    }
}
