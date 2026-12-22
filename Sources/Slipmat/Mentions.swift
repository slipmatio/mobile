import Foundation

/// The name that the user is typing after an @. The @ starts the text or comes after a space, so that an email address
/// is no mention.
struct TypedMention {
    let query: String
    /// From the @ to the end of the word, which can be after the caret.
    private let range: Range<String.Index>

    /// Carets are UTF-16 offsets, because the text fields of both systems count so.
    init?(in text: String, caret: Int) {
        guard caret <= text.utf16.count else { return nil }
        let caret = String.Index(utf16Offset: caret, in: text)
        guard let at = text[..<caret].lastIndex(where: { !$0.isNickCharacter }), text[at] == "@",
              at == text.startIndex || text[text.index(before: at)].isWhitespace
        else { return nil }
        query = String(text[text.index(after: at)..<caret])
        range = at..<(text[caret...].firstIndex { !$0.isNickCharacter } ?? text.endIndex)
    }

    /// Puts the mention in place of the typed name, and returns the caret for the next word.
    func complete(with nick: String, in text: inout String) -> Int {
        let caret = range.lowerBound.utf16Offset(in: text) + "@\(nick) ".utf16.count
        let hasSpace = range.upperBound < text.endIndex && text[range.upperBound].isWhitespace
        text.replaceSubrange(range, with: hasSpace ? "@\(nick)" : "@\(nick) ")
        return caret
    }
}

private extension Character {
    var isNickCharacter: Bool { self == "_" || isLetter || isNumber }
}

extension ChatSession {
    /// The other members of a channel whose names match, best first. Of those that match as well, the people who wrote
    /// last come first.
    func mentionMatches(_ query: String, in chat: Chat) -> [Profile] {
        let query = query.lowercased()
        let wrote = Dictionary(chat.messages.enumerated().map { ($1.pid, $0) }) { $1 }
        var matches: [(person: Profile, order: (Int, Int, String))] = []
        for pid in chat.room?.members ?? [] where pid != account.pid {
            guard let person = profiles[pid], let rank = person.mentionRank(query) else { continue }
            matches.append((person, (rank, -(wrote[pid] ?? -1), person.nick.lowercased())))
        }
        return matches.sorted { $0.order < $1.order }.prefix(20).map(\.person)
    }

    /// The mentions in the draft that Slipmat will link, as UTF-16 offsets.
    func mentionRanges(in chat: Chat) -> [Range<Int>] {
        guard !chat.isDirect, chat.draft.contains("@") else { return [] }
        let nicks = Set((chat.room?.members ?? []).compactMap { profiles[$0]?.nick })
        let text = chat.draft
        return text.matches(of: /@(\w+)/).compactMap { match in
            let start = match.range.lowerBound
            guard start == text.startIndex || text[text.index(before: start)].isWhitespace,
                  nicks.contains(String(match.1))
            else { return nil }
            return start.utf16Offset(in: text)..<match.range.upperBound.utf16Offset(in: text)
        }
    }
}

private extension Profile {
    /// How well a lowercase query matches, with 0 as the best, or `nil` if it does not.
    func mentionRank(_ query: String) -> Int? {
        let nick = nick.lowercased()
        if nick == query { return 0 }
        if nick.hasPrefix(query) { return 1 }
        if (name ?? "").lowercased().split(separator: " ").contains(where: { $0.hasPrefix(query) }) { return 2 }
        return nick.contains(query) ? 3 : nil
    }
}
