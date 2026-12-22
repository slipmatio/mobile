import SwiftUI
#if canImport(UserNotifications)
import UserNotifications
#endif

struct SettingsView: View {
    @Environment(ChatSession.self) private var chats
    @State private var push = Push.shared
    @State private var problem: ActionProblem?
    @AppStorage("showImages") private var showsImages = true
    @AppStorage("showLinkPreviews") private var showsLinkPreviews = true

    var body: some View {
        List {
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
            chat
        }
        .listStyle(.insetGrouped)
        #if os(Android)
        .listSectionCornerRadius(20)
        #endif
        .scrollContentBackground(.hidden)
        .themedScreen()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .alert(problem?.title ?? "", isPresented: hasProblem) {
            Button("OK") {}
        } message: {
            Text(problem?.reason ?? "")
        }
        .task {
            if !settings.isLoaded { await settings.load() }
        }
    }

    private var settings: NotificationSettings { chats.notificationSettings }

    /// Whether this phone shows no notifications.
    private var isOff: Bool { push.permission == .notDetermined || push.permission == .denied }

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
        let managesEvents = chats.account.memberships.contains(where: \.manageEvents)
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
                #if !os(Android)
                Image(systemName: "arrow.up.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
                #endif
            }
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        Task { _ = await UIApplication.shared.open(url) }
    }

    private var chat: some View {
        Section {
            SettingToggle(title: "Show images", isOn: $showsImages)
            SettingToggle(title: "Show link previews", isOn: $showsLinkPreviews)
        } header: {
            title("Chat")
        } footer: {
            Text("These apply to this phone. You can still tap a hidden image to see it.")
        }
    }

    /// Unlike `InfoTitle`, it grows with the text size of the system on iOS.
    private func title(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.muted)
            .textCase(nil)
    }

    private var hasProblem: Binding<Bool> {
        Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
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

private extension View {
    func settingsCard() -> some View {
        card(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
    }
}
