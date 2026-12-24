import SwiftUI

/// What happened in a live event, such as a new fan. An unknown notice, or one without its details, shows its text.
struct LiveNotice: View {
    let message: ChatMessage

    var body: some View {
        // In a stack, because this is a part of a list row.
        VStack(spacing: 0) {
            switch message.eventType {
            case "USER_JOIN":
                if let nick {
                    band(Color(hex: 0x10B981).opacity(0.18), Color(hex: 0xA7F3D0), strong(nick) + " joined the party") {
                        Symbol("party.popper.fill", size: 15).foregroundStyle(Color(hex: 0x34D399))
                    }
                } else {
                    plain
                }
            case "FIRST_EVENT_JOIN", "NEW_REGISTRATION_JOIN":
                if let nick {
                    band(
                        Color(hex: 0x10B981).opacity(0.3), Color(hex: 0xD1FAE5), strong(nick) + " is here — say hi!"
                    ) {
                        label(message.eventType == "FIRST_EVENT_JOIN" ? "First event" : "New member")
                    }
                } else {
                    plain
                }
            case "NEW_FAN":
                if let nick {
                    let count = context?.count.map { " · \($0) new this event" } ?? ""
                    band(
                        Color(hex: 0xEC4899).opacity(0.18), Color(hex: 0xFBCFE8),
                        strong(nick) + AttributedString(" became a fan\(count)")
                    ) {
                        Symbol("heart.fill", size: 15).foregroundStyle(Color(hex: 0xF472B6))
                    }
                } else {
                    plain
                }
            case "TIP_RECEIVED", "SUPPORT_RECEIVED", "DONATION_RECEIVED":
                if let donation = Donation(message) { DonationNotice(donation: donation) } else { plain }
            case "POLL_OPENED", "POLL_CLOSED":
                band(Theme.accent.opacity(0.32), .white, AttributedString(message.text) + votes) {
                    Symbol("chart.bar.fill", size: 15).foregroundStyle(Theme.link)
                }
            case "EVENT_REDIRECT_SET":
                line("arrow.right", .white, .white, size: 15)
            case "USER_KICKED":
                line("person.fill.xmark", Color(hex: 0xFB923C), Color(hex: 0xFDBA74))
            case "USER_BANNED":
                line("nosign", Color(hex: 0xFB923C), Color(hex: 0xFDBA74))
            case "USER_MUTED":
                line("mic.slash.fill", Color(hex: 0xFB923C), Color(hex: 0xFDBA74))
            case "USER_OPPED", "USER_DEOPPED":
                line("shield.fill", Color(hex: 0xA78BFA), Self.quiet)
            case "USER_UNMUTED":
                line("mic.fill", Self.quiet, Self.quiet)
            case "USER_UNBANNED":
                line("person.fill.checkmark", Self.quiet, Self.quiet)
            case "USER_LEAVE":
                line("rectangle.portrait.and.arrow.right", Self.quiet, Self.quiet)
            case "CHANNEL_UPDATED":
                line("pencil", Self.quiet, Self.quiet)
            default:
                plain
            }
        }
    }

    private static let quiet = Color(hex: 0xA1A1AA)

    private var context: ChatMessage.Details.Context? { message.details?.context }

    private var nick: String? { context?.nick }

    private var plain: some View { line("info.circle.fill", Self.quiet, Self.quiet) }

    /// The result of a closed poll. The most votes are bold.
    private var votes: AttributedString {
        let options = message.eventType == "POLL_CLOSED" ? context?.poll?.options ?? [] : []
        let most = options.compactMap(\.votes).max() ?? 0
        var result = AttributedString()
        for option in options {
            guard let votes = option.votes else { continue }
            let text = "\(option.label) \(votes)"
            result += result.characters.isEmpty ? "\n" : " · "
            result += votes == most && most > 0 ? strong(text) : AttributedString(text)
        }
        return result
    }

    private func strong(_ text: String) -> AttributedString {
        var text = AttributedString(text)
        text.font = .system(size: 15, weight: .bold)
        return text
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .heavy))
            .foregroundStyle(.black)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color(hex: 0x34D399))
            .clipShape(Capsule())
    }

    private func band(
        _ background: Color, _ color: Color, _ text: AttributedString, @ViewBuilder icon: () -> some View
    ) -> some View {
        HStack(spacing: 9) {
            icon()
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, LiveMessageRow.margin)
        .padding(.vertical, 7)
        .background(background)
        .padding(.vertical, 2)
    }

    private func line(_ symbol: String, _ symbolColor: Color, _ color: Color, size: CGFloat = 13) -> some View {
        HStack(spacing: 7) {
            Symbol(symbol, size: size - 1)
                .foregroundStyle(symbolColor)
                .accessibilityHidden(true)
            Text(message.text)
                .font(.system(size: size, weight: size > 13 ? .medium : .regular))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, LiveMessageRow.margin)
        .padding(.vertical, 4)
    }
}

/// Money from a listener, for the artist or for Slipmat.
struct Donation {
    let id: String
    let nick: String
    let verb: String
    let amount: String
    let message: String?
    let isBig: Bool
    /// The celebration must not start again when the user scrolls back to it.
    let isNew: Bool

    /// `nil` if the message lacks the details.
    init?(_ message: ChatMessage) {
        guard let context = message.details?.context, let nick = context.nick, let cents = context.amountCents,
              let currency = context.currency
        else { return nil }
        id = message.id
        self.nick = nick
        verb = switch message.eventType {
        case "TIP_RECEIVED": "tipped"
        case "SUPPORT_RECEIVED": "supported Slipmat with"
        default: "donated"
        }
        amount = Self.format(cents, currency)
        self.message = context.message.flatMap { $0.isEmpty ? nil : $0 }
        isBig = cents >= 10 * Self.minimum(currency)
        isNew = message.createdAt.timeIntervalSinceNow > -10
    }

    static func format(_ cents: Int, _ currency: String) -> String {
        (Decimal(cents) / 100).formatted(
            .currency(code: currency.uppercased()).precision(.fractionLength(cents % 100 == 0 ? 0 : 2)))
    }

    /// The smallest amount that Slipmat takes, which is about two euros in each currency.
    private static func minimum(_ currency: String) -> Int {
        switch currency.lowercased() {
        case "sek", "nok": 2500
        case "dkk": 1500
        case "pln": 1000
        default: 200
        }
    }
}

struct DonationNotice: View {
    let donation: Donation

    private static let red = Color(hex: 0xFF5A5A)

    var body: some View {
        VStack(spacing: donation.isBig ? 2 : 6) {
            if donation.isBig {
                Text(strong(donation.nick) + AttributedString(" \(donation.verb)"))
                Text(donation.amount)
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(Self.red)
            } else {
                Text(strong(donation.nick) + AttributedString(" \(donation.verb) ") + amount)
            }
            if let message = donation.message {
                Text("“\(message)”")
                    .font(.system(size: 15).italic())
                    .foregroundStyle(Color(hex: 0xD4D4D8))
            }
        }
        .font(.system(size: 17))
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 48)
        .padding(.vertical, donation.isBig ? 20 : 14)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Color.black.opacity(0.85)
                Confetti(seed: donation.id, count: donation.isBig ? 26 : 12, falls: donation.isNew)
            }
            .clipped()
        }
        .overlay(alignment: .top) { edge }
        .overlay(alignment: .bottom) { edge }
        .padding(.vertical, 6)
    }

    private var edge: some View { Color(hex: 0xDF0000).opacity(0.7).frame(height: 1.5) }

    private var amount: AttributedString {
        var amount = AttributedString(donation.amount)
        amount.font = .system(size: 21, weight: .heavy, design: .rounded)
        amount.foregroundColor = Self.red
        return amount
    }

    private func strong(_ text: String) -> AttributedString {
        var text = AttributedString(text)
        text.font = .system(size: 17, weight: .bold)
        return text
    }
}

/// Paper at both sides of a donation. The same seed gives the same places each time that the row comes back.
struct Confetti: View {
    struct Fleck {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
        let angle: Double
        let opacity: Double
        let delay: Double
        let isRed: Bool
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let flecks: [Fleck]
    private let falls: Bool
    @State private var hasLanded = false

    init(seed: String, count: Int, falls: Bool) {
        self.falls = falls
        let range: UInt64 = 2_147_483_647
        var state = max(1, seed.utf16.reduce(7) { ($0 * 31 + UInt64($1)) % range })
        func next() -> Double {
            state = state * 16_807 % range
            return Double(state) / Double(range)
        }
        flecks = (0..<count).map { index in
            // The text is in the middle.
            let edge = 0.02 + next() * 0.16
            return Fleck(
                x: index % 2 == 0 ? edge : 1 - edge, y: 0.06 + next() * 0.88, width: 3 + next() * 3,
                height: 5 + next() * 6, angle: next() * 360, opacity: 0.5 + next() * 0.5, delay: next() * 0.35,
                isRed: next() < 0.75)
        }
    }

    var body: some View {
        let isShown = hasLanded || !falls || reduceMotion
        GeometryReader { space in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(flecks.indices, id: \.self) { index in
                    let fleck = flecks[index]
                    Rectangle()
                        .fill(fleck.isRed ? Color(hex: 0xE94D4D) : .white)
                        .frame(width: fleck.width, height: fleck.height)
                        .rotationEffect(.degrees(isShown ? fleck.angle : fleck.angle - 200))
                        .opacity(isShown ? fleck.opacity : 0)
                        .offset(
                            x: fleck.x * space.size.width,
                            y: isShown ? fleck.y * (space.size.height - fleck.height) : -30)
                        .animation(.easeOut(duration: 1.2).delay(fleck.delay), value: hasLanded)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { hasLanded = true }
    }
}

/// Asks a person who plays with ElvisBot to pay for it. Slipmat sends it only to them.
struct AbuseNotice: View {
    @Environment(\.openURL) private var openURL
    let nick: String

    private static let orange = Color(hex: 0xFB923C)
    private static let currency = "eur"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(nick)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(hex: 0xFDBA74))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Symbol("eye.slash.fill", size: 12)
                Text("Only you can see this")
                    .font(.system(size: 12))
            }
            .foregroundStyle(Color(hex: 0xA1A1AA))
            .padding(.horizontal, LiveMessageRow.margin)
            .padding(.vertical, 8)
            .background(Self.orange.opacity(0.14))
            VStack(alignment: .leading, spacing: 6) {
                Text("That cost real money.")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                Text(
                    "Slipmat runs entirely on community donations, and every message to ElvisBot is paid for with them. Goofing around with ElvisBot is fine, as long as you pay for it yourself."
                )
                .font(.system(size: 15))
                .foregroundStyle(Color(hex: 0xD4D4D8))
                Text("Pay for ElvisBot")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xA1A1AA))
                    .padding(.top, 8)
                HStack(spacing: 8) {
                    ForEach([200, 1000, 2000], id: \.self) { cents in
                        Button {
                            openURL(Self.page(cents))
                        } label: {
                            HStack(spacing: 6) {
                                Symbol("heart.fill", size: 13)
                                Text(Donation.format(cents, Self.currency))
                                    .font(.system(size: 16, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Theme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, LiveMessageRow.margin)
            .padding(.top, 12)
            .padding(.bottom, 14)
        }
        .background(Color.black.opacity(0.85))
        .overlay(alignment: .top) { Self.orange.frame(height: 2) }
        .overlay(alignment: .bottom) { Self.orange.opacity(0.4).frame(height: 1) }
        .padding(.vertical, 6)
    }

    private static func page(_ cents: Int) -> URL {
        API.site.appending(path: "account/support/").appending(queryItems: [
            URLQueryItem(name: "amount", value: "\(cents)"),
            URLQueryItem(name: "message", value: "This round of ElvisBot is on me."),
        ])
    }
}
