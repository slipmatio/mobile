import Foundation
import Observation
import SkipFuse
import SwiftUI

/// The artist presses a button, and every listener gets this effect at the same moment of the music. It builds up, and
/// then it hits. The times and the colors are those of the website.
@MainActor @Observable final class Drop {
    /// In seconds, like all times here.
    static let buildUp = 2.4
    private static let length = 11.0
    private static let beat = 0.37
    /// Any four flashes in a row take more than a second, also if the screen shows the first of them a frame late.
    /// More than three flashes in one second can cause a seizure.
    private static let flashes: [(time: Double, strength: Double)] =
        [(0, 0.35), (0.7, 0.45), (1.25, 0.6), (1.7, 0.75), (2.05, 0.9)]
        + (0..<9).map { (time: buildUp + Double($0) * beat, strength: 1) }
    private static let colors = [0xFFFFFF, 0xDF0000, 0xE94D4D, 0xA9C4FF, 0x5F86F0]

    /// Grows with each hit.
    private(set) var hitCount = 0
    let canvas = DropCanvas()
    /// `false` while nobody can see it.
    @ObservationIgnored var isOn = false {
        didSet {
            guard !isOn, oldValue else { return }
            running?.cancel()
            canvas.stop()
        }
    }
    @ObservationIgnored var hasStrobe = true
    @ObservationIgnored var hasConfetti = true
    @ObservationIgnored private var startedAt = Date.distantPast
    @ObservationIgnored private var running: Task<Void, Error>?

    /// Starts the build-up.
    func play() {
        // The strobes of two drops together would flash too fast.
        guard isOn, startedAt.timeIntervalSinceNow < -Self.length else { return }
        startedAt = .now
        let flashes = hasStrobe ? Self.flashes : []
        canvas.play(buildUp: Self.buildUp, flashTimes: flashes.map(\.time), flashStrengths: flashes.map(\.strength))
        if hasConfetti { throwConfetti() }
        running = Task {
            let start = ContinuousClock.now
            func wait(until time: Double) async throws {
                try await Task.sleep(until: start + .seconds(time), clock: .continuous)
            }
            var time = 0.0
            while time < Self.buildUp - 0.12 {
                try await wait(until: time)
                let progress = time / Self.buildUp
                canvas.tap(strength: 0.15 + 0.5 * progress)
                time += 0.32 - 0.24 * progress
            }
            try await wait(until: Self.buildUp)
            hitCount += 1
            for tap in 0..<4 {
                try await wait(until: Self.buildUp + Double(tap) * 0.06)
                canvas.tap(strength: 1)
            }
            for beat in 1..<9 {
                try await wait(until: Self.buildUp + Double(beat) * Self.beat)
                canvas.tap(strength: 0.75)
            }
            try await wait(until: Self.length)
            canvas.stop()
        }
    }

    /// Two shots from both lower corners, and then a shower from above.
    private func throwConfetti() {
        #if os(Android)
        let count = Floaters.isSlowDevice ? 9 : 24
        #else
        let count = 36
        #endif
        for shot in [Self.buildUp, Self.buildUp + 2.1] {
            for burst in 0..<3 {
                let time = shot + Double(burst) * 0.3
                for _ in 0..<count {
                    let angle = Double.random(in: 34...88) * .pi / 180
                    let power = Double.random(in: 0.3...1.1)
                    let reach = (x: cos(angle) * power, y: sin(angle) * power)
                    let delay = time + .random(in: 0...0.05)
                    addPiece(x: 0, y: 1, reachX: reach.x, reachY: reach.y, delay: delay)
                    addPiece(x: 1, y: 1, reachX: -reach.x, reachY: reach.y, delay: delay)
                }
            }
        }
        for _ in 0..<count * 2 {
            addPiece(x: .random(in: 0...1), y: -0.03, reachX: 0, reachY: 0, delay: Self.buildUp + .random(in: 2.7...3.6))
        }
    }

    /// `x` and `y` are parts of the width and the height. The reach is a part of the longer side.
    private func addPiece(x: Double, y: Double, reachX: Double, reachY: Double, delay: Double) {
        canvas.add(
            color: Self.colors.randomElement()!, size: .random(in: 9...15), x: x, y: y, reachX: reachX, reachY: reachY,
            fall: .random(in: 0.13...0.25), sway: .random(in: 4...18), spin: .random(in: -3.5...3.5),
            flip: .random(in: 3...8), phase: .random(in: 0...(2 * .pi)), delay: delay, seconds: .random(in: 3.8...5))
    }
}

/// The light and the confetti of the drop, over the whole page.
struct DropOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.accessibilityDimFlashingLights) private var dimsFlashes
    #else
    private let dimsFlashes = false
    #endif
    let drop: Drop

    var body: some View {
        content
            #if !os(Android)
            // On Android, this modifier takes the touches, and a view without gestures does not.
            .allowsHitTesting(false)
            #endif
            .accessibilityHidden(true)
            .onChange(of: scenePhase == .active, initial: true) { drop.isOn = $1 }
            .onChange(of: reduceMotion, initial: true) { drop.hasConfetti = !$1 }
            .onChange(of: reduceMotion || dimsFlashes, initial: true) { drop.hasStrobe = !$1 }
            .onDisappear { drop.isOn = false }
    }

    private var content: some View {
        #if os(Android)
        ComposeView { DropComposer(canvas: drop.canvas) }
        #elseif os(iOS)
        DropSurface(canvas: drop.canvas)
        #else
        Color.clear
        #endif
    }
}

/// The word that slams onto the video when the drop hits.
struct DropTitle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let drop: Drop
    private static let farScale: CGFloat = 2.8
    @State private var scale = Self.farScale
    @State private var opacity = 0.0
    /// Android hides what is behind the word from screen readers, also while the word is transparent.
    @State private var isShown = false

    var body: some View {
        GeometryReader { space in
            let size = space.size.width * 0.25
            ZStack {
                if isShown {
                    word(size, Self.red).blur(radius: 26)
                    word(size, Self.red).blur(radius: 8)
                    word(size, .white)
                }
            }
            .frame(width: space.size.width, height: space.size.height)
            .scaleEffect(scale)
            .opacity(opacity)
        }
        #if !os(Android)
        .allowsHitTesting(false)
        #endif
        .accessibilityHidden(true)
        .onChange(of: drop.hitCount) {
            Task {
                isShown = true
                scale = Self.farScale
                // The word must be there before it can move.
                try? await Task.sleep(for: .milliseconds(50))
                if reduceMotion { await fade() } else { await slam() }
                try? await Task.sleep(for: .seconds(1))
                isShown = false
            }
        }
    }

    private static let red = Color(hex: 0xDF0000)

    private func word(_ size: CGFloat, _ color: Color) -> some View {
        Text("DROP")
            .font(.system(size: size, weight: .black))
            .foregroundStyle(color)
            .fixedSize()
    }

    private func slam() async {
        withAnimation(.easeOut(duration: 0.1)) { opacity = 1 }
        withAnimation(.spring(duration: 0.4, bounce: 0.45)) { scale = 1 }
        try? await Task.sleep(for: .seconds(0.5))
        withAnimation(.linear(duration: 2)) { scale = 1.08 }
        try? await Task.sleep(for: .seconds(1.9))
        withAnimation(.easeIn(duration: 0.8)) {
            scale = 1.35
            opacity = 0
        }
    }

    private func fade() async {
        scale = 1
        withAnimation(.easeOut(duration: 0.3)) { opacity = 1 }
        try? await Task.sleep(for: .seconds(2.4))
        withAnimation(.easeIn(duration: 0.8)) { opacity = 0 }
    }
}

#if os(iOS)
private struct DropSurface: UIViewRepresentable {
    let canvas: DropCanvas

    func makeUIView(context: Context) -> DropCanvas { canvas }
    func updateUIView(_ view: DropCanvas, context: Context) {}
}

/// Core Animation plays all of it, so a busy chat cannot change the speed of the flashes.
final class DropCanvas: UIView {
    private let glow = CAGradientLayer()
    private let strobe = CALayer()
    private let confetti = CALayer()
    private let impact = UIImpactFeedbackGenerator(style: .heavy)

    init() {
        super.init(frame: .zero)
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1.05, y: 1.05)
        let red = UIColor(Color(hex: 0xDF0000))
        glow.colors = [red.withAlphaComponent(0).cgColor, red.withAlphaComponent(0).cgColor, red.cgColor]
        glow.locations = [0, 0.35, 1]
        glow.opacity = 0
        strobe.backgroundColor = UIColor.white.cgColor
        strobe.opacity = 0
        for part in [glow, strobe, confetti] { layer.addSublayer(part) }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        for part in [glow, strobe, confetti] { part.frame = bounds }
    }

    func play(buildUp: Double, flashTimes: [Double], flashStrengths: [Double]) {
        impact.prepare()
        let charge = CAKeyframeAnimation(keyPath: "opacity")
        charge.duration = buildUp + 1.6
        charge.values = [0, 0.95, 0]
        charge.keyTimes = [0, NSNumber(value: buildUp / charge.duration), 1]
        charge.timingFunctions = [CAMediaTimingFunction(name: .easeIn), CAMediaTimingFunction(name: .easeOut)]
        glow.add(charge, forKey: nil)

        guard let last = flashTimes.last else { return }
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.calculationMode = .discrete
        flash.duration = last + 0.5
        flash.values = flashStrengths.flatMap { [$0, 0] }
        // One more than the values, because each value lasts from one time to the next.
        flash.keyTimes = (flashTimes.flatMap { [$0, $0 + 0.06] } + [flash.duration])
            .map { NSNumber(value: $0 / flash.duration) }
        strobe.add(flash, forKey: nil)
    }

    func add(
        color: Int, size: Double, x: Double, y: Double, reachX: Double, reachY: Double, fall: Double, sway: Double,
        spin: Double, flip: Double, phase: Double, delay: Double, seconds: Double
    ) {
        let piece = CALayer()
        piece.backgroundColor = UIColor(Color(hex: color)).cgColor
        piece.bounds = CGRect(x: 0, y: 0, width: size * 0.6, height: size)
        piece.position = CGPoint(x: bounds.width * x, y: bounds.height * y)
        piece.opacity = 0
        confetti.addSublayer(piece)

        let side = max(bounds.width, bounds.height)
        // Short steps at the start, where the piece is fast.
        let parts = (0...32).map { pow(Double($0) / 32, 1.6) }
        let move = CAKeyframeAnimation(keyPath: "transform")
        move.keyTimes = parts.map { NSNumber(value: $0) }
        move.values = parts.map { part in
            let age = part * seconds
            let shot = 1 - exp(-5 * age)
            let transform = CATransform3DMakeTranslation(
                side * reachX * shot + sway * sin(phase + 3 * age), side * (fall * age - reachY * shot), 0)
            return CATransform3DRotate(
                CATransform3DRotate(transform, phase + spin * age, 0, 0, 1), phase + flip * age, 1, 0, 0)
        }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.75, 1]
        let group = CAAnimationGroup()
        group.animations = [move, fade]
        group.beginTime = CACurrentMediaTime() + delay
        group.duration = seconds
        for animation in [move, fade] { animation.duration = seconds }
        piece.add(group, forKey: nil)
    }

    func stop() {
        glow.removeAllAnimations()
        strobe.removeAllAnimations()
        confetti.sublayers = nil
    }

    func tap(strength: Double) {
        impact.impactOccurred(intensity: strength)
    }
}
#elseif !os(Android)
final class DropCanvas {
    func play(buildUp: Double, flashTimes: [Double], flashStrengths: [Double]) {}
    func add(
        color: Int, size: Double, x: Double, y: Double, reachX: Double, reachY: Double, fall: Double, sway: Double,
        spin: Double, flip: Double, phase: Double, delay: Double, seconds: Double
    ) {}
    func stop() {}
    func tap(strength: Double) {}
}
#endif

#if SKIP
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import android.os.VibrationEffect
import android.os.Vibrator
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas

/// Draws all of it in one view, for the same reason as `FloaterCanvas`.
final class DropCanvas {
    // SKIP @nobridge
    let time: MutableState<Int64> = mutableStateOf(Int64(0))
    // SKIP @nobridge
    let isPlaying: MutableState<Bool> = mutableStateOf(false)
    private var start: Int64 = Int64(0)
    private var buildUp: Double = 1.0
    private var flashTimes: [Double] = []
    private var flashStrengths: [Double] = []
    private var pieces: [DropPiece] = []
    private let paint: Paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private let glow: Paint = Paint()

    init() {
        let red = android.graphics.Color.rgb(0xDF, 0, 0)
        let clear = android.graphics.Color.argb(0, 0xDF, 0, 0)
        // For a square from -1 to 1, which `draw` stretches over the page.
        glow.shader = RadialGradient(
            Float(0.0), Float(0.0), Float(1.1), intArrayOf(clear, clear, red),
            floatArrayOf(Float(0.0), Float(0.35), Float(1.0)), Shader.TileMode.CLAMP)
    }

    func play(buildUp: Double, flashTimes: [Double], flashStrengths: [Double]) {
        // The clock of `withFrameMillis`.
        start = System.nanoTime() / Int64(1_000_000)
        self.buildUp = buildUp
        self.flashTimes = flashTimes
        self.flashStrengths = flashStrengths
        pieces = []
        time.value = start
        isPlaying.value = true
    }

    func add(
        color: Int, size: Double, x: Double, y: Double, reachX: Double, reachY: Double, fall: Double, sway: Double,
        spin: Double, flip: Double, phase: Double, delay: Double, seconds: Double
    ) {
        pieces.append(
            DropPiece(
                color: color, size: size, x: x, y: y, reachX: reachX, reachY: reachY, fall: fall, sway: sway,
                spin: spin, flip: flip, phase: phase, delay: delay, seconds: seconds))
    }

    func stop() {
        isPlaying.value = false
        pieces = []
    }

    func tap(strength: Double) {
        let vibrator = ProcessInfo.processInfo.androidContext.getSystemService(Vibrator.self.java)
        vibrator?.vibrate(
            VibrationEffect.createOneShot(Int64(20.0 + 70.0 * strength), max(1, Int(255.0 * strength))))
    }

    // SKIP @nobridge
    func draw(canvas: android.graphics.Canvas, width: Double, height: Double, density: Double) {
        if !isPlaying.value { return }
        let now = Double(time.value - start) / 1000.0

        let rise = now / buildUp
        let light = now < buildUp ? rise * rise : 1.0 - (now - buildUp) / 1.6
        if light > 0.0 {
            glow.alpha = Int(242.0 * light)
            canvas.save()
            canvas.scale(Float(width / 2.0), Float(height / 2.0))
            canvas.translate(Float(1.0), Float(1.0))
            canvas.drawRect(Float(-1.0), Float(-1.0), Float(1.0), Float(1.0), glow)
            canvas.restore()
        }

        for index in 0..<flashTimes.count {
            let age = now - flashTimes[index]
            if age >= 0.0 && age < 0.06 {
                paint.color = android.graphics.Color.WHITE
                paint.alpha = Int(255.0 * flashStrengths[index])
                canvas.drawRect(Float(0.0), Float(0.0), Float(width), Float(height), paint)
            }
        }

        let side = max(width, height)
        for piece in pieces {
            let age = now - piece.delay
            if age < 0.0 || age >= piece.seconds { continue }
            let shot = 1.0 - kotlin.math.exp(-5.0 * age)
            let left = piece.x * width + side * piece.reachX * shot
                + piece.sway * density * kotlin.math.sin(piece.phase + 3.0 * age)
            let top = piece.y * height + side * (piece.fall * age - piece.reachY * shot)
            let rest = (1.0 - age / piece.seconds) / 0.25
            let halfHeight = piece.size * density / 2.0
            let halfWidth = halfHeight * 0.6
            canvas.save()
            canvas.translate(Float(left), Float(top))
            canvas.rotate(Float((piece.phase + piece.spin * age) * 57.3))
            canvas.scale(Float(1.0), Float(kotlin.math.cos(piece.phase + piece.flip * age)))
            paint.color = piece.color
            paint.alpha = Int(255.0 * min(1.0, rest))
            canvas.drawRect(Float(-halfWidth), Float(-halfHeight), Float(halfWidth), Float(halfHeight), paint)
            canvas.restore()
        }
    }
}

// SKIP @nobridge
struct DropPiece {
    let color: Int
    let size: Double
    let x: Double
    let y: Double
    let reachX: Double
    let reachY: Double
    let fall: Double
    let sway: Double
    let spin: Double
    let flip: Double
    let phase: Double
    let delay: Double
    let seconds: Double
}

struct DropComposer: ContentComposer {
    let canvas: DropCanvas

    @Composable func Compose(context: ComposeContext) {
        LaunchedEffect(canvas.isPlaying.value) {
            while canvas.isPlaying.value {
                withFrameMillis { canvas.time.value = $0 }
            }
        }
        Box(
            modifier: context.modifier.fillMaxSize().drawBehind {
                drawIntoCanvas {
                    canvas.draw(
                        canvas: $0.nativeCanvas, width: Double(size.width), height: Double(size.height),
                        density: Double(density))
                }
            }
        ) {}
    }
}
#endif
