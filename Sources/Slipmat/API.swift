import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import SkipFuse

struct API: Sendable {
    let key: String?

    static let site = url("https://slipmat.io", override: "site-url")
    static let streams = url("https://frankie.slipmat.io", override: "stream-url")
    private static let server = url("https://api.slipmat.io", override: "api-url")

    /// Debug builds use the public sandbox, or the URL in the `override` text file in `Resources` if it exists. Release
    /// builds always use production.
    private static func url(_ production: String, override: String) -> URL {
        #if DEBUG
        guard let file = Bundle.module.url(forResource: override, withExtension: "txt") else {
            return URL(string: "https://sandbox.sli.pm")!
        }
        let text = try! String(contentsOf: file, encoding: .utf8)
        return URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))!
        #else
        return URL(string: production)!
        #endif
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        // The API key must be the only credential, so a session cookie can never hide an invalid key.
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    func get(_ path: String, query: [String: String] = [:]) async throws -> Data {
        try await get(path, items: query.map { URLQueryItem(name: $0.key, value: $0.value) })
    }

    /// For a query that has a name more than once.
    func get(_ path: String, items: [URLQueryItem]) async throws -> Data {
        var request = request(path)
        if !items.isEmpty { request.url!.append(queryItems: items) }
        return try await send(request)
    }

    func post(_ path: String, _ body: some Encodable) async throws -> Data {
        try await send("POST", path, body)
    }

    func put(_ path: String, _ body: some Encodable) async throws -> Data {
        try await send("PUT", path, body)
    }

    func patch(_ path: String, _ body: some Encodable) async throws -> Data {
        try await send("PATCH", path, body)
    }

    func delete(_ path: String) async throws -> Data {
        var request = request(path)
        request.httpMethod = "DELETE"
        return try await send(request)
    }

    struct File {
        var field = "file"
        let url: URL
        let name: String
        let type: String

        /// A photo that `PhotoMaker` made.
        static func photo(_ url: URL, field: String = "file") -> File {
            let type = url.pathExtension
            return File(field: field, url: url, name: "photo.\(type)", type: "image/\(type == "jpg" ? "jpeg" : type)")
        }
    }

    /// Sends files with the fields of a form. `onProgress` gets the part that is sent, from 0 to 1.
    func upload(
        _ path: String, fields: [String: String] = [:], files: [File],
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> Data {
        let boundary = UUID().uuidString
        var body = Data()
        for (name, value) in fields {
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8)
        }
        for file in files {
            // Browsers write %22 for a quote, but Slipmat would show that in the name.
            let name = file.name.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
            body += Data("""
                --\(boundary)\r
                Content-Disposition: form-data; name="\(file.field)"; filename="\(name)"\r
                Content-Type: \(file.type)\r
                \r

                """.utf8)
            body += try Data(contentsOf: file.url)
            body += Data("\r\n".utf8)
        }
        body += Data("--\(boundary)--\r\n".utf8)
        var request = request(path)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        return try await send(request, upload: (body, UploadProgress(onChange: onProgress)))
    }

    private final class UploadProgress: NSObject, URLSessionTaskDelegate, Sendable {
        let onChange: @Sendable (Double) -> Void

        init(onChange: @escaping @Sendable (Double) -> Void) {
            self.onChange = onChange
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
            totalBytesExpectedToSend: Int64
        ) {
            onChange(Double(totalBytesSent) / Double(max(totalBytesExpectedToSend, 1)))
        }
    }

    private func send(_ method: String, _ path: String, _ body: some Encodable) async throws -> Data {
        try await send(jsonRequest(method, path, body))
    }

    private func jsonRequest(_ method: String, _ path: String, _ body: some Encodable) throws -> URLRequest {
        var request = request(path)
        request.httpMethod = method
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    @MainActor func preview(_ url: URL, update: (DraftPreview) -> Void) async throws {
        var request = try jsonRequest("POST", "chat/preview/", ["url": url.absoluteString])
        request.timeoutInterval = 15
        let chunks = PreviewChunks()
        let session = URLSession(configuration: Self.session.configuration, delegate: chunks, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.dataTask(with: request).resume()
        var buffer = Data()
        for await chunk in chunks.data.stream {
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: 10) {
                try Task.checkCancellation()
                update(try Self.decode(buffer[..<end]))
                buffer.removeSubrange(...end)
            }
        }
    }

    // Android has no URLSession.bytes(for:). A download can split a JSON line anywhere.
    private final class PreviewChunks: NSObject, URLSessionDataDelegate, Sendable {
        let data = AsyncStream<Data>.makeStream()

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            if (dataTask.response as? HTTPURLResponse)?.statusCode == 200 { data.continuation.yield(chunk) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            data.continuation.finish()
        }
    }

    func webSocket() -> URLSessionWebSocketTask {
        var request = request("ws/")
        var url = URLComponents(url: request.url!, resolvingAgainstBaseURL: true)!
        url.scheme = "wss"
        request.url = url.url
        return Self.session.webSocketTask(with: request)
    }

    static func decode<Response: Decodable>(_ data: Data) throws -> Response {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            guard let date = date(try container.decode(String.self)) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 time")
            }
            return date
        }
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            Log.error("Could not decode \(Response.self): \(error)")
            throw Failure(errorDescription: "Could not read the response from Slipmat.")
        }
    }

    static func date(_ timestamp: String) -> Date? {
        // Python leaves out the fraction when it is zero.
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(timestamp))
            ?? (try? Date.ISO8601FormatStyle().parse(timestamp))
    }

    private func request(_ path: String) -> URLRequest {
        var request = URLRequest(url: Self.server.appending(path: path))
        if let key {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func send(_ request: URLRequest, upload: (body: Data, progress: UploadProgress)? = nil) async throws -> Data {
        var request = request
        // Slipmat stores the files before it answers.
        request.timeoutInterval = upload == nil ? 15 : 180
        let call = "\(request.httpMethod!) \(request.url!.path)"
        let start = Date.now
        let data: Data
        let response: URLResponse
        do {
            (data, response) = if let upload {
                try await Self.session.upload(for: request, from: upload.body, delegate: upload.progress)
            } else {
                try await Self.session.data(for: request)
            }
        } catch {
            try Task.checkCancellation()
            Log.error("\(call): \(error)")
            var message = "Could not reach Slipmat. Check your connection and try again."
            #if DEBUG
            message += "\n\n\(request.url!.host()!): \(error.localizedDescription)"
            #endif
            throw Failure(errorDescription: message)
        }
        let status = (response as! HTTPURLResponse).statusCode
        let result = "\(call): HTTP \(status) in \(Int(Date.now.timeIntervalSince(start) * 1000)) ms"
        guard 200..<300 ~= status else {
            Log.error("\(result)\n\(String(decoding: data.prefix(1000), as: UTF8.self))")
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            throw APIError(status: status, message: body?.message ?? body?.detail)
        }
        Log.info(result)
        return data
    }

    private struct ErrorBody: Decodable {
        let message: String?
        let detail: String?
    }
}

/// An error whose cause is in the log and whose text is for the user.
struct Failure: LocalizedError {
    let errorDescription: String?
}

/// A refusal from the server.
struct APIError: LocalizedError {
    let status: Int
    let message: String?

    var errorDescription: String? {
        status == 401 ? "Your session has expired. Sign in again." : message ?? "Slipmat is unavailable (\(status)). Please try again."
    }
}
