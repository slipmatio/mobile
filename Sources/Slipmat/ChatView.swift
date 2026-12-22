import SwiftUI

struct ChatView: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    @State private var draft = ""
    @State private var isSending = false
    @State private var sendError: String?

    var body: some View {
        VStack(spacing: 0) {
            messageList
            if let sendError {
                Text(sendError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            composer
        }
        .themedScreen()
        .navigationTitle(chats.isConnected ? chat.name : "Connecting…")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: chats.loadCount) {
            try? await chats.loadHistory(of: chat)
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(chat.messages) { message in
                        MessageRow(message: message)
                            .onAppear { chats.saw(message, in: chat) }
                    }
                }
                .padding()
            }
            // The count, because loading the history adds messages above the last one.
            .onChange(of: chat.messages.count, initial: true) {
                if let id = chat.messages.last?.id { proxy.scrollTo(id, anchor: .bottom) }
            }
        }
    }

    private var composer: some View {
        HStack {
            TextField("Message", text: $draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit(send)
            Button("Send", action: send)
                .disabled(!canSend)
        }
        .padding()
    }

    private var canSend: Bool {
        !isSending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        guard canSend else { return }
        isSending = true
        Task {
            do {
                try await chats.send(draft, to: chat)
                draft = ""
                sendError = nil
            } catch {
                sendError = error.localizedDescription
            }
            isSending = false
        }
    }
}

struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        if message.isSystem {
            Text(message.text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(message.nick)
                        .bold()
                    Text(message.createdAt.formatted(date: .omitted, time: .shortened))
                        .foregroundStyle(.secondary)
                }
                .font(.footnote)
                Text(message.text)
            }
        }
    }
}
