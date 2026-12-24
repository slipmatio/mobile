import Foundation
import Observation
import SkipFuse

/// A question of the artist to the listeners of a live event.
struct Poll: Decodable, Identifiable, Equatable {
    struct Option: Decodable, Identifiable, Equatable {
        let id: String
        let label: String
        let votes: Int?
    }

    let id: String
    let eventId: String
    let question: String
    let mode: String
    /// The artist shows it. A closed poll stays active until the artist hides it.
    let isActive: Bool
    let isClosed: Bool
    let options: [Option]
    let totalVotes: Int?

    var takesMany: Bool { mode == "multi" }

    /// The part of all votes, from 0 to 1.
    func share(of option: Option) -> Double {
        guard let votes = option.votes, let totalVotes, totalVotes > 0 else { return 0 }
        return Double(votes) / Double(totalVotes)
    }
}

/// The poll of the live event, and what the user does with it.
@MainActor @Observable final class PollStore {
    private struct Answer: Decodable {
        let poll: Poll
        let myVotes: [String]
    }

    private var poll: Poll?
    private(set) var ownVotes: Set<String> = []
    /// The options that the next vote takes.
    private(set) var selection: Set<String> = []
    private(set) var isVoting = false
    /// Shows only a pill with the question.
    var isSmall = false
    /// The closed poll that the user has removed.
    private var removedID: String?
    @ObservationIgnored private var eventID: String?
    /// Grows with each message about the poll. An answer that was on its way at that time has older numbers.
    @ObservationIgnored private(set) var revision = 0
    private let api: API

    init(api: API) {
        self.api = api
    }

    /// The poll on the page.
    var visible: Poll? {
        guard let poll, poll.isActive, poll.id != removedID else { return nil }
        return poll
    }

    /// The socket sends the numbers to everyone, but only those who have voted may see them.
    var showsResults: Bool { poll?.isClosed == true || !ownVotes.isEmpty }

    /// `nil` stops it.
    func follow(_ eventID: String?) {
        guard eventID != self.eventID else { return }
        self.eventID = eventID
        replace(nil)
    }

    /// `id` is the active poll of the event, if there is one. `revision` is from before the app asked for it.
    func load(_ id: String?, since revision: Int) async {
        guard let id else {
            if revision == self.revision { replace(nil) }
            return
        }
        do {
            try await show(API.decode(api.get("polls/\(id)/")), since: revision)
        } catch {
            Log.error("Could not load the poll: \(error)")
        }
    }

    func receive(_ poll: Poll) {
        // The artist can also close an old poll, which must not take the place of the one on the page.
        guard poll.eventId == eventID, poll.isActive || poll.id == self.poll?.id else { return }
        revision += 1
        replace(poll)
    }

    func toggle(_ option: Poll.Option) {
        if poll?.takesMany != true {
            selection = [option.id]
        } else if selection.contains(option.id) {
            selection.remove(option.id)
        } else {
            selection.insert(option.id)
        }
    }

    func vote() async throws {
        guard let poll, !selection.isEmpty, !isVoting else { return }
        isVoting = true
        defer { isVoting = false }
        let revision = revision
        do {
            try await show(API.decode(api.post("polls/\(poll.id)/vote/", ["arg": Array(selection)])), since: revision)
        } catch let error as APIError {
            // The user has voted on another device, or the artist has closed the poll.
            await load(poll.id, since: self.revision)
            throw error
        }
    }

    /// Only for a closed poll. An open one must stay where the user can find it.
    func remove() { removedID = poll?.id }

    private func show(_ answer: Answer, since revision: Int) {
        guard answer.poll.eventId == eventID else { return }
        let isNew = answer.poll.id != poll?.id
        let hadVoted = !ownVotes.isEmpty
        if revision == self.revision {
            replace(answer.poll)
        } else if isNew {
            return
        }
        ownVotes = Set(answer.myVotes)
        // The user has no more reason to cover the video.
        if isNew || !hadVoted, !ownVotes.isEmpty { isSmall = true }
    }

    private func replace(_ poll: Poll?) {
        if poll?.id != self.poll?.id {
            ownVotes = []
            selection = []
            isSmall = false
        }
        self.poll = poll
    }
}
