import Foundation

/// A piece of the HTML that Slipmat makes. It is always well-formed, and has only a few simple tags.
enum HTMLToken {
    case text(String)
    /// The tag with its attributes, such as `a href="https://slipmat.io"`.
    case open(_ name: String, _ tag: Substring)
    case close(_ name: String)

    static func tokens(of html: String) -> [HTMLToken] {
        var tokens: [HTMLToken] = []
        var rest = html[...]
        while !rest.isEmpty {
            let start = rest.firstIndex(of: "<") ?? rest.endIndex
            if start > rest.startIndex { tokens.append(.text(unescape(rest[..<start]))) }
            guard let end = rest[start...].firstIndex(of: ">") else { break }
            let tag = rest[rest.index(after: start)..<end]
            if tag.hasPrefix("/") {
                tokens.append(.close(String(tag.dropFirst())))
            } else {
                tokens.append(.open(String(tag.prefix { $0.isLetter || $0.isNumber }), tag))
            }
            rest = rest[rest.index(after: end)...]
        }
        return tokens
    }

    static func link(in tag: Substring) -> URL? {
        tag.firstMatch(of: /href="([^"]*)"/).flatMap { URL(web: unescape($0.1)) }
    }

    private static func unescape(_ text: Substring) -> String {
        guard text.contains("&") else { return String(text) }
        return String(text).replacing(/&(?:#x([0-9A-Fa-f]+)|#([0-9]+)|([a-z]+));/) { match in
            let named = ["lt": "<", "gt": ">", "quot": "\"", "apos": "'", "amp": "&"]
            let code = match.1.flatMap { UInt32($0, radix: 16) } ?? match.2.flatMap { UInt32($0) }
            return code.flatMap(Unicode.Scalar.init).map(String.init)
                ?? match.3.flatMap { named[String($0)] } ?? String(match.0)
        }
    }
}
