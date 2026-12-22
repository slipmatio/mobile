import SwiftUI

struct MessageComposer: View {
    @Environment(ChatSession.self) private var chats
    @Bindable var chat: Chat
    @State private var problem: String?
    private static let maxLength = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let notice = tooLong ?? problem {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(Color(hex: 0xFFA68C))
                    .padding(.horizontal, 14)
            }
            HStack(alignment: .bottom, spacing: 0) {
                TextField("Message", text: $chat.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(6)
                    .font(.system(size: 17))
                    .foregroundStyle(.white)
                    #if !os(Android)
                    // The Android field has its own padding.
                    .padding(.leading, 16)
                    .padding(.vertical, 10)
                    #endif
                Button(action: send) {
                    Symbol("arrow.up", size: 16)
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(canSend ? Theme.accent : Theme.quietBadge)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .opacity(text.isEmpty ? 0 : 1)
                .animation(.easeOut(duration: 0.15), value: text.isEmpty)
                .accessibilityLabel("Send")
                .padding(4)
            }
            .frame(minHeight: 42)
            .composerField()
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

    private var text: String { chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canSend: Bool { !text.isEmpty && tooLong == nil }

    private var tooLong: String? {
        let extra = text.unicodeScalars.count - Self.maxLength
        return extra > 0 ? "\(extra) characters too long" : nil
    }

    private func send() {
        do {
            try chats.send(text, to: chat)
            chat.draft = ""
        } catch {
            problem = error.localizedDescription
        }
    }
}

private extension View {
    @ViewBuilder func composerField() -> some View {
        #if os(Android)
        background(Theme.panel).clipShape(RoundedRectangle(cornerRadius: 21))
        #else
        if #available(iOS 26, macOS 26, *) {
            glassEffect(.regular.interactive(), in: .rect(cornerRadius: 21))
        } else {
            background(Theme.panel, in: RoundedRectangle(cornerRadius: 21))
        }
        #endif
    }
}
