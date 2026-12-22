import SwiftUI

/// Colors for the parts that most programming languages share. The languages differ only in their comments and words.
enum CodeColors {
    private static let plain = Color(hex: 0xE6EDF3)
    private static let comment = Color(hex: 0x8B949E)
    private static let string = Color(hex: 0xA5D6FF)
    private static let number = Color(hex: 0x79C0FF)
    private static let keyword = Color(hex: 0xFF7B72)
    private static let function = Color(hex: 0xD2A8FF)

    private static let hashLanguages: Set = [
        "bash", "docker", "dockerfile", "elixir", "ini", "make", "perl", "py", "python", "r", "rb", "ruby", "sh",
        "shell", "toml", "yaml", "yml", "zsh",
    ]
    private static let dashLanguages: Set = ["elm", "haskell", "lua", "sql"]
    private static let plainLanguages: Set = ["", "markdown", "md", "plaintext", "text", "txt"]
    private static let keywords: Set = [
        "abstract", "and", "as", "async", "await", "bool", "break", "case", "catch", "char", "class", "const",
        "continue", "def", "default", "defer", "del", "do", "done", "double", "elif", "else", "end", "enum", "except",
        "export", "extends", "extension", "false", "fi", "final", "finally", "float", "fn", "for", "foreach", "from",
        "func", "function", "global", "go", "guard", "if", "impl", "implements", "import", "in", "int", "interface",
        "is", "lambda", "let", "local", "long", "loop", "match", "mod", "module", "mut", "namespace", "new", "nil",
        "none", "not", "null", "or", "override", "package", "pass", "private", "protected", "protocol", "pub",
        "public", "raise", "range", "require", "return", "self", "static", "struct", "super", "switch", "then", "this",
        "throw", "throws", "trait", "true", "try", "type", "typeof", "undefined", "unless", "until", "use", "using",
        "var", "void", "when", "where", "while", "with", "yield",
        "alter", "by", "create", "delete", "group", "having", "insert", "into", "join", "limit", "on", "order",
        "select", "set", "table", "update", "values",
    ]

    static func lines(of code: String, lang: String) -> [AttributedString] {
        var lines = [AttributedString()]
        func add(_ text: Substring, _ color: Color) {
            for (index, piece) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { lines.append(AttributedString()) }
                var part = AttributedString(String(piece))
                part.foregroundColor = color
                lines[lines.count - 1] += part
            }
        }
        let lang = lang.lowercased()
        guard !plainLanguages.contains(lang) else {
            add(code[...], plain)
            return lines
        }
        // Python writes `None` and `True`, and SQL is often in capitals.
        let ignoresCase = ["py", "python", "sql"].contains(lang)
        var rest = code.startIndex
        for match in code.matches(of: pattern(for: lang)) {
            add(code[rest..<match.range.lowerBound], plain)
            rest = match.range.upperBound
            let text = match.output.0
            if match.output.1 != nil {
                add(text, comment)
            } else if match.output.2 != nil {
                add(text, string)
            } else if match.output.3 != nil {
                add(text, number)
            } else if keywords.contains(ignoresCase ? text.lowercased() : String(text)) {
                add(text, keyword)
            } else {
                add(text, code[rest...].first == "(" ? function : plain)
            }
        }
        add(code[rest...], plain)
        return lines
    }

    /// Finds comments, texts, numbers and words.
    private static func pattern(for lang: String) -> Regex<(Substring, Substring?, Substring?, Substring?, Substring?)> {
        if hashLanguages.contains(lang) {
            return /(#.*)|("""[\s\S]*?"""|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|\b(\d[\w.]*)|([A-Za-z_]\w*)/
        }
        if dashLanguages.contains(lang) {
            return /(--.*)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|\b(\d[\w.]*)|([A-Za-z_]\w*)/
        }
        return /(\/\/.*|\/\*[\s\S]*?\*\/)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`[^`]*`)|\b(\d[\w.]*)|([A-Za-z_]\w*)/
    }
}
