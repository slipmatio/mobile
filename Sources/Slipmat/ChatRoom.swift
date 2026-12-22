import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import MessagePack
import Observation
import SkipFuse

/// One chat channel: its recent messages, kept up to date over a WebSocket that reconnects when it drops.
@MainActor @Observable final class ChatRoom {
    let slug = "sandbox"
    private(set) var messages: [ChatMessage] = []
    private(set) var isConnected = false

    private let api: API
    private var lastFrameAt = Date.now

    init(api: API) {
        self.api = api
    }

    /// Runs until the calling task is cancelled, or throws when the server refuses the API key.
    func run() async throws {
        var delay = 1
        while !Task.isCancelled {
            let socket = api.webSocket()
            do {
                try await withTaskCancellationHandler {
                    try await listen(to: socket) { delay = 1 }
                } onCancel: {
                    socket.cancel(with: .goingAway, reason: nil)
                }
            } catch {
                Log.error("Chat disconnected: \(error)")
            }
            isConnected = false
            socket.cancel(with: .goingAway, reason: nil)
            if (socket.response as? HTTPURLResponse)?.statusCode == 403 {
                throw APIError(status: 401, message: nil)
            }
            try await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 30)
        }
    }

    func send(_ text: String) async throws {
        struct Body: Encodable {
            let contentRaw: String
            let asUser = true
        }
        _ = try await api.post("chat/channels/\(slug)/messages/", Body(contentRaw: text))
    }

    private func listen(to socket: URLSessionWebSocketTask, onConnect: () -> Void) async throws {
        socket.resume()
        // The server sends the first frame when the socket is subscribed. Loading after it leaves no gap.
        _ = try await socket.receive()
        try await load()
        isConnected = true
        onConnect()

        lastFrameAt = .now
        let heartbeat = Task { await sendHeartbeats(over: socket) }
        defer { heartbeat.cancel() }
        while true {
            let frame = try await socket.receive()
            lastFrameAt = .now
            try await handle(frame)
        }
    }

    /// Closes the socket when the server goes silent, which makes `listen` throw.
    private func sendHeartbeats(over socket: URLSessionWebSocketTask) async {
        while !Task.isCancelled, lastFrameAt.timeIntervalSinceNow > -55 {
            try? await socket.send(.string(#"{"event":"heartbeat"}"#))
            try? await Task.sleep(for: .seconds(25))
        }
        socket.cancel(with: .goingAway, reason: nil)
    }

    /// Joins the channel if needed, and loads its recent messages.
    private func load() async throws {
        struct Body: Encodable {
            let currentChannelSlug: String
            let autoJoin = true
            let roomOnly = true
        }
        struct Response: Decodable {
            let currentChannelMessages: [ChatMessage]?
        }
        let response: Response = try await API.decode(api.post("chat/bootstrap/", Body(currentChannelSlug: slug)))
        messages = []
        merge(response.currentChannelMessages ?? [])
    }

    private func handle(_ frame: URLSessionWebSocketTask.Message) async throws {
        guard case .data(let bytes) = frame,
              case let value = try MessagePack.unpack(bytes).value,
              let event = value["event"]?.stringValue,
              value["channelSlug"]?.stringValue == slug
        else { return }
        switch event {
        case "chat.message":
            let json = try JSONSerialization.data(withJSONObject: value.jsonObject)
            merge([try API.decode(json)])
        case "chat.refresh":
            try await load()
        default:
            break
        }
    }

    /// The server sends a message again when it changes.
    private func merge(_ incoming: [ChatMessage]) {
        let ids = Set(incoming.map(\.id))
        messages.removeAll { ids.contains($0.id) }
        messages += incoming.filter { $0.isHidden != true }
        messages.sort { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }
}

private extension MessagePackValue {
    var jsonObject: Any {
        switch self {
        case .bool(let value): value
        case .int(let value): value
        case .uint(let value): value
        case .float(let value): value
        case .double(let value): value
        case .string(let value): value
        case .array(let values): values.map(\.jsonObject)
        case .map(let values):
            Dictionary(uniqueKeysWithValues: values.map { ($0.stringValue ?? "", $1.jsonObject) })
        case .nil, .binary, .extended: NSNull()
        }
    }
}
