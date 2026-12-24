import Foundation

/// A person as the API sends them.
struct Profile: Decodable, Identifiable, Equatable {
    let pid: String
    let nick: String
    /// The real name, if the person shows it to the user.
    var name: String?
    let photoUrl: String?
    var lastSeen: String?
    var dateJoined: Date?
    var country: String?
    var cityLabel: String?
    var timezone: String?
    var isSupporter: Bool?
    var isCommunityMember: Bool?

    /// ElvisBot has a profile but no account, so nobody can write to it, befriend it or block it.
    static let botPID = "elvisbot"

    var id: String { pid }
    var title: String { [name ?? "", nick].first { !$0.isEmpty }! }
    var photo: URL? { photoUrl.flatMap { URL(string: $0) } }
    var place: String? { [cityLabel, country].compactMap { $0 }.first { !$0.isEmpty } }

    /// The time of day where the person is, or `nil` if it is the same as here.
    func localTime(at now: Date) -> String? {
        guard let zone = timezone.flatMap({ TimeZone(identifier: $0) }) else { return nil }
        let seconds = zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)
        guard seconds != 0 else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        let hours = Double(abs(seconds)) / 3600
        let distance = "\(hours.formatted()) \(hours == 1 ? "hour" : "hours")"
        return "\(now.formatted(style)), \(distance) \(seconds < 0 ? "behind" : "ahead of") you"
    }
}

/// How the user and another person stand to each other.
enum Friendship: String, Decodable {
    case notFriends = "not_friend"
    case friend
    case requestSent = "pending_sent"
    case requestReceived = "pending_received"
    /// The other person declined the user. Slipmat then takes no new request.
    case declined = "rejected_sent"
    /// The user declined the other person, and can still accept.
    case declinedByUser = "rejected_received"
    case blocked
    case own = "self"
}

struct Friend: Decodable, Identifiable {
    let pid: String
    let username: String
    let photoUrl: String?

    var id: String { pid }
}

struct ProfilePage: Decodable {
    let profile: Profile
    var friendshipStatus: Friendship
    var commonFriendCount: Int
    /// The first few of them.
    var commonFriendsPreview: [Friend]
}

/// What a person shows in the Slipmat Community, for its members only.
struct CommunityPage: Decodable {
    struct Member: Decodable {
        let birthday: String?
        let links: [String]?
    }

    struct Photo: Decodable, Identifiable {
        let id: String
        let url: String
        let thumbnailUrl: String
    }

    struct Channel: Decodable {
        let slug: String
    }

    // A person whom the user has blocked has none of these.
    let member: Member?
    let profilePhotoId: String?
    let photos: [Photo]?
    /// The public channels that the person joined last.
    let channels: [Channel]?

    var links: [URL] { (member?.links ?? []).compactMap { URL(web: $0) } }

    /// The birthday and the age, such as "5 March 1991 (35)".
    func birthday(at now: Date) -> String? {
        guard let parts = member?.birthday?.split(separator: "-").compactMap({ Int($0) }), parts.count == 3 else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let age = calendar.dateComponents([.year], from: date, to: now).year
        else { return nil }
        return "\(date.formatted(date: .long, time: .omitted)) (\(age))"
    }
}
