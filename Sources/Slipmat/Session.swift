import Foundation
import Observation
import SkipFuse
import SkipKeychain

struct Account: Decodable {
    struct Settings: Codable {
        let version: Int
        let preferredMusicService: String?
    }

    /// The part of the user in the team of an artist.
    struct Membership: Decodable {
        let artistSlug: String
        let postAsArtist: Bool
        let manageEvents: Bool
    }

    let pid: String
    let username: String
    let photoUrl: String?
    let memberships: [Membership]
    let meta: Settings?

    var musicService: MusicService? { meta?.preferredMusicService.flatMap(MusicService.init(rawValue:)) }

    /// The name beside the name of an artist, which is often the same as the username.
    var handle: String { "@\(username)" }
}

@MainActor @Observable final class Session {
    enum State {
        case restoring
        case restoreFailed
        case signedOut
        case connecting
        case waitingForBrowser
        case signedIn(API, Account)
        case signingOut
    }

    private(set) var state = State.restoring {
        didSet {
            // The case only, because `signedIn` holds the key.
            Log.info("Session: \(String(describing: state).prefix { $0 != "(" })")
        }
    }
    private(set) var errorMessage: String?

    let store = Store()
    private static let keyName = "apiKey"
    private var signInTask: Task<Void, Never>?

    /// Signs in with the saved account at once. Without one, the server must answer, but a server that does not answer
    /// says nothing about the key, so the key stays.
    func restore() async {
        state = .restoring
        errorMessage = nil
        do {
            let key = try keychain("Could not read the saved session.") {
                try Keychain.shared.string(forKey: Self.keyName)
            }
            guard let key else {
                // The database can come from a backup of another device, but the key cannot.
                store.clear()
                state = .signedOut
                return
            }
            let api = API(key: key)
            if let account = await store.account() {
                state = .signedIn(api, account)
            } else {
                let account = try await api.account()
                store.save(account)
                state = .signedIn(api, account)
            }
        } catch let error as APIError where error.status == 401 {
            expire(error)
        } catch {
            state = .restoreFailed
            errorMessage = error.localizedDescription
        }
    }

    /// Signs in on the website. `open` shows a URL in the browser and reports whether that worked.
    func signIn(open: @escaping (URL, @escaping (Bool) -> Void) -> Void) {
        state = .connecting
        errorMessage = nil
        signInTask = Task {
            do {
                let key = try await requestKey(open: open)
                do {
                    try Task.checkCancellation()
                    try keychain("Could not save your session securely.") {
                        try Keychain.shared.set(key, forKey: Self.keyName)
                    }
                } catch {
                    // A new task, because a cancelled one cannot send requests.
                    Task { try? await API(key: key).revoke() }
                    throw error
                }
                await restore()
            } catch {
                // Cancelling can come with a reason, such as a browser that did not open.
                if !Task.isCancelled { errorMessage = error.localizedDescription }
                state = .signedOut
            }
        }
    }

    func cancelSignIn() {
        errorMessage = nil
        signInTask?.cancel()
    }

    func signOut() async {
        guard case .signedIn(let api, _) = state else { return }
        state = .signingOut
        do {
            try deleteKey()
        } catch {
            state = .restoreFailed
            errorMessage = error.localizedDescription
            return
        }
        do {
            try await api.revoke()
        } catch let error as APIError where error.status == 401 {
            // The server has already revoked the key.
        } catch {
            errorMessage = "Signed out here, but Slipmat could not revoke this session."
        }
        state = .signedOut
    }

    /// Ends the session after the server refused its key.
    func expire(_ error: APIError) {
        do {
            try deleteKey()
            state = .signedOut
            errorMessage = error.localizedDescription
        } catch {
            state = .restoreFailed
            errorMessage = error.localizedDescription
        }
    }

    private func requestKey(open: (URL, @escaping (Bool) -> Void) -> Void) async throws -> String {
        struct Start: Decodable {
            let requestId: String
            let pollToken: String
            let expiresIn: Int
        }
        struct Reply: Decodable {
            let apiKey: String?
        }
        let expired = Failure(errorDescription: "This sign-in has expired. Sign in again.")
        let api = API(key: nil)
        let start: Start = try await API.decode(api.post("auth/app/start/", ["client": "MOBILE"]))
        let expiry = Date.now.addingTimeInterval(TimeInterval(start.expiresIn))
        state = .waitingForBrowser
        let page = API.site.appending(path: "app/login/")
        open(page.appending(queryItems: [URLQueryItem(name: "requestId", value: start.requestId)])) { opened in
            guard !opened else { return }
            Log.error("Could not open \(page)")
            self.errorMessage = "Could not open your browser."
            self.signInTask?.cancel()
        }
        let poll = ["requestId": start.requestId, "pollToken": start.pollToken]
        var failures = 0
        while Date.now < expiry {
            try await Task.sleep(for: .seconds(2))
            do {
                let reply: Reply = try await API.decode(api.post("auth/app/poll/", poll))
                if let key = reply.apiKey { return key }
                failures = 0
                errorMessage = nil
            } catch let error as APIError where error.status == 401 {
                throw expired
            } catch {
                try Task.checkCancellation()
                // The system suspends the app while the browser is open, which breaks the request of that moment.
                failures += 1
                if failures > 1 { errorMessage = error.localizedDescription }
            }
        }
        throw expired
    }

    /// Also deletes the chats of the account, and ends its notifications and the stream.
    private func deleteKey() throws {
        try keychain("Could not remove your saved session.") {
            try Keychain.shared.removeValue(forKey: Self.keyName)
        }
        store.clear()
        Push.shared.stop()
        LivePlayer.shared.close()
    }

    private func keychain<Value>(_ failure: String, _ action: () throws -> Value) throws -> Value {
        do {
            return try action()
        } catch {
            Log.error("\(failure) \(error)")
            throw Failure(errorDescription: failure)
        }
    }
}

extension API {
    func account() async throws -> Account {
        try await Self.decode(get("account/hello/"))
    }

    fileprivate func revoke() async throws {
        _ = try await post("auth/app/revoke/", [String: String]())
    }
}
