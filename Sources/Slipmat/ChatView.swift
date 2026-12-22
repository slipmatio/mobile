import SwiftUI

struct ChatView: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State var room: ChatRoom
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
        .navigationTitle(room.isConnected ? "#\(room.slug)" : "Connecting…")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Sign out") {
                Task { await session.signOut() }
            }
        }
        // The system closes sockets in the background, so reconnect at once when the app returns.
        .task(id: scenePhase == .background) {
            guard scenePhase != .background else { return }
            do {
                try await room.run()
            } catch let error as APIError {
                session.expire(error)
            } catch {}
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(room.messages) { message in
                        MessageRow(message: message)
                    }
                }
                .padding()
            }
            .onChange(of: room.messages.last?.id) { _, id in
                if let id { proxy.scrollTo(id, anchor: .bottom) }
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
                try await room.send(draft)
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
