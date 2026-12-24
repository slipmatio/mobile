import SwiftUI

/// Records a voice with one large button, which then plays the recording.
struct RecorderView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var recorder: Recorder
    /// What to do if the user does not let the app use the microphone.
    let refusal: String

    var body: some View {
        VStack(spacing: 6) {
            RecorderTime(recorder: recorder)
            mainButton
            action
        }
        .padding(.top, 18)
        .padding(.bottom, 10)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact, trigger: isAtWork)
        .onDisappear { recorder.stop() }
        .onChange(of: scenePhase == .background) { if $1 { recorder.stop() } }
        .alert("Slipmat cannot use the microphone", isPresented: $recorder.isRefused) {
            #if !os(macOS)
            Button("Settings") {
                Task { await UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            }
            #endif
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(refusal)
        }
    }

    private var isRecording: Bool { recorder.state == .recording }
    private var isAtWork: Bool { recorder.state == .recording || recorder.state == .busy }

    private var mainButton: some View {
        Button {
            if recorder.isReady {
                recorder.togglePlayback()
            } else if isRecording {
                recorder.stop()
            } else {
                recorder.record()
            }
        } label: {
            ZStack {
                RecorderHalo(recorder: recorder)
                RecorderRing(recorder: recorder)
                ZStack {
                    if recorder.isReady {
                        Symbol(recorder.state == .playing ? "pause.fill" : "play.fill", size: 30)
                            .foregroundStyle(Theme.background)
                            .frame(width: 76, height: 76)
                            .background(Color.white)
                            .clipShape(Circle())
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                            .id("play")
                    } else {
                        RoundedRectangle(cornerRadius: isRecording ? 9 : 38)
                            .fill(Theme.danger)
                            .frame(width: isRecording ? 34 : 76, height: isRecording ? 34 : 76)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                            .id("record")
                    }
                }
                .frame(width: 76, height: 76)
                .opacity(recorder.state == .busy ? 0.6 : 1)
            }
            .frame(width: 156, height: 156)
            .animation(.spring(duration: 0.35, bounce: 0.2), value: recorder.state)
            .animation(.spring(duration: 0.35, bounce: 0.2), value: recorder.isReady)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private var label: String {
        switch recorder.state {
        case .recording: "Stop recording"
        case .playing: "Pause"
        case .idle, .busy: recorder.isReady ? "Play the recording" : "Record"
        }
    }

    private var action: some View {
        VStack(spacing: 2) {
            if let problem = recorder.problem {
                Text(problem)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.warning)
            }
            ZStack {
                if recorder.isReady {
                    Button {
                        recorder.record()
                    } label: {
                        HStack(spacing: 7) {
                            Symbol("arrow.clockwise", size: 14)
                            Text("Record again")
                                .font(.system(size: 16, weight: .medium))
                        }
                        .foregroundStyle(Theme.link)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity)
                    .id("again")
                } else {
                    Text(hint)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.preview)
                        .transition(.opacity)
                        .id("hint")
                }
            }
            .frame(minHeight: 44)
            .animation(.easeOut(duration: 0.2), value: recorder.isReady)
        }
        .multilineTextAlignment(.center)
    }

    private var hint: String {
        switch recorder.state {
        case .idle, .playing: "Tap to record" + (recorder.limit.map { ", up to \(Int($0 / 60)) minutes" } ?? "")
        case .busy: ""
        case .recording: LivePlayer.shared.isOn ? "Tap to stop. The event is muted until then." : "Tap to stop"
        }
    }
}

/// The time that is left, or the length of the recording.
struct RecorderTime: View {
    let recorder: Recorder

    var body: some View {
        let left = recorder.limit.map { Int(($0 - recorder.seconds).rounded(.up)) }
        let isEnding = recorder.state == .recording && left ?? .max <= 10
        let shown = left ?? Int(recorder.seconds)
        Text(isEnding ? "\(shown)" : text(shown))
            #if os(Android)
            .font(.system(size: 46, weight: .semibold))
            #else
            .font(.system(size: 46, weight: .semibold, design: .rounded).monospacedDigit())
            #endif
            .foregroundStyle(isEnding ? Theme.danger : .white)
            // A pulse in each of the last seconds.
            .scaleEffect(isEnding ? (shown % 2 == 0 ? 1.35 : 1.2) : 1)
            .animation(.spring(duration: 0.3, bounce: 0.3), value: isEnding ? shown : 0)
            .frame(height: 56)
    }

    private func text(_ shown: Int) -> String {
        var seconds = shown
        if recorder.isReady, let take = recorder.take {
            seconds = Int(recorder.seconds > 0 ? recorder.seconds : take.seconds.rounded())
        }
        return "\(seconds / 60):\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)"
    }
}

/// Fills up during the recording if it has a limit, and follows the playback.
struct RecorderRing: View {
    let recorder: Recorder

    var body: some View {
        let isReady = recorder.isReady
        let length = isReady ? recorder.take?.seconds : recorder.limit
        let part = length.map { recorder.seconds / $0 } ?? (recorder.state == .recording ? 1 : 0)
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.2), lineWidth: 5)
            Circle()
                .trim(from: 0, to: min(part, 1))
                .stroke(isReady ? Theme.accent : Theme.danger, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(part > 0 ? 1 : 0)
                .animation(.linear(duration: 0.1), value: part)
        }
        .frame(width: 94, height: 94)
    }
}

/// Grows with the voice.
struct RecorderHalo: View {
    let recorder: Recorder

    var body: some View {
        ZStack {
            ring(growth: 0.62, opacity: 0.16)
            ring(growth: 0.34, opacity: 0.26)
        }
        .animation(.easeOut(duration: 0.14), value: recorder.level)
    }

    private func ring(growth: Double, opacity: Double) -> some View {
        Circle()
            .fill(Theme.danger.opacity(opacity))
            .frame(width: 94, height: 94)
            .scaleEffect(1 + growth * recorder.level)
            .opacity(recorder.state == .recording ? 1 : 0)
    }
}
