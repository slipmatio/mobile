import Foundation

/// The content of a `MarkdownPost`.
struct Post: Decodable {
    /// The Markdown that the person wrote.
    let source: String
    /// Not empty if the post is only code.
    let code: String
    let lang: String
    let html: String
}

/// A part of a document, from top to bottom.
indirect enum PostBlock {
    case heading(level: Int, [TextRun])
    case paragraph([TextRun])
    case quote([PostBlock])
    /// `start` is the number of the first item, or `nil` for bullets.
    case list(start: Int?, items: [[PostBlock]])
    case code(String, lang: String?)
    /// The first row is the header.
    case table(rows: [[[TextRun]]])
    case line

    static func blocks(of html: String) -> [PostBlock] {
        var tokens = HTMLToken.tokens(of: html)[...]
        return blocks(of: Node.children(from: &tokens))
    }

    private indirect enum Node {
        case text(String)
        case element(name: String, tag: Substring, children: [Node])

        /// Reads to the end of the tag around the nodes.
        static func children(from tokens: inout ArraySlice<HTMLToken>) -> [Node] {
            var nodes: [Node] = []
            while let token = tokens.popFirst() {
                switch token {
                case .text(let text): nodes.append(.text(text))
                case .open(let name, let tag):
                    let isEmpty = name == "br" || name == "hr"
                    nodes.append(.element(name: name, tag: tag, children: isEmpty ? [] : children(from: &tokens)))
                case .close: return nodes
                }
            }
            return nodes
        }

        func descendants(_ names: Set<String>) -> [Node] {
            guard case .element(let name, _, let children) = self else { return [] }
            return names.contains(name) ? [self] : children.flatMap { $0.descendants(names) }
        }

        var children: [Node] {
            if case .element(_, _, let children) = self { children } else { [] }
        }
    }

    private static func blocks(of nodes: [Node]) -> [PostBlock] {
        var blocks: [PostBlock] = []
        // The items of a short list have text without a paragraph around it.
        var loose: [Node] = []
        func endLoose() {
            let runs = runs(of: loose)
            if !runs.isEmpty { blocks.append(.paragraph(runs)) }
            loose = []
        }
        for node in nodes {
            if let block = block(node) {
                endLoose()
                blocks.append(block)
            } else {
                loose.append(node)
            }
        }
        endLoose()
        return blocks
    }

    /// `nil` if the node is a part of a text.
    private static func block(_ node: Node) -> PostBlock? {
        guard case .element(let name, let tag, let children) = node else { return nil }
        switch name {
        case "p": return .paragraph(runs(of: children))
        case "h1", "h2", "h3", "h4", "h5", "h6": return .heading(level: Int(name.dropFirst())!, runs(of: children))
        case "hr": return .line
        case "blockquote": return .quote(blocks(of: children))
        case "ul", "ol":
            let start = tag.firstMatch(of: /start="(\d+)"/).flatMap { Int($0.1) } ?? 1
            return .list(
                start: name == "ol" ? start : nil,
                items: children.flatMap { $0.descendants(["li"]) }.map { blocks(of: $0.children) })
        case "pre":
            var lang: String?
            if case .element(_, let tag, _) = children.first {
                lang = tag.firstMatch(of: /language-([^"\s]+)/).map { String($0.1) }
            }
            let code = pieces(of: children, TextRun(text: "", isCode: true)).map(\.text).joined()
            return .code(code.trimmingCharacters(in: .newlines), lang: lang)
        case "table":
            return .table(rows: children.flatMap { $0.descendants(["tr"]) }.map { row in
                row.children.flatMap { $0.descendants(["th", "td"]) }.map { runs(of: $0.children) }
            })
        default: return nil
        }
    }

    /// The text of the nodes, without the space around it.
    private static func runs(of nodes: [Node]) -> [TextRun] {
        var runs = pieces(of: nodes, TextRun(text: ""))
        while let first = runs.first {
            runs[0].text = String(first.text.drop(while: \.isWhitespace))
            if !runs[0].text.isEmpty { break }
            runs.removeFirst()
        }
        while runs.last?.text.last?.isWhitespace == true || runs.last?.text.isEmpty == true {
            if runs[runs.count - 1].text.popLast() == nil { runs.removeLast() }
        }
        return runs
    }

    private static func pieces(of nodes: [Node], _ style: TextRun) -> [TextRun] {
        nodes.flatMap { node in
            var style = style
            switch node {
            case .text(let text):
                // A line break in the source is only a space in the document.
                style.text = style.isCode ? text : text.replacing("\n", with: " ")
                return [style]
            case .element("br", _, _):
                style.text = "\n"
                return [style]
            case .element(let name, let tag, let children):
                switch name {
                case "strong", "b": style.isBold = true
                case "em", "i": style.isItalic = true
                case "s", "del": style.isStruck = true
                case "code": style.isCode = true
                case "a": style.url = HTMLToken.link(in: tag)
                default: break
                }
                return pieces(of: children, style)
            }
        }
    }
}
