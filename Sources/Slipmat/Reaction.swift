import SwiftUI

/// The reactions that Slipmat knows. A person has at most one on each message.
enum Reaction: String, CaseIterable {
    case love, fire, laugh, cry
    case thumbsUp = "thumbs_up"
    case thumbsDown = "thumbs_down"
    case handsUp = "hands_up"

    var emoji: String {
        switch self {
        case .love: "❤️"
        case .fire: "🔥"
        case .laugh: "😂"
        case .cry: "😢"
        case .thumbsUp: "👍"
        case .thumbsDown: "👎"
        case .handsUp: "🙌"
        }
    }
}
