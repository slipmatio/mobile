import Foundation

enum AppVersion {
    /// The version and the build number, such as "0.0.5 (1)".
    static var text: String {
        #if os(Android)
        AndroidDevice.appVersion()
        #else
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] ?? "") (\(info["CFBundleVersion"] ?? ""))"
        #endif
    }
}

/// What helps to find a bug that only some phones have.
enum Device {
    /// Such as "iOS 27.0.0".
    static var system: String {
        #if os(Android)
        AndroidDevice.system()
        #else
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "iOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        #endif
    }

    /// The name that Apple uses in its software, such as "iPhone17,2", because the system does not tell the usual one.
    static var model: String {
        #if os(Android)
        AndroidDevice.model()
        #else
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        #endif
    }

    static var language: String {
        #if os(Android)
        AndroidDevice.language()
        #else
        Locale.preferredLanguages.first ?? ""
        #endif
    }

    static var timeZone: String {
        #if os(Android)
        AndroidDevice.timeZone()
        #else
        TimeZone.current.identifier
        #endif
    }
}

#if SKIP
final class AndroidDevice {
    static func appVersion() -> String {
        let context = ProcessInfo.processInfo.androidContext
        let info = context.packageManager.getPackageInfo(context.packageName, 0)
        return "\(info.versionName ?? "") (\(info.longVersionCode))"
    }

    static func system() -> String { return "Android \(android.os.Build.VERSION.RELEASE)" }

    static func model() -> String { return "\(android.os.Build.MANUFACTURER) \(android.os.Build.MODEL)" }

    static func language() -> String { return java.util.Locale.getDefault().toLanguageTag() }

    static func timeZone() -> String { return java.util.TimeZone.getDefault().getID() }
}
#endif
