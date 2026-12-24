import SwiftUI

/// The audio file of a message: how far it is sent, then its player or only its download.
struct AudioCard: View {
    @Environment(ChatSession.self) private var chats
    let message: ChatMessage
    let audio: ChatMessage.Audio
    let chat: Chat
    let isOwn: Bool
    let width: CGFloat
    let stamp: Stamp?
    let isBelowText: Bool
    /// The live page never shows the player. Elsewhere, it hides while an event is in `LivePlayer`.
    let showsPlayer: Bool
    /// The part of the sound under the finger.
    @State private var dragged: Double?

    private static let buttonSize: CGFloat = 40
    private static let margin: CGFloat = 12
    private static let gap: CGFloat = 10

    var body: some View {
        // In a stack, because the row must stay one view when the content changes.
        VStack(alignment: .leading, spacing: 0) {
            if message.delivery != nil {
                upload
            } else if showsPlayer, LivePlayer.shared.event == nil {
                player
            } else {
                AttachmentCard(
                    symbol: "arrow.down.to.line", title: audio.originalFilename,
                    detail: isDownloading ? "Downloading…" : audio.size, isOwn: isOwn, width: width, stamp: stamp,
                    isBelowText: isBelowText
                ) {
                    AudioDownload.shared.start(audio)
                }
                .accessibilityLabel(Text(downloadLabel))
            }
            if let problem {
                Text(problem)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isOwn ? .white : Color(hex: 0xFF8392))
                    .padding(.horizontal, Self.margin)
                    .padding(.bottom, 10)
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private var problem: String? {
        if AudioPlayer.shared.state(of: message.id) == .failed { return "Could not play this file. Try again." }
        if let url = audio.url, AudioDownload.shared.failed.contains(url) { return "Could not download this file. Try again." }
        return nil
    }

    private var isDownloading: Bool { audio.url.map(AudioDownload.shared.loading.contains) ?? false }

    private var downloadLabel: String { "Download \(audio.originalFilename)" }

    // MARK: Player

    private var player: some View {
        let state = AudioPlayer.shared.state(of: message.id)
        let duration = max(audio.durationSeconds ?? 0, 1)
        let part = dragged ?? min(AudioPlayer.shared.position(of: message.id) / duration, 1)
        let barWidth = width - 2 * (Self.margin + Self.buttonSize + Self.gap)
        return line {
            roundButton(
                state == .playing ? "pause.fill" : "play.fill", label: state == .playing ? "Pause" : "Play",
                isBusy: state == .loading
            ) {
                AudioPlayer.shared.toggle(message)
            }
        } middle: {
            AudioBar(part: part, width: barWidth, isOwn: isOwn, showsThumb: true)
                .seekable { dragged = min(max($0, 0), 1) } onEnd: { isCancelled in
                    if let dragged, !isCancelled { AudioPlayer.shared.seek(message.id, to: dragged * duration) }
                    dragged = nil
                }
                #if !os(Android)
                .accessibilityElement()
                .accessibilityLabel("Position")
                .accessibilityValue(Text(Self.time(part * duration)))
                .accessibilityAdjustableAction { direction in
                    let step: Double = direction == .increment ? 10 : -10
                    AudioPlayer.shared.seek(message.id, to: min(max(part * duration + step, 0), duration))
                }
                #endif
            footer("\(Self.time(part * duration)) / \(Self.time(duration))")
        } trailing: {
            Button {
                AudioDownload.shared.start(audio)
            } label: {
                ZStack {
                    if isDownloading {
                        spinner
                    } else {
                        Symbol("arrow.down.to.line", size: 18)
                            .foregroundStyle(isOwn ? .white : Theme.link)
                    }
                }
                .frame(width: Self.buttonSize, height: Self.buttonSize)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(downloadLabel))
        }
    }

    // MARK: Upload

    private var upload: some View {
        let progress = chat.uploadProgress[message.id] ?? 0
        let isSending = message.delivery == .sending
        return line {
            if isSending {
                // Slipmat can post the message at any time after the last byte, so a cancel would do nothing then.
                roundButton("xmark", label: "Cancel sending", isBusy: progress >= 1) { chats.cancel(message, in: chat) }
            } else {
                roundButton("arrow.clockwise", label: "Try again", isBusy: false) { chats.deliver(message, in: chat) }
            }
        } middle: {
            if isSending {
                AudioBar(
                    part: progress, width: width - 2 * Self.margin - Self.buttonSize - Self.gap, isOwn: isOwn,
                    showsThumb: false)
                footer(progress < 1 ? "Uploading… \(Int(progress * 100))%" : "Processing…")
            } else {
                footer(audio.size)
                    .padding(.top, 2)
            }
        } trailing: {
            EmptyView()
        }
    }

    // MARK: Parts

    private func line(
        @ViewBuilder leading: () -> some View, @ViewBuilder middle: () -> some View,
        @ViewBuilder trailing: () -> some View
    ) -> some View {
        HStack(spacing: Self.gap) {
            leading()
            VStack(alignment: .leading, spacing: 0) {
                Text(audio.originalFilename)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                middle()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(EdgeInsets(top: isBelowText ? 5 : 10, leading: Self.margin, bottom: 9, trailing: Self.margin))
    }

    private func footer(_ text: String) -> some View {
        CardFooter(text: text, color: isOwn ? Theme.ownMuted : Theme.muted, stamp: stamp)
    }

    private func roundButton(
        _ symbol: String, label: String, isBusy: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                if isBusy {
                    spinner
                } else {
                    Symbol(symbol, size: 17)
                        .foregroundStyle(.white)
                        // The triangle looks off center.
                        .padding(.leading, symbol == "play.fill" ? 2 : 0)
                }
            }
            .frame(width: Self.buttonSize, height: Self.buttonSize)
            .background(isOwn ? Color.white.opacity(0.22) : Theme.accent)
            .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy && message.delivery != nil)
        .accessibilityLabel(Text(label))
    }

    private var spinner: some View {
        ProgressView()
            .tint(.white)
            #if os(Android)
            .scaleEffect(0.5)
            #endif
    }

    private static func time(_ seconds: Double) -> String {
        let seconds = Int(seconds)
        let minutes = seconds / 60
        return minutes < 60
            ? String(format: "%d:%02d", minutes, seconds % 60)
            : String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds % 60)
    }
}

/// A line that is filled up to `part`, from 0 to 1. It is much higher than it looks, for the finger.
struct AudioBar: View {
    let part: Double
    let width: CGFloat
    let isOwn: Bool
    let showsThumb: Bool
    private static let thumb: CGFloat = 13

    var body: some View {
        let filled = (width - (showsThumb ? Self.thumb : 0)) * part
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(isOwn ? 0.3 : 0.16))
                .frame(width: width, height: 4)
            Capsule()
                .fill(isOwn ? .white : Theme.accent)
                .frame(width: filled + (showsThumb ? Self.thumb / 2 : 0), height: 4)
            if showsThumb {
                Circle()
                    .fill(.white)
                    .frame(width: Self.thumb, height: Self.thumb)
                    .offset(x: filled)
            }
        }
        .frame(width: width, height: 30, alignment: .leading)
    }
}

/// The MP3 file that goes with the next message.
struct DraftAudio: View {
    /// `nil` while the file opens, which takes a while if it is only in the cloud.
    let audio: ChatMessage.Audio?
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if audio == nil {
                    ProgressView()
                        .tint(.white)
                        #if os(Android)
                        .scaleEffect(0.5)
                        #endif
                } else {
                    Symbol("music.note", size: 18)
                        .foregroundStyle(Theme.link)
                }
            }
            .frame(width: 40, height: 40)
            .background(Theme.accent.opacity(0.2))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 1) {
                Text(audio?.originalFilename ?? "Opening the file…")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                if let audio {
                    Text(audio.size)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if audio != nil {
                Button(action: remove) {
                    Symbol("xmark", size: 12)
                        .foregroundStyle(Theme.muted)
                        .frame(width: 40, height: 40)
                        #if !os(Android)
                        .contentShape(Rectangle())
                        #endif
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove the file")
            }
        }
        .padding(.leading, 8)
        .padding(.top, 8)
    }
}

private extension View {
    /// Reports taps and sideways drags, as a part of the width. The list still scrolls when the finger moves up or down.
    func seekable(
        onMove: @escaping (Double) -> Void, onEnd: @escaping (_ isCancelled: Bool) -> Void
    ) -> some View {
        #if os(Android)
        composeModifier { SeekModifier(onMove: onMove, onEnd: onEnd) }
        #else
        overlay { SeekArea(onMove: onMove, onEnd: onEnd) }
        #endif
    }
}

#if os(iOS)
/// A `DragGesture` in a list either stops the scroll or loses the drag to it, and to the swipe that goes back.
private struct SeekArea: UIViewRepresentable {
    let onMove: (Double) -> Void
    let onEnd: (_ isCancelled: Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.drag))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(
            UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.area = self
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var area: SeekArea

        init(_ area: SeekArea) {
            self.area = area
        }

        @objc func drag(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began, .changed: area.onMove(part(pan))
            case .ended: area.onEnd(false)
            case .cancelled, .failed: area.onEnd(true)
            default: break
            }
        }

        @objc func tap(_ tap: UITapGestureRecognizer) {
            area.onMove(part(tap))
            area.onEnd(false)
        }

        private func part(_ recognizer: UIGestureRecognizer) -> Double {
            guard let view = recognizer.view, view.bounds.width > 0 else { return 0 }
            return recognizer.location(in: view).x / view.bounds.width
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }

        /// The scroll of the list and the swipe that goes back wait until this drag is not a sideways one.
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIPanGestureRecognizer
        }
    }
}
#endif
