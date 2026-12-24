import Foundation

enum AppVersion {
    /// The version and the build number, such as "0.0.5 (1)".
    static var text: String {
        #if os(Android)
        AndroidVersion.text()
        #else
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] ?? "") (\(info["CFBundleVersion"] ?? ""))"
        #endif
    }
}

#if SKIP
final class AndroidVersion {
    static func text() -> String {
        let context = ProcessInfo.processInfo.androidContext
        let info = context.packageManager.getPackageInfo(context.packageName, 0)
        return "\(info.versionName ?? "") (\(info.longVersionCode))"
    }
}
#endif
