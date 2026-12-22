import SkipFuse

/// Never pass keys or tokens: iOS hides interpolated text in its logs, and this makes all of it readable.
enum Log {
    static func info(_ message: String) {
        #if canImport(os)
        logger.notice("\(message, privacy: .public)")
        #else
        logger.notice(message)
        #endif
    }

    static func error(_ message: String) {
        #if canImport(os)
        logger.error("\(message, privacy: .public)")
        #else
        logger.error(message)
        #endif
    }
}
