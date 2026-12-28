import SwiftUI

struct MessageComposer: View {
    @Environment(ChatSession.self) private var chats
    @Bindable var chat: Chat
    @Binding var caret: Int?
    let open: (ChatScreen) -> Void
    let openPhoto: (URL) -> Void
    /// `nil` if the chat has no menu.
    var openMenu: (() -> Void)?
    /// Live chat differs from normal chat on purpose. In live chat, the return key must always send the message, and no
    /// user setting may change that.
    let isLive: Bool
    /// Only Android has the switch for this, in `SettingsView`.
    @AppStorage("enterSends") private var enterSends = false
    private var reply: ChatMessage.Quote? { isLive ? nil : chat.draftReply }
    @State private var problem: String?
    /// What a command has done. It goes away by itself.
    @State private var confirmation: String?
    @State private var isRunning = false
    @State private var isChoosingPhotos = false
    @State private var isOpeningAudio = false
    @State private var showsHelp = false
    @State private var deletion: ChatMessage?
    @State private var report: Report?
    private static let maxLength = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // For the reason of this stack and the one in `field`, see "a text field loses the focus" in `learnings.md`.
            VStack(spacing: 0) {
                if let notice = tooLong ?? problem ?? confirmation {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(notice == confirmation ? Theme.friend : Color(hex: 0xFFA68C))
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                }
            }
            // Not in a `GlassEffectContainer`: see "a menu or an avatar in a glass bar" in `learnings.md`.
            HStack(alignment: .bottom, spacing: 8) {
                if let openMenu {
                    Button(action: openMenu) {
                        Symbol("line.3.horizontal", size: 18)
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .glassCircle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Menu")
                }
                AttachButton(
                    limit: Chat.maxDraftPhotos - chat.draftPhotos.count, isChoosing: $isChoosingPhotos, attach: attach,
                    attachAudio: attach)
                field
            }
            // Not beside the other sheet, because a view can have only one on Android.
            .sheet(item: $report) { report in
                ReportSheet(report: report) {
                    chat.clearDraft()
                    confirmation = ReportSheet.sentText
                }
            }
        }
        .animation(.snappy(duration: 0.22), value: confirmation)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background {
            // The messages fade out below the field, so that no text shows under it.
            LinearGradient(
                colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
        .onChange(of: chat.draft) {
            problem = nil
            // A command that worked empties the draft.
            if !chat.draft.isEmpty { confirmation = nil }
        }
        .task(id: confirmation) {
            guard confirmation != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { confirmation = nil }
        }
        .sheet(isPresented: $showsHelp) {
            CommandHelp(commands: Command.available(in: chat, isAdmin: chats.isAdmin(of: chat))) { command in
                chat.draft = command.draft
                caret = command.draft.utf16.count
            }
        }
        // On Android, the messages would show through a confirmation dialog.
        .alert("Delete your last message?", isPresented: asksToDelete, presenting: deletion) { message in
            Button("Delete for Everyone", role: .destructive) {
                run { try await chats.delete(message, in: chat) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { message in
            Text("“\(message.summary)”")
        }
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                if let reply {
                    HStack {
                        ReplyPreview(quote: reply)
                        Spacer(minLength: 0)
                        Button { chat.draftReply = nil } label: {
                            Symbol("xmark", size: 14).frame(width: 40, height: 40)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cancel reply")
                    }
                    .padding(.leading, 10)
                    .padding(.top, 8)
                }
                if let url = previewURL { DraftLink(url: url) }
                if !chat.draftPhotos.isEmpty {
                    DraftPhotos(photos: chat.draftPhotos, openPhoto: openPhoto) { chat.removeDraftPhoto($0) }
                        .transition(.opacity)
                }
                if chat.draftAudio != nil || isOpeningAudio {
                    DraftAudio(audio: isOpeningAudio ? nil : chat.draftAudio) {
                        withAnimation(.snappy(duration: 0.25)) { chat.draftAudio = nil }
                    }
                    .transition(.opacity)
                }
            }
            HStack(alignment: .bottom, spacing: 0) {
                ComposerField(
                    text: $chat.draft, caret: $caret, highlights: chats.mentionRanges(in: chat) + commandRange,
                    prompt: prompt, inset: canPostAsArtist ? 46 : 16, pastePhotos: attach,
                    replyID: reply?.id, submit: isLive || enterSends ? { if canSend, !isRunning { send() } } : nil,
                    shiftStartsLine: !isLive)
                ZStack {
                    if !isLive, isEmpty, !isOpeningAudio {
                        VoiceButton(sendTitle: sendTitle, send: send)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                            .id("record")
                    } else {
                        sendButton
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                            .id("send")
                    }
                }
                .animation(.easeOut(duration: 0.15), value: isEmpty)
                // An animated stack takes all the room that it gets on Android.
                .frame(width: 42, height: 42)
            }
            .frame(minHeight: 42)
        }
        .composerField()
        // Not in the glass, or the whole field turns into the menu.
        .overlay(alignment: .bottomLeading) {
            if canPostAsArtist, let artist = chat.artist {
                SpeakerMenu(chat: chat, artist: artist)
                    .padding(4)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: canPostAsArtist)
    }

    private var canPostAsArtist: Bool { chats.canPostAsArtist(in: chat) }

    private var speaker: String { chats.speakingArtist(in: chat)?.name ?? chats.account.handle }

    private var prompt: String {
        guard canPostAsArtist else { return chat.hasDraftFiles ? "Add a caption" : "Message" }
        return "\(chat.hasDraftFiles ? "Caption" : "Message") as \(speaker)"
    }

    private var sendTitle: String { canPostAsArtist ? "Send as \(speaker)" : "Send" }

    private var sendButton: some View {
        Button(action: send) {
            sendSymbol
                .frame(width: 34, height: 34)
                .background(canSend ? Theme.accent : Theme.quietBadge)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend || isRunning)
        .opacity(isEmpty ? 0 : 1)
        .accessibilityLabel(Text(sendTitle))
        .padding(4)
    }

    private var sendSymbol: some View {
        ZStack {
            if isRunning {
                ProgressView()
                    .tint(.white)
                    #if os(Android)
                    .scaleEffect(0.5)
                    #endif
            } else {
                Symbol("arrow.up", size: 16)
                    .foregroundStyle(.white)
            }
        }
    }

    private var isEmpty: Bool { text.isEmpty && !chat.hasDraftFiles }

    private var text: String { chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var previewURL: URL? {
        guard chat.draftAudio == nil, !isOpeningAudio, tooLong == nil,
              let match = text.firstMatch(of: /(?i)\bhttps?:\/\/[^\s<>"]+/),
              chat.hasDraftFiles || TypedCommand(in: text) == nil,
              let url = URL(string: String(match.output)), url.host() != nil else { return nil }
        return url
    }

    private var canSend: Bool {
        !isEmpty && tooLong == nil && !isOpeningAudio && chat.draftPhotos.allSatisfy { $0.photo != nil }
    }

    private var tooLong: String? {
        let extra = text.unicodeScalars.count - Self.maxLength
        return extra > 0 ? "\(extra) characters too long" : nil
    }

    private func attach(_ loaders: [PhotoLoader]) {
        problem = nil
        for load in loaders {
            guard let id = withAnimation(.snappy(duration: 0.25), { chat.addDraftPhoto() }) else { return }
            Task {
                do {
                    let photo = try await load()
                    withAnimation(.snappy(duration: 0.25)) { chat.setDraftPhoto(photo, for: id) }
                } catch {
                    Log.error("Could not add a photo: \(error)")
                    withAnimation(.snappy(duration: 0.25)) { chat.removeDraftPhoto(id) }
                    problem = (error as? Failure)?.errorDescription ?? "Could not open the photo."
                }
            }
        }
    }

    private func attach(_ load: @escaping AudioLoader) {
        problem = nil
        withAnimation(.snappy(duration: 0.25)) { isOpeningAudio = true }
        Task {
            do {
                chat.draftAudio = try await load()
            } catch {
                Log.error("Could not add a file: \(error)")
                problem = (error as? Failure)?.errorDescription ?? "Could not open the file."
            }
            withAnimation(.snappy(duration: 0.25)) { isOpeningAudio = false }
        }
    }

    private var commandRange: [Range<Int>] {
        guard !chat.hasDraftFiles, let typed = TypedCommand(in: chat.draft), typed.command != nil else { return [] }
        return [0..<typed.length]
    }

    private var asksToDelete: Binding<Bool> {
        Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } })
    }

    private func send() {
        if !chat.hasDraftFiles, let command = TypedCommand(in: text) {
            return run { show(try await chats.run(command, in: chat, replyingTo: reply)) }
        }
        do {
            try chats.send(
                text, photos: chat.draftPhotos.compactMap(\.photo), audio: chat.draftAudio, replyingTo: reply, to: chat)
            withAnimation(.snappy(duration: 0.25)) { chat.clearDraft() }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func send(_ voice: ChatMessage.Audio) {
        do {
            try chats.send("", photos: [], audio: voice, replyingTo: reply, to: chat)
            chat.draftReply = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Does what a command asks for. The draft stays until that has worked.
    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        let draft = chat.draft
        problem = nil
        isRunning = true
        Task {
            defer { isRunning = false }
            do {
                try await action()
                // The user can type on while the command runs, and can still cancel a deletion or a report.
                if chat.draft == draft, deletion == nil, report == nil { chat.clearDraft() }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func show(_ result: CommandResult) {
        switch result {
        case .done(let text): confirmation = text
        case .open(let screen): open(screen)
        case .help: showsHelp = true
        case .choosePhotos: isChoosingPhotos = true
        case .confirmDeletion(let message): deletion = message
        case .write(let new): report = new
        }
    }
}

private extension View {
    @ViewBuilder func composerField() -> some View {
        #if os(Android)
        background(Theme.panel).clipShape(RoundedRectangle(cornerRadius: 21))
        #else
        if #available(iOS 26, macOS 26, *) {
            // The photos scroll sideways, and must end at the edge of the glass.
            clipShape(.rect(cornerRadius: 21)).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 21))
        } else {
            background(Theme.panel, in: RoundedRectangle(cornerRadius: 21))
        }
        #endif
    }
}
