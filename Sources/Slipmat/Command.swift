import Foundation

/// What a user can type after a slash in the composer. The list of commands has this order.
enum Command: String, CaseIterable, Identifiable {
    case me, msg, whois, users, join, upload, undo, ignore, unignore
    case topic, kick, ban, unban, mute, unmute, op, deop
    case part, bug, feedback, help

    var id: String { rawValue }

    /// What comes after the name. Square brackets mark what the user can leave out.
    var parameters: [String] {
        switch self {
        case .me: ["action"]
        case .msg: ["@name", "[message]"]
        case .whois, .ignore, .unignore, .unban, .unmute, .op, .deop: ["@name"]
        case .join: ["#channel"]
        case .topic: ["topic"]
        case .kick, .mute: ["@name", "[reason]"]
        case .ban: ["@name", "[minutes]", "[reason]"]
        case .part: ["[reason]"]
        case .bug, .feedback: ["[text]"]
        case .users, .upload, .undo, .help: []
        }
    }

    var summary: String {
        switch self {
        case .me: "Say what you are doing"
        case .msg: "Write to a person directly"
        case .whois: "Show the profile of a person"
        case .users: "Show who is here"
        case .join: "Join a channel"
        case .upload: "Add photos to your message"
        case .undo: "Delete your last message"
        case .ignore: "Hide a person's messages, only for you"
        case .unignore: "Show a person's messages again"
        case .topic: "Change the topic of the channel"
        case .kick: "Remove a person from the channel"
        case .ban: "Remove a person and keep them out"
        case .unban: "Let a banned person come back"
        case .mute: "Silence a person, for everyone"
        case .unmute: "Let a muted person write again"
        case .op: "Make a person an admin"
        case .deop: "Take the admin rights from a person"
        case .part: "Leave the channel"
        case .bug: "Report a bug in Slipmat"
        case .feedback: "Tell us what you think of Slipmat"
        case .help: "Show all commands"
        }
    }

    var usage: String { (["/\(rawValue)"] + parameters).joined(separator: " ") }

    var isForAdmins: Bool {
        switch self {
        case .topic, .kick, .ban, .unban, .mute, .unmute, .op, .deop: true
        default: false
        }
    }

    private var needsChannel: Bool { isForAdmins || self == .users || self == .part }

    fileprivate var namesPerson: Bool { parameters.first == "@name" }

    fileprivate func takes(_ count: Int) -> Bool {
        let isText = parameters.last.map { !["@name", "#channel"].contains($0) } ?? false
        return count >= parameters.filter { !$0.hasPrefix("[") }.count && (isText || count <= parameters.count)
    }

    /// The text for the draft when the user chooses the command.
    var draft: String { parameters.isEmpty ? "/\(rawValue)" : "/\(rawValue) " }

    @MainActor static func available(in chat: Chat, isAdmin: Bool) -> [Command] {
        allCases.filter { (isAdmin || !$0.isForAdmins) && !(chat.isDirect && $0.needsChannel) }
    }
}

/// The command at the start of a draft.
struct TypedCommand {
    let name: String
    /// What the user typed after the name.
    let arguments: String
    /// The length of the slash and the name in UTF-16, as in `ComposerField`.
    let length: Int

    init?(in text: String) {
        guard text.hasPrefix("/") else { return nil }
        // Android's keyboard corrects "/whois" to this. Turning the correction off while the user types loses letters.
        let corrected = text.prefix("/who is".count)
        let isCorrected = corrected.lowercased() == "/who is" && text[corrected.endIndex...].first?.isWhitespace != false
        let word = isCorrected ? corrected : text.prefix { !$0.isWhitespace }
        name = isCorrected ? Command.whois.rawValue : word.dropFirst().lowercased()
        arguments = text[word.endIndex...].trimmingCharacters(in: .whitespacesAndNewlines)
        length = word.utf16.count
    }

    var command: Command? { Command(rawValue: name) }
}

/// What the app shows after a command.
enum CommandResult {
    case done(String?)
    case open(ChatScreen)
    case help
    case choosePhotos
    case confirmDeletion(ChatMessage)
    case write(Report)
}

extension ChatSession {
    func isAdmin(of chat: Chat) -> Bool {
        chat.room?.ops?.contains(account.pid) == true
    }

    /// The commands to choose from while the user types one. When only the arguments are missing, this is that command.
    func commandMatches(in chat: Chat, caret: Int) -> [Command] {
        guard !chat.hasDraftFiles, caret > 0, let typed = TypedCommand(in: chat.draft), typed.arguments.isEmpty
        else { return [] }
        let commands = Command.available(in: chat, isAdmin: isAdmin(of: chat))
        if caret > typed.length { return commands.filter { $0 == typed.command } }
        let query = String(decoding: Array(chat.draft.utf16)[1..<caret], as: UTF16.self).lowercased()
        return commands.filter { $0.rawValue == query } + commands.filter { $0.rawValue != query && $0.rawValue.hasPrefix(query) }
    }

    /// Throws if the command is wrong, or if Slipmat refuses it.
    func run(_ typed: TypedCommand, in chat: Chat, replyingTo quote: ChatMessage.Quote?) async throws -> CommandResult {
        guard let command = typed.command else {
            throw Failure(errorDescription: "There is no /\(typed.name) command. Type / to see them all.")
        }
        let usage = Failure(errorDescription: "Usage: \(command.usage)")
        guard command.takes(typed.arguments.split(whereSeparator: \.isWhitespace).count) else { throw usage }

        var arguments = typed.arguments
        var nick = ""
        var rest = ""
        if command.namesPerson {
            let word = arguments.prefix { !$0.isWhitespace }
            nick = String(word.first == "@" ? word.dropFirst() : word)
            guard !nick.isEmpty else { throw usage }
            nick = knownPerson(named: nick)?.nick ?? nick
            rest = arguments[word.endIndex...].trimmingCharacters(in: .whitespacesAndNewlines)
            arguments = rest.isEmpty ? nick : "\(nick) \(rest)"
        }

        switch command {
        case .me:
            try send("/me \(arguments)", photos: [], replyingTo: quote, to: chat)
            return .done(nil)
        case .help:
            return .help
        case .bug, .feedback:
            return .write(Report(kind: command == .bug ? .bug : .feedback, text: arguments, chatSlug: chat.slug))
        case .users:
            return .open(chat.infoScreen)
        case .upload:
            return .choosePhotos
        case .whois:
            return try await .open(.profile(pid: pid(of: nick, in: chat)))
        case .msg:
            let direct = try await startDirectChat(with: pid(of: nick, in: chat))
            if !rest.isEmpty { try send(rest, photos: [], to: direct) }
            return .open(.chat(direct))
        case .join:
            return try await .open(.chat(join(arguments)))
        case .undo:
            guard let last = chat.messages.last(where: { $0.pid == account.pid && !$0.isSystem && $0.delivery == nil })
            else { throw Failure(errorDescription: "You have no message to delete here.") }
            return .confirmDeletion(last)
        case .ignore:
            try await ignore(pid(of: nick, in: chat))
            return .done("You no longer see messages from \(nick).")
        case .unignore:
            try await unignore(pid(of: nick, in: chat))
            return .done("You see messages from \(nick) again.")
        case .topic, .kick, .ban, .unban, .mute, .unmute, .op, .deop, .part:
            return try await .done(ask(command, arguments, in: chat).message)
        }
    }

    /// Slipmat wants the exact name, but a phone likes to start a word with a capital letter.
    private func knownPerson(named nick: String) -> Profile? {
        profiles.values.first { $0.nick == nick } ?? profiles.values.first { $0.nick.lowercased() == nick.lowercased() }
    }

    private func pid(of nick: String, in chat: Chat) async throws -> String {
        if let person = knownPerson(named: nick) { return person.pid }
        let answer = try await ask(.whois, nick, in: chat)
        guard let pid = answer.details?.pid else { throw Failure(errorDescription: answer.message) }
        return pid
    }
}
