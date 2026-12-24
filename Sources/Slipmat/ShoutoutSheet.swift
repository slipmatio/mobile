import SwiftUI

/// The one message to the artist: a text, or a recording if the artist takes them.
struct NoteInput: View {
    let recorder: Recorder
    let prompt: String
    @Binding var text: String
    let canRecord: Bool
    @Binding var records: Bool
    let isWriting: FocusState<Bool>.Binding

    var body: some View {
        VStack(spacing: 0) {
            // In a stack that is always there, or Android makes the field again.
            VStack(spacing: 0) {
                if canRecord {
                    Picker("Shout-out", selection: $records) {
                        Text("Write").tag(false)
                        Text("Record").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.bottom, 12)
                }
            }
            ZStack(alignment: .top) {
                if canRecord && records {
                    RecorderView(
                        recorder: recorder,
                        refusal: "Allow the microphone in Settings to record a shout-out. You can also write one.")
                        .background(Color.white.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .transition(.opacity)
                        .id("recorder")
                } else {
                    field
                        .transition(.opacity)
                        .id("field")
                }
            }
        }
        .onChange(of: records) { if records { isWriting.wrappedValue = false } }
    }

    private var field: some View {
        TextField(
            "", text: $text, prompt: Text(prompt).foregroundStyle(Theme.muted), axis: .vertical
        )
        .font(.system(size: 16))
        .foregroundStyle(.white)
        .lineLimit(5)
        .focused(isWriting)
        .textFieldStyle(.plain)
        #if !os(Android)
        // Android has its own space inside a field.
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        #endif
        .background(Color.white.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .onChange(of: text) {
            // The limit of Slipmat.
            if text.count > 1000 { text = String(text.prefix(1000)) }
        }
    }
}

/// Sends a shout-out without a song.
struct ShoutoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    let room: RequestRoom
    @State private var message = ""
    @State private var records = true
    @State private var isSending = false
    @State private var wasSent = false
    @State private var problem: String?
    @FocusState private var isWriting: Bool

    var body: some View {
        ZStack {
            if wasSent {
                RequestSent(
                    title: "Shout-out sent", detail: "\(room.event.artist.name) can now share it with everyone listening.")
                    .transition(.opacity)
                    .id("sent")
            } else {
                form
                    .transition(.opacity)
                    .id("form")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            EventBackdrop(event: room.event, zoom: 3.4)
                .overlay { Theme.background.opacity(0.55) }
                .ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            if !wasSent {
                CloseButton()
                    .frame(width: 44, height: 44)
                    .glassCircle()
                    .buttonStyle(.plain)
                    .padding(16)
            }
        }
        .presentationDragIndicator(.hidden)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: wasSent)
        .task(id: wasSent) {
            guard wasSent else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { dismiss() }
        }
    }

    private var canRecord: Bool { room.session.allowAudioShoutouts }

    private var form: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    VStack(spacing: 8) {
                        Symbol("megaphone.fill", size: 30)
                            .foregroundStyle(Theme.warning)
                            .frame(width: 76, height: 76)
                            .background(Theme.warning.opacity(0.16))
                            .clipShape(Circle())
                            .padding(.bottom, 8)
                        Text("Send a shout-out")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Say hello, or wish someone a happy birthday. \(room.event.artist.name) can share it with everyone listening.")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.preview)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 44)
                    .closesKeyboardOnTap()
                    NoteInput(
                        recorder: room.recorder, prompt: "Greetings to everyone at the afterparty…", text: $message,
                        canRecord: canRecord, records: $records, isWriting: $isWriting)
                        .padding(.top, 26)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.immediately)
            #if os(iOS)
            .scrollBounceBehavior(.basedOnSize)
            #endif
            footer
                .closesKeyboardOnTap()
        }
    }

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
            }
            Button {
                Task { await send() }
            } label: {
                RequestButtonLabel(
                    title: problem == nil ? "Send" : "Try again", symbol: nil, color: Theme.accent, isBusy: isSending)
                    .opacity(note == nil ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .disabled(isSending || note == nil || !room.canShoutout)
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
    }

    private var hint: String? {
        guard room.session.isOpen, room.session.takesShoutouts else { return "Shout-outs are closed" }
        return room.shoutoutsLeft.map {
            switch $0 {
            case 0: "You have no shout-outs left"
            case 1: "This is your last shout-out"
            default: "\($0) shout-outs left"
            }
        }
    }

    /// `nil` while there is nothing to send.
    private var note: RequestNote? {
        if canRecord && records { return room.recorder.isReady ? .recording : nil }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : .text(text, isShoutout: true)
    }

    private func send() async {
        guard let note, !isSending else { return }
        isSending = true
        problem = nil
        room.recorder.stop()
        do {
            try await room.send(nil, note)
            isWriting = false
            withAnimation(.snappy) { wasSent = true }
        } catch {
            problem = error.localizedDescription
        }
        isSending = false
    }
}
