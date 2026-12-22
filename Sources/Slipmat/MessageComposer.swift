import SwiftUI

struct MessageComposer: View {
    @Environment(ChatSession.self) private var chats
    @Bindable var chat: Chat
    @Binding var caret: Int?
    let openPhoto: (URL) -> Void
    @State private var problem: String?
    private static let maxLength = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // For the reason of this stack and the one in `field`, see "a text field loses the focus" in `learnings.md`.
            VStack(spacing: 0) {
                if let notice = tooLong ?? problem {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(Color(hex: 0xFFA68C))
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                AttachButton(limit: Chat.maxDraftPhotos - chat.draftPhotos.count, attach: attach)
                field
            }
            .glassGroup()
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background {
            // The messages fade out below the field, so that no text shows under it.
            LinearGradient(
                colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
        .onChange(of: chat.draft) { problem = nil }
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                if !chat.draftPhotos.isEmpty {
                    DraftPhotos(chat: chat, openPhoto: openPhoto)
                        .transition(.opacity)
                }
            }
            HStack(alignment: .bottom, spacing: 0) {
                ComposerField(
                    text: $chat.draft, caret: $caret, mentions: chats.mentionRanges(in: chat),
                    prompt: chat.draftPhotos.isEmpty ? "Message" : "Add a caption", pastePhotos: attach)
                Button(action: send) {
                    Symbol("arrow.up", size: 16)
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(canSend ? Theme.accent : Theme.quietBadge)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .opacity(isEmpty ? 0 : 1)
                .animation(.easeOut(duration: 0.15), value: isEmpty)
                .accessibilityLabel("Send")
                .padding(4)
            }
            .frame(minHeight: 42)
        }
        .composerField()
    }

    private var isEmpty: Bool { text.isEmpty && chat.draftPhotos.isEmpty }

    private var text: String { chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canSend: Bool {
        !isEmpty && tooLong == nil && chat.draftPhotos.allSatisfy { $0.photo != nil }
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

    private func send() {
        do {
            try chats.send(text, photos: chat.draftPhotos.compactMap(\.photo), to: chat)
            withAnimation(.snappy(duration: 0.25)) { chat.clearDraft() }
        } catch {
            problem = error.localizedDescription
        }
    }
}

private extension View {
    /// Glass must not show other glass through it, so the button and the field share one container.
    @ViewBuilder func glassGroup() -> some View {
        #if os(Android)
        self
        #else
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing: 0) { self }
        } else {
            self
        }
        #endif
    }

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
