import SwiftUI

/// A panel over the end of the messages, with what the user can choose while they type. The best match is first.
struct CompletionList<Item: Identifiable, Row: View>: View {
    /// For screen readers, and different for each list.
    let label: String
    let items: [Item]
    /// At the normal text size.
    let rowHeight: CGFloat
    /// The space before the line between two rows.
    let lineInset: CGFloat
    let choose: (Item) -> Void
    @ViewBuilder let row: (Item) -> Row
    #if os(Android)
    /// Only Android scales a font with a fixed size.
    @ScaledMetric private var textSize: CGFloat = 16
    #endif

    var body: some View {
        ZStack(alignment: .bottom) {
            if !items.isEmpty {
                fittingList
                    // For this and the ID, see "a view appears without its transition" in `learnings.md`.
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity.combined(with: .offset(y: 16)))
                    .id(label)
            }
        }
        .animation(.snappy(duration: 0.22), value: items.map(\.id))
    }

    private var height: CGFloat {
        #if os(Android)
        rowHeight * textSize / 16
        #else
        rowHeight
        #endif
    }

    private var fittingList: some View {
        #if os(Android)
        // For the reason, see "content runs over the screen edges and ignores its padding" in `learnings.md`.
        GeometryReader { space in
            list(maxHeight: space.size.height)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        #else
        list(maxHeight: .infinity)
        #endif
    }

    private func list(maxHeight: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        Button {
                            choose(item)
                        } label: {
                            line(item)
                        }
                        .buttonStyle(CompletionButtonStyle())
                    }
                }
                // Only the height of the list moves. Rows that move too would cross each other.
                .animation(nil, value: items.map(\.id))
            }
            #if !os(Android)
            .scrollBounceBehavior(.basedOnSize)
            #endif
            .onChange(of: items.first?.id) {
                if let best = items.first { proxy.scrollTo(best.id, anchor: .top) }
            }
        }
        // Half a row shows that there are more.
        .frame(maxHeight: min(height * min(CGFloat(items.count), 4.5), maxHeight))
        .floatingPanel()
        .padding(.horizontal, 12)
        #if !os(Android)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
        #endif
    }

    private func line(_ item: Item) -> some View {
        row(item)
            .padding(.horizontal, 14)
            .frame(height: height)
            .overlay(alignment: .bottom) {
                if item.id != items.last?.id {
                    Color.white.opacity(0.08)
                        .frame(height: 0.5)
                        .padding(.leading, lineInset)
                }
            }
            #if !os(Android)
            .contentShape(Rectangle())
            #endif
    }
}

private struct CompletionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.12 : 0))
    }
}

extension View {
    /// For what lies over the messages.
    @ViewBuilder func floatingPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 21)
        #if os(Android)
        background(Theme.panel).clipShape(shape)
        #else
        if #available(iOS 26, macOS 26, *) {
            // The tint keeps the colors of the messages behind the panel faint.
            clipShape(shape).glassEffect(.regular.tint(Theme.panel.opacity(0.7)), in: shape)
        } else {
            background(Theme.panel).clipShape(shape).shadow(color: .black.opacity(0.35), radius: 14, y: 4)
        }
        #endif
    }
}
