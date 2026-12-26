import Foundation
import Observation
import SkipFuse
import SwiftUI
#if canImport(UserNotifications)
import UserNotifications
#endif

/// The notifications that the system shows. The server sends them to this phone while the user is signed in.
@MainActor @Observable final class Push {
    /// A notification that the user tapped.
    struct Tap: Equatable {
        /// The page on the site that the notification is about.
        let path: String
        /// What it is about: `chat:<slug>` or `notification:<ID>`.
        let tag: String

        /// `nil` also for the chat of an event, which is on the page of the event.
        var chatSlug: String? { path.hasPrefix("/chat/") ? Push.chatSlug(of: tag) : nil }
        /// The ID in the list of notifications on the site. Chat messages are not in that list.
        var notificationID: String? { tag.hasPrefix("notification:") ? String(tag.dropFirst(13)) : nil }
        var page: URL? { path.hasPrefix("/") ? URL(string: API.site.absoluteString + path) : nil }
    }

    /// What the server knows about this phone.
    private enum Registration: Equatable {
        case unknown, none, token(String)
    }

    static let shared = Push()

    /// Whether the user allows notifications, or has not been asked. `nil` until the app knows.
    private(set) var permission: UNAuthorizationStatus?
    /// Stays until the app has opened it, because the chats can still be loading.
    var tapped: Tap?
    /// The chat on the screen. Its messages need no notification.
    var openChatSlug: String? {
        didSet {
            #if os(Android)
            AndroidPush.setOpenTag(openChatSlug.map { "chat:\($0)" } ?? "")
            #endif
        }
    }

    /// `nil` while nobody is signed in.
    @ObservationIgnored private var api: API?
    @ObservationIgnored private var registration = Registration.unknown

    private init() {}

    nonisolated static func chatSlug(of tag: String) -> String? {
        tag.hasPrefix("chat:") ? String(tag.dropFirst(5)) : nil
    }

    /// Call this each time that the app comes to the front. The user can change the permission in the system settings,
    /// and the system can change the token.
    func start(_ api: API) async {
        self.api = api
        permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        // The user can sign out in the meantime.
        guard self.api != nil else { return }
        switch permission {
        case .notDetermined, nil:
            break
        case .denied:
            await register(.none)
        default:
            #if os(Android)
            AndroidPush.start()
            #elseif os(iOS)
            UIApplication.shared.registerForRemoteNotifications()
            #endif
        }
    }

    /// Asks for the permission, unless the user has already answered.
    func ask() async {
        guard permission == .notDetermined, let api else { return }
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
        } catch {
            Log.error("Could not ask for notifications: \(error)")
        }
        await start(api)
    }

    func receive(token: String) async {
        await register(.token(token))
    }

    private func register(_ new: Registration) async {
        struct Device: Encodable {
            let token: String
            let service: String
        }
        guard let api, new != registration else { return }
        let previous = registration
        registration = new
        do {
            if case .token(let token) = new {
                _ = try await api.post("notifications/push-devices/", Device(token: token, service: Self.service))
            } else {
                _ = try await api.delete("notifications/push-devices/")
            }
        } catch {
            // The app tries again when it comes to the front.
            Log.error("Could not register for notifications: \(error)")
            if registration == new { registration = previous }
        }
    }

    private static var service: String {
        #if os(Android)
        "FCM"
        #elseif DEBUG
        // Apple gives a debug build a token for its test server.
        "APNS_SANDBOX"
        #else
        "APNS"
        #endif
    }

    /// Runs when the user signs out. The server stops when it deletes the key, but the phone can be offline.
    func stop() {
        api = nil
        registration = .unknown
        tapped = nil
        #if os(Android)
        AndroidPush.stop()
        #elseif os(iOS)
        UIApplication.shared.unregisterForRemoteNotifications()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        setBadge(0)
        #endif
    }

    func markRead(_ notificationID: String, _ api: API) {
        // The browser opens at the same time, and iOS then suspends the app.
        let time = BackgroundTime()
        Task {
            do {
                _ = try await api.post("notifications/mark-read/", ["arg": [notificationID]])
            } catch {
                Log.error("Could not mark the notification as read: \(error)")
            }
            time.end()
        }
    }

    /// The icon of an Android app counts its notifications by itself.
    func setBadge(_ count: Int) {
        #if os(iOS)
        UNUserNotificationCenter.current().setBadgeCount(count)
        #endif
    }

    /// Removes the notifications of messages that the user has read, here or on another device. `readTimes` has the
    /// time up to which each chat is read, by slug.
    func removeRead(_ readTimes: [String: Date]) {
        #if os(Android)
        AndroidPush.removeRead(readTimes.mapValues { $0.timeIntervalSince1970 * 1000 })
        #elseif os(iOS)
        Task {
            let center = UNUserNotificationCenter.current()
            let read = await center.deliveredNotifications().filter { notification in
                let info = notification.request.content.userInfo
                guard let slug = (info["tag"] as? String).flatMap(Self.chatSlug), let readAt = readTimes[slug],
                      let sentAt = info["timestamp"] as? Double
                else { return false }
                return sentAt <= readAt.timeIntervalSince1970 * 1000
            }
            center.removeDeliveredNotifications(withIdentifiers: read.map(\.request.identifier))
        }
        #endif
    }
}

#if os(iOS)
/// iOS calls these on the main thread, and crashes if the answer comes from another one. The `async` variants answer from
/// any thread.
final class PushDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = PushDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler present: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let slug = (notification.request.content.userInfo["tag"] as? String).flatMap(Push.chatSlug)
        let isOpen = MainActor.assumeIsolated { slug != nil && slug == Push.shared.openChatSlug }
        if isOpen { return present([]) }
        present(notification.request.content.interruptionLevel == .passive ? [.list] : [.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler finish: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        if let path = info["path"] as? String, let tag = info["tag"] as? String {
            MainActor.assumeIsolated { Push.shared.tapped = Push.Tap(path: path, tag: tag) }
        }
        finish()
    }
}
#endif
