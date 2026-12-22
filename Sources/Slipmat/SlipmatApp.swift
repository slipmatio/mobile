import Foundation
import SkipFuse
import SwiftUI
#if os(iOS)
import UserNotifications
#endif

/// A logger for the Slipmat module.
let logger: Logger = Logger(subsystem: "io.slipmat.mobile", category: "Slipmat")

/// The shared top-level view for the app, loaded from the platform-specific App delegates below.
/* SKIP @bridge */public struct SlipmatRootView : View {
    /* SKIP @bridge */public init() {
    }

    public var body: some View {
        ContentView()
            .preferredColorScheme(.dark)
    }
}

/// Global application delegate functions.
///
/// These functions can update a shared observable object to communicate app state changes to interested views.
/* SKIP @bridge */public final class SlipmatAppDelegate : Sendable {
    /* SKIP @bridge */public static let shared = SlipmatAppDelegate()

    private init() {
    }

    /* SKIP @bridge */public func onInit() {
        logger.debug("onInit")
    }

    /* SKIP @bridge */public func onLaunch() {
        logger.debug("onLaunch")
        #if os(iOS)
        // Before the app has launched, or iOS drops the tap that started it.
        UNUserNotificationCenter.current().delegate = PushDelegate.shared
        #endif
    }

    /// Call this with each token that the system gives the app for push notifications.
    /* SKIP @bridge */public func onPushToken(_ token: String) {
        Task { await Push.shared.receive(token: token) }
    }

    /// Android calls this when the user taps a notification. For iOS, see `PushDelegate`.
    /* SKIP @bridge */public func onNotificationTap(path: String, tag: String) {
        Task { @MainActor in Push.shared.tapped = Push.Tap(path: path, tag: tag) }
    }

    /* SKIP @bridge */public func onResume() {
        logger.debug("onResume")
    }

    /* SKIP @bridge */public func onPause() {
        logger.debug("onPause")
    }

    /* SKIP @bridge */public func onStop() {
        logger.debug("onStop")
    }

    /* SKIP @bridge */public func onDestroy() {
        logger.debug("onDestroy")
    }

    /* SKIP @bridge */public func onLowMemory() {
        logger.debug("onLowMemory")
    }
}
