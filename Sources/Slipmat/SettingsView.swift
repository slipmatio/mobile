import SwiftUI
#if canImport(UserNotifications)
import UserNotifications
#endif

/// The user and their settings.
struct SettingsView: View {
    @Binding var path: [ChatScreen]
    let openChat: (Chat) -> Void
    @Environment(Session.self) private var session
    @Environment(ChatSession.self) private var chats
    @State private var push = Push.shared
    @State private var problem: ActionProblem?
    @State private var asksToSignOut = false
    @State private var hasCopiedVersion = false
    @State private var report: Report?
    @State private var hasSentReport = false
    @State private var hasScrolledPastHeader = false
    @AppStorage("showImages") private var showsImages = true
    @AppStorage("showLinkPreviews") private var showsLinkPreviews = true
    @AppStorage("enterSends") private var enterSends = false

    var body: some View {
        NavigationStack(path: $path) {
            list
                #if !os(Android)
                .background(alignment: .top) {
                    HeaderLight(color: Theme.avatarColor(account.pid), photo: account.photoUrl.flatMap { URL(string: $0) })
                        .opacity(hasScrolledPastHeader ? 0 : 1)
                        .animation(.easeOut(duration: 0.3), value: hasScrolledPastHeader)
                }
                #endif
                .miniPlayerInset()
                .themedScreen()
                .navigationTitle("You")
                .navigationBarTitleDisplayMode(.inline)
                .logoInBar()
                .navigationDestination(for: ChatScreen.self) { screen in
                    ChatScreenView(screen: screen, path: path) {
                        // Through the profile of a friend. The open chat must be in the Chat tab.
                        if case .chat(let chat) = $0 { openChat(chat) } else { path.open($0) }
                    }
                }
        }
        #if os(Android)
        // For the back arrow.
        .tint(.white)
        #endif
        .problemAlert($problem)
        .sheet(item: $report) { report in
            ReportSheet(report: report) { hasSentReport = true }
        }
        .task {
            if !settings.isLoaded { await settings.load() }
        }
        // For the name. The profile that the app knows can be the one for strangers.
        .task { _ = try? await chats.profilePage(of: account.pid) }
    }

    private var list: some View {
        List {
            Section { header }
            // Not a condition: see "a gap where a list leaves out a section" in `learnings.md`.
            ForEach(isOff ? ["Permission"] : [], id: \.self) { _ in
                Section { permission.settingsCard() }
            }
            if settings.isLoaded {
                notifications
            } else {
                LoadingSection(problem: settings.problem) { await settings.load() }
            }
            ForEach(isOff ? [] : ["System"], id: \.self) { _ in
                Section { systemSettings.settingsCard() }
            }
            music
            chat
            website
            help
            about
            Section { signOut }
            Section { version }
        }
        .listStyle(.insetGrouped)
        #if os(Android)
        .listSectionCornerRadius(20)
        #else
        .listSectionSpacing(20)
        #endif
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .onScroll(past: 120, isPast: $hasScrolledPastHeader)
    }

    private var account: Account { chats.account }
    private var settings: NotificationSettings { chats.notificationSettings }

    /// Whether this phone shows no notifications.
    private var isOff: Bool { push.permission == .notDetermined || push.permission == .denied }

    private var header: some View {
        Button {
            path.open(.profile(pid: account.pid))
        } label: {
            VStack(spacing: 0) {
                Avatar(account, size: 104)
                Text(chats.profiles[account.pid]?.title ?? account.username)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
                HStack(spacing: 5) {
                    Text(account.handle)
                        .font(.system(size: 16))
                    Symbol("chevron.right", size: 11)
                }
                .foregroundStyle(Theme.muted)
                .padding(.top, 3)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            .padding(.bottom, 4)
            #if !os(Android)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            #endif
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var permission: some View {
        Button {
            if push.permission == .notDetermined {
                Task { await push.ask() }
            } else {
                openSystemSettings()
            }
        } label: {
            HStack(spacing: 14) {
                Symbol("bell.slash.fill", size: 22)
                    .foregroundStyle(Theme.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Notifications are off on this phone")
                        .foregroundStyle(.white)
                    Text(push.permission == .notDetermined ? "Turn on" : "Turn on in the system settings")
                        .foregroundStyle(Theme.link)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var notifications: some View {
        Section {
            ForEach(kinds, id: \.self) { kind in
                SettingToggle(title: kind.title, isOn: isOn(kind))
            }
        } header: {
            title("Notifications")
        } footer: {
            Text("These apply to all your devices.")
        }
    }

    private var kinds: [NotificationSettings.Kind] {
        let managesEvents = account.memberships.contains(where: \.manageEvents)
        return NotificationSettings.Kind.allCases.filter { $0 != .finishedRecordings || managesEvents }
    }

    private func isOn(_ kind: NotificationSettings.Kind) -> Binding<Bool> {
        Binding(
            get: { settings.isOn(kind) },
            set: { isOn in $problem.attempt { try await settings.set(kind, isOn) } })
    }

    private var systemSettings: some View {
        Button(action: openSystemSettings) {
            HStack {
                Text("Sounds and banners")
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ExternalArrow()
            }
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        Task { _ = await UIApplication.shared.open(url) }
    }

    private var music: some View {
        Section {
            Menu {
                musicOption(nil)
                ForEach(MusicService.allCases, id: \.self) { service in
                    musicOption(service)
                }
            } label: {
                HStack(spacing: 8) {
                    Text("Open links in")
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if chats.isSavingMusicService {
                        ProgressView()
                    } else if let service = account.musicService {
                        service.logo(size: 16)
                            .foregroundStyle(service.color)
                            .frame(width: 26, height: 26)
                            .background(.white)
                            .clipShape(Circle())
                    }
                    Text(account.musicService?.name ?? "Ask each time")
                    Symbol("chevron.down", size: 12)
                }
                .foregroundStyle(Theme.muted)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(.plain)
            #if os(Android)
            .composeModifier { MenuStyleModifier(hex: Theme.panelHex) }
            #endif
            .disabled(chats.isSavingMusicService || account.meta == nil)
            .settingsCard()
        } header: {
            title("Music")
        }
    }

    private func musicOption(_ service: MusicService?) -> some View {
        let name = service?.name ?? "Ask each time"
        return Button {
            $problem.attempt { try await chats.setMusicService(service) }
        } label: {
            if service == account.musicService {
                SymbolLabel(name, symbol: "checkmark")
            } else {
                Text(name)
            }
        }
    }

    private var chat: some View {
        Section {
            SettingToggle(title: "Show images", isOn: $showsImages)
            SettingToggle(title: "Show link previews", isOn: $showsLinkPreviews)
            #if os(Android)
            SettingToggle(title: "Enter sends the message", isOn: $enterSends)
            #endif
        } header: {
            title("Chat")
        } footer: {
            Text("These apply to this phone. You can still tap a hidden image to see it.")
        }
    }

    private var website: some View {
        Section {
            SettingLink(title: "Friends", symbol: "person.2.fill", color: 0x2FA866, url: Self.page("account/friends/"))
            SettingLink(title: "Account", symbol: "person.fill", color: 0x388BFF, url: Self.page("account/"))
            SettingLink(
                title: "Support Slipmat", symbol: "heart.fill", color: 0xEC4A6A, url: Self.page("account/support/"))
        } header: {
            title("On the website")
        }
    }

    private var help: some View {
        Section {
            SettingButton(title: "Report a bug", symbol: "exclamationmark.triangle.fill", color: 0xD9822B) {
                report = Report(kind: .bug)
            }
            SettingButton(title: "Send feedback", symbol: "bubble.left.fill", color: 0x388BFF) {
                report = Report(kind: .feedback)
            }
        } header: {
            title("Help")
        } footer: {
            if hasSentReport { Text(ReportSheet.sentText) }
        }
    }

    private var about: some View {
        Section {
            SettingLink(title: "Terms", symbol: "doc.text.fill", color: 0x56657A, url: Self.page("tos/"))
            SettingLink(title: "Privacy", symbol: "lock.fill", color: 0x56657A, url: Self.page("privacy/"))
            SettingLink(
                title: "Source code on GitHub", symbol: "curlybraces", color: 0x8159E0,
                url: URL(string: "https://github.com/slipmatio/mobile")!)
        } header: {
            title("About")
        }
    }

    private static func page(_ path: String) -> URL { API.site.appending(path: path) }

    private var signOut: some View {
        Button {
            asksToSignOut = true
        } label: {
            Text("Sign out")
                .fontWeight(.medium)
                .foregroundStyle(Theme.danger)
                .frame(maxWidth: .infinity)
        }
        .settingsCard()
        .confirmationDialog("Sign out of Slipmat?", isPresented: $asksToSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) {
                Task { await session.signOut() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This phone then gets no more notifications from Slipmat.")
        }
    }

    private var version: some View {
        Button {
            Clipboard.copy("Slipmat \(AppVersion.text)")
            hasCopiedVersion = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                hasCopiedVersion = false
            }
        } label: {
            Text(hasCopiedVersion ? "Copied" : "Slipmat \(AppVersion.text)")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Unlike `InfoTitle`, it grows with the text size of the system on iOS.
    private func title(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.muted)
            .textCase(nil)
    }
}

struct SettingToggle: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        #if os(Android)
        // In the settings of Android, a tap anywhere in the row works.
        Button {
            isOn.toggle()
        } label: {
            toggle
        }
        .settingsCard()
        #else
        toggle.settingsCard()
        #endif
    }

    private var toggle: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
        }
        .tint(Theme.accent)
    }
}

/// Opens a page in the browser.
struct SettingLink: View {
    @Environment(\.openURL) private var openURL
    let title: String
    let symbol: String
    let color: Int
    let url: URL

    var body: some View {
        SettingButton(title: title, symbol: symbol, color: color, leavesApp: true) { openURL(url) }
    }
}

struct SettingButton: View {
    let title: String
    let symbol: String
    let color: Int
    var leavesApp = false
    let action: () -> Void
    #if os(Android)
    // The size of a symbol on Android includes the space around it.
    private static let symbolSize: CGFloat = 18
    #else
    private static let symbolSize: CGFloat = 14
    #endif

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Symbol(symbol, size: Self.symbolSize)
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color(hex: color))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                Text(title)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                if leavesApp { ExternalArrow() }
            }
        }
        .card(EdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 16))
    }
}

/// Tells on iOS that a row leaves the app. Android has no such sign.
struct ExternalArrow: View {
    var body: some View {
        #if !os(Android)
        Image(systemName: "arrow.up.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.muted)
            .accessibilityHidden(true)
        #endif
    }
}

private extension View {
    func settingsCard() -> some View {
        card(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
    }
}
