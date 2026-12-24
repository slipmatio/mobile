import SwiftUI

extension Recorder {
    /// One for all chats, because Android never frees the player of a recorder.
    static let voiceMessage = Recorder(limit: nil)
}

/// Opens the recorder for a voice message.
struct VoiceButton: View {
    /// The title of the send button.
    let sendTitle: String
    let send: (ChatMessage.Audio) -> Void
    private let recorder = Recorder.voiceMessage
    @State private var isOpen = false
    @State private var isSending = false
    @State private var asksToDiscard = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            Symbol("mic.fill", size: 18)
                .foregroundStyle(Theme.preview)
                .frame(width: 42, height: 42)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Record a voice message")
        .sheet(isPresented: $isOpen) {
            Task { await close() }
        } content: {
            VoiceSheet(recorder: recorder, sendTitle: sendTitle) {
                isSending = true
                isOpen = false
            }
        }
        // Comes after the sheet, because a swipe or the back button of Android closes the sheet without a question.
        .alert("Discard the voice message?", isPresented: $asksToDiscard) {
            Button("Discard", role: .destructive) { recorder.forget() }
            Button("Keep", role: .cancel) { isOpen = true }
        }
    }

    private func close() async {
        await recorder.finish()
        defer { isSending = false }
        if isSending, let take = recorder.giveAway() {
            send(
                ChatMessage.Audio(
                    originalFilename: "Voice message.m4a", fileSize: UploadFiles.size(of: take.file),
                    durationSeconds: take.seconds, file: take.file.lastPathComponent))
        } else if let take = recorder.take, take.seconds > 3 {
            asksToDiscard = true
        } else {
            recorder.forget()
        }
    }
}

struct VoiceSheet: View {
    let recorder: Recorder
    let sendTitle: String
    let send: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    RecorderView(
                        recorder: recorder, refusal: "Allow the microphone in Settings to record a voice message.")
                }
                #if os(iOS)
                .scrollBounceBehavior(.basedOnSize)
                #endif
                Button(action: send) {
                    RequestButtonLabel(title: sendTitle, symbol: nil, color: Theme.accent)
                        .opacity(recorder.isReady ? 1 : 0.4)
                }
                .buttonStyle(.plain)
                .disabled(!recorder.isReady)
                .padding(.horizontal, 24)
                .padding(.bottom, 14)
            }
            .themedScreen()
            .navigationTitle("Voice message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton() }
            }
        }
        .presentationDetents([.height(456)])
        #if os(Android)
        // Skip draws the handle above the sheet.
        .presentationDragIndicator(.hidden)
        .tint(.white)
        #endif
        .preferredColorScheme(.dark)
        // The user can come back to a recording that is not sent.
        .onAppear { if recorder.take == nil { recorder.record() } }
    }
}
