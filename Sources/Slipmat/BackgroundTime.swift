#if os(iOS)
import UIKit
#endif

/// Keeps the app running for up to about 30 seconds after the user leaves it. Without this, iOS stops an upload after
/// some seconds.
@MainActor final class BackgroundTime {
    #if os(iOS)
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        // iOS ends the app if this time runs out and the handler does not end the task.
        id = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
    #else
    func end() {}
    #endif
}
