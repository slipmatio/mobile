import Foundation

/// One streaming event of an artist.
struct Event: Decodable, Identifiable, Equatable {
    struct Artist: Decodable, Equatable {
        let name: String
        let slug: String
        var photoUrl: String?

        var photo: URL? { URL(web: photoUrl) }
    }

    struct Interest: Decodable, Equatable {
        /// The answer of the user.
        var myStatus: RSVP?
        var goingCount: Int
    }

    struct Price: Decodable, Equatable {}

    let id: String
    let title: String
    let slug: String
    let status: String
    let visibility: String
    let isAdhoc: Bool?
    let scheduledTime: Date?
    let startTime: Date?
    let photoUrl: String?
    /// A path on the website.
    let absoluteUrl: String
    let tags: [String]
    let artist: Artist
    /// Only if listeners need a ticket.
    var ticketPrice: Price?
    var interest: Interest?
    // Only in the status of one event.
    /// The artist fixes a problem, and the show goes on after it.
    var technicalHold: Bool?
    var technicalHoldReason: String?
    /// Where the artist sends the listeners at the end. A path on the website, or empty.
    var redirectUrl: String?

    var photo: URL? { URL(web: photoUrl) }
    var page: URL { API.site.appending(path: absoluteUrl) }
    var stream: URL { API.streams.appending(path: "hls/2/\(artist.slug).m3u8") }
    var isWarmup: Bool { status == "warmup" }
    /// Listeners can join it.
    var isOnAir: Bool { isWarmup || isLive }
    var isLive: Bool { status == "live" }
    var isCancelled: Bool { status == "cancelled" }
    var isOver: Bool { isCancelled || status == "ended" || status == "archived" }
    /// The website sells the tickets, so listeners join those events there.
    var opensInApp: Bool { isOnAir && ticketPrice == nil }

    /// Lists of events show it. The live list of the API has the same rule.
    var isListed: Bool {
        visibility == "public" || visibility == "members" || isAdhoc == true && visibility == "unlisted"
    }
}

extension Event: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// What only the page of the event has.
struct EventInfo: Decodable {
    struct Show: Decodable {
        let name: String
        /// A path on the website.
        let absoluteUrl: String
    }

    let descriptionHtml: String
    let show: Show?
    let requestSession: RequestSession?
    /// `nil` while the event is upcoming.
    let status: String?
    let cancellationNote: String?
}

enum RSVP: String, Codable, CaseIterable {
    case going
    case maybe = "interested"
    case notGoing = "not_going"
}

extension Event {
    /// What else listeners want to know.
    var details: [String] {
        var details = ticketPrice == nil ? [] : ["Ticket required"]
        // The live list of the API does not have the count.
        if !isOnAir, let count = interest?.goingCount, count > 0 { details.append("\(count) going") }
        return details + tags
    }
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
        let minutes = Int((scheduledTime.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 1 { return "Starting soon" }
        return minutes < 60 ? "Starts in \(minutes) min" : dayAndTime(now)
    }

    /// `nil` if the event is more than a day away.
    func countdown(_ now: Date) -> String? {
        guard let left = scheduledTime?.timeIntervalSince(now), left < 86400 else { return nil }
        if left < 1 { return "Starting soon" }
        if left < 3600 { return "Starts in \(Duration.seconds(Int(left)).formatted(.time(pattern: .minuteSecond)))" }
        let minutes = Int(left / 60)
        return "Starts in \(minutes / 60) h \(minutes % 60) min"
    }

    func dayAndTime(_ now: Date) -> String {
        guard let scheduledTime else { return "" }
        let calendar = Calendar.current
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
