import Foundation
import Observation
import SkipFuse

/// What Slipmat notifies the user about, on all their devices.
@MainActor @Observable final class NotificationSettings {
    enum Kind: String, CaseIterable {
        case directMessages, mentions, newEvents, eventsStarting, slipmatMessages, finishedRecordings

        var title: String {
            switch self {
            case .directMessages: "Direct messages"
            case .mentions: "Mentions"
            case .newEvents: "New events"
            case .eventsStarting: "Events starting"
            case .slipmatMessages: "Messages from Slipmat"
            case .finishedRecordings: "Finished recordings"
            }
        }
    }

    /// What the server has, by the raw value of `Kind`. The server leaves out a switch that is on.
    private var saved: [String: Bool]?
    /// The changes that are on their way to the server.
    private var wanted: [Kind: Bool] = [:]
    /// Why the settings did not load.
    private(set) var problem: String?

    private let api: API

    init(api: API) {
        self.api = api
    }

    var isLoaded: Bool { saved != nil }

    func isOn(_ kind: Kind) -> Bool { wanted[kind] ?? saved?[kind.rawValue] ?? true }

    func load() async {
        problem = nil
        do {
            saved = try await API.decode(api.get("notifications/preferences/"))
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    /// Takes a change from any device of the user.
    func receive(_ json: Data) throws {
        struct Update: Decodable {
            let settings: [String: Bool]
        }
        let update: Update = try API.decode(json)
        saved = update.settings
    }

    /// Shows the change at once, and takes it back if the server refuses it.
    func set(_ kind: Kind, _ isOn: Bool) async throws {
        let isSaving = wanted[kind] != nil
        wanted[kind] = isOn
        // The save that is running then also sends this value. Two at once could arrive in the wrong order.
        guard !isSaving else { return }
        defer { wanted[kind] = nil }
        var sent: Bool?
        while let value = wanted[kind], value != sent {
            _ = try await api.patch("notifications/preferences/", [kind.rawValue: value])
            // Not the whole answer, because it can be older than a change of another switch.
            saved?[kind.rawValue] = value
            sent = value
        }
    }
}
