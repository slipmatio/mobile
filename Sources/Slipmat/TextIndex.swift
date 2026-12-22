import Foundation

/// Finds words in thousands of short texts, fast enough for each letter that the user types.
struct TextIndex: Sendable {
    /// All texts in one buffer, because one search through it is a hundred times faster than one search in each text.
    private var bytes: [UInt8] = []
    private var starts: [Int] = [0]
    /// Between the parts of a text, so that no word matches across them.
    private static let separator = UInt8(1)

    /// Adds a text of parts, such as a title and a credit. The parts must be folded.
    mutating func append(_ parts: String...) {
        for part in parts {
            bytes.append(contentsOf: part.utf8)
            bytes.append(Self.separator)
        }
        starts.append(bytes.count)
    }

    /// The numbers of the texts that contain all words of the query, best matches first: a part that starts with the
    /// query, then a word that does, then the rest. Equal matches keep their order.
    func search(_ query: String) -> [Int] {
        let words = query.split(separator: " ").map { Array($0.utf8) }.sorted { $0.count > $1.count }
        guard let rarest = words.first else { return [] }
        let phrase = Array(query.utf8)
        var ranked: [[Int]] = [[], [], [], []]
        bytes.withUnsafeBufferPointer { buffer in
            var number = 0
            var position = 0
            while let hit = Self.find(rarest, in: buffer, from: position, to: buffer.count) {
                number = text(at: hit, after: number)
                let end = starts[number + 1]
                if words.dropFirst().allSatisfy({ Self.find($0, in: buffer, from: starts[number], to: end) != nil }) {
                    ranked[rank(of: number, phrase, in: buffer)].append(number)
                }
                position = end
            }
        }
        return ranked.flatMap { $0 }
    }

    private func rank(of number: Int, _ phrase: [UInt8], in buffer: UnsafeBufferPointer<UInt8>) -> Int {
        let text = buffer[starts[number]..<starts[number + 1]]
        let startsPart = text.split(separator: Self.separator).contains { $0.starts(with: phrase) }
        if startsPart { return 0 }
        guard let hit = Self.find(phrase, in: buffer, from: text.startIndex, to: text.endIndex) else { return 3 }
        return buffer[hit - 1] == UInt8(ascii: " ") ? 1 : 2
    }

    /// The number of the text at a place in the buffer. `number` is a text before it.
    private func text(at place: Int, after number: Int) -> Int {
        var low = number
        var high = starts.count - 1
        while low + 1 < high {
            let middle = (low + high) / 2
            if starts[middle] <= place { low = middle } else { high = middle }
        }
        return low
    }

    private static func find(
        _ word: [UInt8], in buffer: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int
    ) -> Int? {
        guard start < end, let base = buffer.baseAddress, let hit = memmem(base + start, end - start, word, word.count)
        else { return nil }
        return UnsafeRawPointer(hit) - UnsafeRawPointer(base)
    }
}

extension String {
    /// Without accents, apostrophes and capital letters, for a search.
    var folded: String {
        if utf8.allSatisfy({ $0 < 128 && $0 != UInt8(ascii: "'") }) { return lowercased() }
        var text = ""
        for scalar in lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar {
            case "'", "’", "‘", "`", "´": continue
            case "ø": text += "o"
            case "æ": text += "ae"
            case "œ": text += "oe"
            case "ß": text += "ss"
            case "ł": text += "l"
            case "đ", "ð": text += "d"
            case "ı": text += "i"
            default:
                if scalar.properties.generalCategory != .nonspacingMark { text.unicodeScalars.append(scalar) }
            }
        }
        return text
    }

    /// Where a name or a title belongs in the alphabet: folded, without an article or signs before the first letter.
    var alphabetical: String {
        var text = folded[...]
        text = text.drop { !$0.isLetter && !$0.isNumber }
        for article in ["the ", "a ", "an "] where text.hasPrefix(article) && text.count > article.count + 1 {
            return String(text.dropFirst(article.count))
        }
        return text.isEmpty ? self : String(text)
    }
}
