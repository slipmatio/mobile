import SwiftUI

/// Everything about one song, with one large button: request it, or vote for it if someone else has requested it.
struct RequestSheet: View {
    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windowWidth) private var windowWidth
    let song: Song
    @State private var message = ""
    @State private var isShoutout = false
    /// The shout-out is a recording.
    @State private var records = false
    @State private var isSending = false
    @State private var isRequesting = false
    @State private var wasSent = false
    @State private var problem: String?
    @State private var asksToWithdraw = false
    @FocusState private var isWriting: Bool

    var body: some View {
        ZStack {
            if wasSent {
                RequestSent(
                    title: "Request sent",
                    detail: "“\(song.title)” is in the queue of \(room.event.artist.name)\(isShoutout ? ", with your shout-out" : "").")
                    .transition(.opacity)
                    .id("sent")
            } else {
                form
                    .transition(.opacity)
                    .id("form")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SheetBackdrop(song: song) }
        #if os(Android)
        // Skip draws the handle above the sheet.
        .overlay(alignment: .top) {
            Capsule()
                .fill(Color.white.opacity(0.35))
                .frame(width: 36, height: 4)
                .padding(.top, 10)
        }
        .presentationDragIndicator(.hidden)
        #else
        .presentationDragIndicator(.visible)
        #endif
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: wasSent)
        .task(id: wasSent) {
            guard wasSent else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { dismiss() }
        }
    }

    /// The one in the queue. Not while the user sends it, or its buttons would show for a moment.
    private var request: SongRequest? { isRequesting ? nil : room.request(for: song) }

    private var form: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        SongCover(song, size: .hero, side: isWriting || showsRecorder ? 96 : coverSide)
                            .padding(.top, isWriting || showsRecorder ? 28 : 44)
                        details
                            .padding(.top, 22)
                    }
                    .closesKeyboardOnTap()
                    messageBox
                        .padding(.top, 24)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
                .animation(.snappy(duration: 0.3), value: isWriting)
                .animation(.snappy(duration: 0.3), value: isShoutout)
                .animation(.snappy(duration: 0.3), value: records)
            }
            .scrollDismissesKeyboard(.immediately)
            #if os(iOS)
            .scrollBounceBehavior(.basedOnSize)
            #endif
            footer
                .closesKeyboardOnTap()
        }
    }

    private var coverSide: CGFloat { max(160, min(windowWidth - 120, 300)) }

    private var details: some View {
        VStack(spacing: 5) {
            Text(song.title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(4)
            if song.target.isArtist {
                Text("Any song by this artist")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.preview)
            } else if song.target.kind == .freeform {
                Text("\(room.event.artist.name) will look for it")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.preview)
            } else {
                credit
            }
            if !facts.isEmpty {
                Text(facts)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var credit: some View {
        // `nil` if the user came from the page of the artist.
        let artist = room.catalog?.artist(named: song.target.credit)
            .flatMap { navigation.path.last == .artist($0) ? nil : $0 }
        let name = Text(song.target.credit)
            .font(.system(size: 17, weight: artist == nil ? .regular : .medium))
            .foregroundStyle(artist == nil ? Theme.preview : Theme.link)
            .lineLimit(2)
        if let artist {
            Button {
                dismiss()
                navigation.open(.artist(artist))
            } label: {
                name
            }
            .buttonStyle(.plain)
        } else {
            name
        }
    }

    private var facts: String {
        // The album of a single has the name of the song.
        [song.album == song.title ? "" : song.album, song.length ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: Message

    private var messageBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            if request == nil, room.canRequest {
                NoteInput(
                    recorder: room.recorder, prompt: isShoutout ? "Write your shout-out" : "Add a message (optional)",
                    text: $message, canRecord: isShoutout && takesRecordings, records: $records, isWriting: $isWriting)
                ZStack {
                    if takesRecordings || !text.isEmpty { purpose }
                }
            }
        }
    }

    private var takesRecordings: Bool { room.session.takesShoutouts && room.session.allowAudioShoutouts }

    private var showsRecorder: Bool {
        request == nil && room.canRequest && isShoutout && takesRecordings && records
    }

    private var note: RequestNote? {
        if showsRecorder { return room.recorder.isReady ? .recording : nil }
        return text.isEmpty ? nil : .text(text, isShoutout: isShoutout && room.session.takesShoutouts)
    }

    /// The user wants to send a shout-out, but there is none yet.
    private var lacksShoutout: Bool { isShoutout && takesRecordings && note == nil }

    /// For whom the message is.
    private var purpose: some View {
        VStack(alignment: .leading, spacing: 4) {
            if room.session.takesShoutouts {
                Toggle(isOn: $isShoutout) {
                    HStack(spacing: 10) {
                        Symbol("megaphone.fill", size: 15)
                            .foregroundStyle(isShoutout ? Theme.warning : Theme.muted)
                        Text("Make it a shout-out")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white)
                    }
                }
                .tint(Theme.accent)
            }
            if isShoutout || !text.isEmpty {
                Text(
                    isShoutout
                        ? "\(room.event.artist.name) can share it with everyone listening."
                        : "Only \(room.event.artist.name) can read it."
                )
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 4)
    }

    private var text: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: Buttons

    private var footer: some View {
        VStack(spacing: 10) {
            if let problem {
                Text(problem)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.warning)
                    .multilineTextAlignment(.center)
            }
            if let hint {
                Text(hint)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.preview)
                    .multilineTextAlignment(.center)
            }
            mainButton
            if let request, room.isOwn(request), request.status == .pending {
                Button("Withdraw") { asksToWithdraw = true }
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.danger)
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                    .withdrawDialog(isPresented: $asksToWithdraw, title: song.title) {
                        await run { if await !room.withdraw(request) { throw takeProblem() } }
                    }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
    }

    /// What the user should know before they tap the button.
    private var hint: String? {
        if let request {
            if room.isOwn(request) {
                return request.status == .queued ? "Playing soon" : votesText(request)
            }
            return "Someone has already requested this. \(votesText(request) ?? "Add your vote.")"
        }
        guard room.canRequest else {
            guard room.session.takesSongs else { return nil }
            let canWithdraw = room.requests.contains { room.isOwn($0) && $0.status == .pending }
            return canWithdraw ? "Withdraw a request to send another one, or vote in the queue." : "You can still vote in the queue."
        }
        return room.requestsLeft.map { $0 == 1 ? "This is your last request" : "\($0) requests left" }
    }

    private func votesText(_ request: SongRequest) -> String? {
        switch request.votes {
        case 0: nil
        case 1: "1 vote so far."
        default: "\(request.votes) votes so far."
        }
    }

    @ViewBuilder private var mainButton: some View {
        if let request {
            if room.isOwn(request) {
                RequestButtonLabel(title: "You requested this", symbol: "checkmark", color: Theme.friend.opacity(0.2))
            } else {
                button(
                    request.hasVoted ? "Voted" : "Vote for it", symbol: request.hasVoted ? "checkmark" : "arrow.up",
                    color: request.hasVoted ? Color.white.opacity(0.16) : Theme.accent
                ) {
                    await run {
                        await room.toggleVote(request)
                        if room.problem != nil { throw takeProblem() }
                    }
                }
                .sensoryFeedback(.selection, trigger: request.hasVoted)
            }
        } else if room.canRequest {
            button(problem == nil ? "Request" : "Try again", symbol: nil, color: Theme.accent) {
                isRequesting = true
                room.recorder.stop()
                await run {
                    try await room.send(song, note)
                    isWriting = false
                    withAnimation(.snappy) { wasSent = true }
                }
                isRequesting = wasSent
            }
            .opacity(lacksShoutout ? 0.4 : 1)
            .disabled(lacksShoutout)
        } else {
            RequestButtonLabel(
                title: room.session.takesSongs ? "No requests left" : "Requests are closed",
                symbol: room.session.takesSongs ? nil : "lock.fill", color: Color.white.opacity(0.1))
                .opacity(0.8)
        }
    }

    private func button(
        _ title: String, symbol: String?, color: Color, action: @escaping () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            RequestButtonLabel(title: title, symbol: symbol, color: color, isBusy: isSending)
        }
        .buttonStyle(.plain)
        .disabled(isSending)
    }

    private func run(_ action: () async throws -> Void) async {
        guard !isSending else { return }
        isSending = true
        problem = nil
        do {
            try await action()
        } catch {
            problem = error.localizedDescription
        }
        isSending = false
    }

    /// The sheet covers the alert of the screen below it.
    private func takeProblem() -> Failure {
        defer { room.problem = nil }
        return Failure(errorDescription: room.problem?.reason)
    }
}

struct RequestButtonLabel: View {
    let title: String
    let symbol: String?
    let color: Color
    var isBusy = false

    var body: some View {
        ZStack {
            HStack(spacing: 8) {
                if let symbol { Symbol(symbol, size: 16) }
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(1)
            }
            .opacity(isBusy ? 0 : 1)
            if isBusy { ProgressView().tint(.white) }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(color)
        .clipShape(Capsule())
    }
}

/// The cover as light behind the sheet.
struct SheetBackdrop: View {
    @Environment(\.windowWidth) private var windowWidth
    let song: Song
    private static let side: CGFloat = 90

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background
            ZStack {
                CoverPlaceholder(key: song.colorKey, side: Self.side)
                if let url = song.artwork?.url(.row) { RemotePhoto(url: url, maxPixels: 180) }
            }
            .frame(width: Self.side, height: Self.side)
            .clipped()
            // Small, then blurred, then scaled up: a large blur is slow.
            .blur(radius: 14)
            .saturation(1.4)
            .scaleEffect(windowWidth / Self.side * 3.4)
            .frame(width: windowWidth, height: windowWidth)
            .allowsHitTesting(false)
            LinearGradient(
                colors: [Theme.background.opacity(0.5), Theme.background.opacity(0.92)], startPoint: .top,
                endPoint: .bottom)
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct RequestSent: View {
    let title: String
    let detail: String
    @State private var isShown = false

    var body: some View {
        VStack(spacing: 10) {
            Symbol("checkmark", size: 44)
                .foregroundStyle(.white)
                .frame(width: 108, height: 108)
                .background(Theme.friend)
                .clipShape(Circle())
                .scaleEffect(isShown ? 1 : 0.4)
                .opacity(isShown ? 1 : 0)
                .padding(.bottom, 14)
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 16))
                .foregroundStyle(Theme.preview)
                .multilineTextAlignment(.center)
                .lineLimit(4)
        }
        .padding(.horizontal, 40)
        .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.45)) { isShown = true } }
    }
}

extension View {
    func withdrawDialog(isPresented: Binding<Bool>, title: String, withdraw: @escaping () async -> Void) -> some View {
        confirmationDialog("Withdraw “\(title)”?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Withdraw", role: .destructive) { Task { await withdraw() } }
            Button("Keep it", role: .cancel) {}
        }
    }
}
