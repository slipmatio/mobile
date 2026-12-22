import Foundation

/// One streaming event of an artist.
struct Event: Decodable, Identifiable, Equatable {
    struct Artist: Decodable, Equatable {
        let name: String
        let slug: String
    }

    struct Interest: Decodable, Equatable {
        /// The answer of the user.
        var myStatus: RSVP?
    }

    let id: String
    let title: String
    let status: String
    let visibility: String
    let isAdhoc: Bool?
    let scheduledTime: Date?
    let startTime: Date?
    let photoUrl: String?
    /// A path on the website.
    let absoluteUrl: String
    let artist: Artist
    var interest: Interest?

    var photo: URL? { URL(web: photoUrl) }
    var page: URL { API.site.appending(path: absoluteUrl) }
    var isWarmup: Bool { status == "warmup" }
    /// Listeners can join it.
    var isOnAir: Bool { isWarmup || status == "live" }

    /// Lists of events show it. The live list of the API has the same rule.
    var isListed: Bool {
        visibility == "public" || visibility == "members" || isAdhoc == true && visibility == "unlisted"
    }
}

enum RSVP: String, Codable, CaseIterable {
    case going
    case maybe = "interested"
    case notGoing = "not_going"
}

/// Times in words.
extension Event {
    /// How long the event has been on air. In warmup, when it starts.
    func airTime(at now: Date) -> String? {
        // Short, because it is beside a wide badge.
        if isWarmup { return scheduledTime.map { "Live \(Self.clock($0))" } }
        guard let startTime else { return nil }
        let minutes = Int(now.timeIntervalSince(startTime) / 60)
        if minutes < 1 { return "Just started" }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    func startsAt(_ now: Date) -> String {
        guard let scheduledTime else { return "" }
        let calendar = Calendar.current
        let minutes = Int((scheduledTime.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 1 { return "Starting soon" }
        if minutes < 60 { return "Starts in \(minutes) min" }
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: scheduledTime)).day ?? 0
        let day = switch days {
        case 0: "Today"
        case 1: "Tomorrow"
        case ..<7: scheduledTime.formatted(.dateTime.weekday(.wide))
        default: scheduledTime.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
        return "\(day), \(Self.clock(scheduledTime))"
    }

    private static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
