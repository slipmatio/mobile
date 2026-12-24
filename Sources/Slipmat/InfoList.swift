import SwiftUI

/// The screen of a channel or a person: a large header above cards of rows.
struct InfoList<Header: View, Content: View>: View {
    /// Shows in the bar when the header has scrolled away.
    let title: String
    /// Lights the top of the screen. The color does it if there is no photo.
    let backdrop: (color: Color, photo: URL?)
    @Binding var photo: PhotoItem?
    @Binding var problem: ActionProblem?
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content
    @State private var hasScrolledPastName = false

    var body: some View {
        List {
            Section {
                header()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            content()
        }
        .listStyle(.insetGrouped)
        #if os(Android)
        .listSectionCornerRadius(20)
        #else
        .listSectionSpacing(20)
        #endif
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        #if !os(Android)
        // The bar of Android is opaque and would cut the light.
        .background(alignment: .top) {
            HeaderLight(color: backdrop.color, photo: backdrop.photo)
                .opacity(hasScrolledPastName ? 0 : 1)
                .animation(.easeOut(duration: 0.3), value: hasScrolledPastName)
        }
        #endif
        .themedScreen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title)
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
        .problemAlert($problem)
    }
}

#if !os(Android)
/// The light of a photo at the top of a screen.
struct HeaderLight: View {
    let color: Color
    let photo: URL?

    var body: some View {
        ZStack {
            color.opacity(0.6)
            // The size of a small avatar, which is already in the cache.
            if let photo { RemotePhoto(url: photo, maxPixels: 192) }
        }
        .frame(height: 340)
        .clipped()
        .blur(radius: 60, opaque: true)
        .mask(LinearGradient(colors: [.black.opacity(0.42), .clear], startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
#endif

/// Why something that the user did had no effect.
struct ActionProblem {
    let title: String
    let reason: String
}

extension View {
    func problemAlert(_ problem: Binding<ActionProblem?>) -> some View {
        let isShown = Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } })
        return alert(problem.wrappedValue?.title ?? "", isPresented: isShown) {
            Button("OK") {}
        } message: {
            Text(problem.wrappedValue?.reason ?? "")
        }
    }
}

struct InfoHeader<Picture: View, Actions: View>: View {
    let name: String
    let status: String?
    var isOnline = false
    var isSupporter = false
    /// `nil` if there is no photo.
    let openPhoto: (() -> Void)?
    @ViewBuilder let picture: () -> Picture
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            if let openPhoto {
                Button(action: openPhoto, label: picture)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo")
            } else {
                picture()
            }
            Text(name)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            // A space keeps the height until the status is known.
            Text(status ?? " ")
                .font(.system(size: 16))
                .foregroundStyle(isOnline ? Theme.link : Theme.muted)
                .padding(.top, 3)
            if isSupporter {
                HStack(spacing: 5) {
                    Symbol("heart.fill", size: 11)
                    Text("Supporter")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Theme.supporter)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Theme.supporter.opacity(0.16))
                .clipShape(Capsule())
                .padding(.top, 10)
            }
            HStack(spacing: 8, content: actions)
                // Without a style of their own, all buttons of a list row react to one tap.
                .buttonStyle(.plain)
                .padding(.top, 22)
                #if !os(Android)
                // The list rounds the corners of the row, which would cut the tiles.
                .padding(.bottom, 12)
                #endif
        }
        .frame(maxWidth: .infinity)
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

struct InfoTitle: View {
    private let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.muted)
            .textCase(nil)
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
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        #if !os(Android)
        // Android takes a tap anywhere in the row without this.
        .contentShape(Rectangle())
        #endif
    }
}

/// Copies its text when the user taps it.
struct CopyRow: View {
    let label: String
    let value: String
    let text: String
    @State private var hasCopied = false

    var body: some View {
        Button {
            Clipboard.copy(text)
            hasCopied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                hasCopied = false
            }
        } label: {
            InfoRow(label: hasCopied ? "Copied" : label, value: value, color: Theme.link)
        }
    }
}

/// A person or a channel in a card.
struct ItemRow<Picture: View>: View {
    let title: String
    let status: String?
    var isOnline = false
    var note: String?
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        HStack(spacing: 12) {
            picture()
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                if let status {
                    Text(status)
                        .font(.system(size: 14))
                        .foregroundStyle(isOnline ? Theme.link : Theme.muted)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            if let note {
                Text(note)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(height: 60)
        #if !os(Android)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        #endif
    }
}

struct PersonRow: View {
    @Environment(ChatSession.self) private var chats
    let person: Profile
    var note: String?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            ItemRow(
                title: person.nick, status: chats.status(of: person.pid), isOnline: chats.isOnline(person.pid), note: note
            ) {
                Avatar(person, size: 42)
            }
        }
        .itemCard()
    }
}

/// Small photos in a line.
struct PhotoSection: View {
    let title: String
    let photos: [PhotoItem]
    let open: (PhotoItem) -> Void

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(photos) { photo in
                        Button {
                            open(photo)
                        } label: {
                            RemotePhoto(url: photo.thumbnail ?? photo.url, maxPixels: 300)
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
            .card(EdgeInsets())
        } header: {
            InfoTitle(title)
        }
    }
}

/// Shows that more content is on its way, or why it is not.
struct LoadingSection: View {
    let problem: String?
    let retry: () async -> Void

    var body: some View {
        Section {
            VStack(spacing: 12) {
                if let problem {
                    Text(problem)
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        Task { await retry() }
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

extension View {
    /// Puts the row of a fact in a card.
    func infoCard() -> some View {
        card(EdgeInsets(top: 11, leading: 16, bottom: 11, trailing: 16))
    }

    /// Puts an `ItemRow` in a card.
    func itemCard() -> some View {
        card(EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 16))
    }

    func card(_ insets: EdgeInsets) -> some View {
        let row = listRowInsets(insets).listRowBackground(Theme.panel)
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
