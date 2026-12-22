import SwiftUI

struct ChatView: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    @State private var problem: String?
    @State private var photo: PhotoItem?

    var body: some View {
        content
            .themedScreen()
            .navigationTitle(Self.barTitle(chat))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { ChatTitle(chat: chat) }
                avatarItem
            }
            .toolbar(.hidden, for: .tabBar)
            .fullScreenCover(item: $photo) { PhotoViewer(url: $0.url) }
            .task(id: chats.loadCount) { await load() }
    }

    private static func barTitle(_ chat: Chat) -> String {
        #if os(Android)
        // The bar shows this next to `ChatTitle`, not instead of it.
        ""
        #else
        chat.name
        #endif
    }

    @ViewBuilder private var content: some View {
        #if os(Android)
        // The keyboard must make the list smaller, or it covers the newest messages.
        VStack(spacing: 0) {
            messages
            MessageComposer(chat: chat)
        }
        #else
        messages
            .chatBar { MessageComposer(chat: chat) }
        #endif
    }

    @ViewBuilder private var messages: some View {
        if chat.hasHistory, !chat.messages.isEmpty {
            MessageList(chat: chat) { photo = PhotoItem(url: $0) }
        } else {
            VStack(spacing: 12) {
                if let problem, !chat.hasHistory {
                    Text(problem)
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        Task { await load() }
                    }
                    .foregroundStyle(Theme.accent)
                } else if chat.hasHistory {
                    Text("No messages yet")
                } else {
                    ProgressView()
                }
            }
            .foregroundStyle(Theme.muted)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ToolbarContentBuilder private var avatarItem: some ToolbarContent {
        #if os(iOS)
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarTrailing) { avatar }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) { avatar }
        }
        #else
        ToolbarItem(placement: .topBarTrailing) { avatar }
        #endif
    }

    private var avatar: some View {
        Avatar(
            photoURL: chat.photoURL, initials: chat.isDirect ? Avatar.initials(of: chat.name) : nil,
            colorKey: chat.personPID ?? chat.slug, size: 38)
    }

    private func load() async {
        problem = nil
        do {
            try await chats.open(chat)
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct PhotoItem: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The name of the chat, with the presence of its people under it.
struct ChatTitle: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat

    var body: some View {
        VStack(alignment: Self.alignment, spacing: 0) {
            Text(chat.name)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            if let status {
                Text(status)
                    .font(.system(size: 12))
                    .foregroundStyle(isOnline ? Theme.link : Color(hex: 0xC3CEDD))
            }
        }
        .lineLimit(1)
        .titleGlass()
    }

    private static var alignment: HorizontalAlignment {
        #if os(Android)
        .leading
        #else
        .center
        #endif
    }

    private var isOnline: Bool {
        chats.isConnected && chat.personPID.map { chats.onlinePIDs.contains($0) } == true
    }

    private var status: String? {
        guard chats.isConnected else { return "connecting…" }
        if let pid = chat.personPID {
            return isOnline ? "online" : Self.lastSeen(chats.profiles[pid]?.lastSeen)
        }
        guard !chat.memberPIDs.isEmpty else { return nil }
        let count = chat.memberPIDs.count
        let online = chat.memberPIDs.intersection(chats.onlinePIDs).count
        return "\(count) \(count == 1 ? "member" : "members")" + (online > 0 ? ", \(online) online" : "")
    }

    private static func lastSeen(_ timestamp: String?) -> String {
        guard let date = timestamp.flatMap({ API.date($0) }) else { return "last seen recently" }
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "last seen today at \(time)" }
        if calendar.isDateInYesterday(date) { return "last seen yesterday at \(time)" }
        return "last seen \(date.formatted(.dateTime.day().month(.abbreviated)))"
    }
}

struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var drag = CGSize.zero

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
                .ignoresSafeArea()
            RemotePhoto(url: url, maxPixels: 4096, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: drag.height)
                .gesture(
                    DragGesture()
                        .onChanged { drag = $0.translation }
                        .onEnded { value in
                            if abs(value.translation.height) > 120 {
                                dismiss()
                            } else {
                                withAnimation { drag = .zero }
                            }
                        }
                )
            Button {
                dismiss()
            } label: {
                Symbol("xmark", size: 15)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.18))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .padding(16)
        }
        .preferredColorScheme(.dark)
    }
}

private extension View {
    /// Keeps the title easy to read over photos, which scroll behind it.
    @ViewBuilder func titleGlass() -> some View {
        #if os(Android)
        self
        #else
        if #available(iOS 26, macOS 26, *) {
            padding(.horizontal, 18)
                .frame(minHeight: 44)
                .glassEffect(.regular, in: .capsule)
        } else {
            self
        }
        #endif
    }

    #if !os(Android)
    /// Puts a bar under the messages, which scroll behind it.
    @ViewBuilder func chatBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26, macOS 26, *) {
            safeAreaBar(edge: .bottom, spacing: 0, content: bar)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) {
                bar().background(Theme.background)
            }
        }
    }
    #endif
}
