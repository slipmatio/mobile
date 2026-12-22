import SwiftUI

/// Shows the answer of the user to an event, and lets them change it.
struct RSVPButton: View {
    @Environment(EventStore.self) private var events
    let event: Event
    let font: Font
    /// Fills the width.
    var isWide = false
    var minWidth: CGFloat?
    /// For a list, where many bright buttons would hide the events.
    var isQuiet = false
    var minHeight: CGFloat = 36
    @ScaledMetric private var textScale: CGFloat = 1

    var body: some View {
        Menu {
            options
        } label: {
            HStack(spacing: 6) {
                if let answer {
                    Symbol(answer.symbol, size: 12 * symbolScale)
                }
                Text(answer?.shortLabel ?? "RSVP")
                    .font(font)
                    .lineLimit(1)
                Symbol("chevron.down", size: 10 * symbolScale)
                    .opacity(0.6)
            }
            .foregroundStyle(answer?.color ?? .white)
            .eventButton(
                isWide: isWide, minWidth: minWidth,
                color: answer.map { $0.color.opacity(0.2) } ?? (isQuiet ? Color.white.opacity(0.1) : Theme.accent),
                minHeight: minHeight)
        }
        .buttonStyle(.plain)
        #if os(Android)
        .composeModifier { MenuStyleModifier(hex: Theme.panelHex) }
        #endif
        .disabled(events.savingIDs.contains(event.id))
        .accessibilityLabel("RSVP for \(event.title)\(answer.map { ": \($0.label)" } ?? "")")
        .sensoryFeedback(.selection, trigger: answer)
    }

    private var symbolScale: CGFloat { min(textScale, Font.maxEventTextScale) }

    private var answer: RSVP? { event.interest?.myStatus }

    @ViewBuilder private var options: some View {
        #if os(Android)
        ForEach(RSVP.allCases, id: \.self) { option in
            Button {
                choose(option)
            } label: {
                HStack(spacing: 14) {
                    Symbol(option.symbol, size: 18)
                        .foregroundStyle(option.color)
                    Text(option.label)
                        .fontWeight(option == answer ? .semibold : .regular)
                        .foregroundStyle(option == answer ? option.color : .white)
                }
            }
        }
        #else
        Picker("RSVP", selection: Binding(get: { answer }, set: { choose($0) })) {
            ForEach(RSVP.allCases, id: \.self) { option in
                // In a circle, or "Going" has two checkmarks when it is chosen.
                Label(option.label, systemImage: "\(option.symbol).circle")
                    .tag(RSVP?.some(option))
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        #endif
        if answer != nil {
            Divider()
            Button("Clear answer") { choose(nil) }
        }
    }

    private func choose(_ rsvp: RSVP?) {
        guard rsvp != answer else { return }
        Task { await events.answer(event, rsvp) }
    }
}

private extension RSVP {
    var label: String {
        switch self {
        case .going: "Going"
        case .maybe: "Maybe"
        case .notGoing: "Can’t make it"
        }
    }

    /// For the button, which has little room.
    var shortLabel: String { self == .notGoing ? "Can’t go" : label }

    var symbol: String {
        switch self {
        case .going: "checkmark"
        case .maybe: "questionmark"
        case .notGoing: "xmark"
        }
    }

    var color: Color {
        switch self {
        case .going: Color(hex: 0x6FE3A5)
        case .maybe: Color(hex: 0xFFD07A)
        case .notGoing: Color(hex: 0xC3CEDD)
        }
    }
}
