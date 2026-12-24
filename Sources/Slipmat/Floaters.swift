import Foundation
import SwiftUI

/// The emojis that float up over the live page. The numbers are the same as on the website.
@MainActor final class Floaters {
    let canvas = FloaterCanvas()
    /// `false` while nobody can see them.
    var isOn = false
    /// When each of those that are on their way will be gone.
    private var ends: [Date] = []
    private static let steps = 24

    private static let maxCount = isSlowDevice ? 15 : 60

    static let isSlowDevice: Bool = {
        #if os(Android)
        let device = ProcessInfo.processInfo
        return device.processorCount <= 4 || device.physicalMemory <= 4 << 30
        #else
        return false
        #endif
    }()

    func add(_ glyphs: [String], isOwn: Bool = false) {
        guard isOn else { return }
        let now = Date.now
        ends.removeAll { $0 <= now }
        // If there are too many, a part of each kind.
        for glyph in glyphs.shuffled().prefix(max(0, min(20, Self.maxCount - ends.count))) {
            // Those of a `hype.tick` arrive together.
            let delay = isOwn ? 0 : Double.random(in: 0.01...0.8)
            let seconds = Double.random(in: 3.4...6.2)
            ends.append(now + delay + seconds)
            canvas.add(
                glyph, size: Double.random(in: 26...40), left: Double.random(in: 0.08...0.92), delay: delay,
                seconds: seconds, path: Self.path())
        }
    }

    /// How one emoji sways while it rises: the distance to the side, the scale, the angle in degrees and the opacity, for
    /// each step.
    private static func path() -> [Double] {
        let amplitude = Double.random(in: 12...46)
        let swings = Double.random(in: 1...2.4)
        let phase = Double.random(in: 0...(2 * .pi))
        let drift = Double.random(in: -36...36)
        let lean = Double.random(in: 4.9...14) * (Bool.random() ? 1 : -1)
        let endScale = Double.random(in: 0.85...1.15)
        func easeOut(_ part: Double) -> Double { 1 - pow(1 - part, 3) }
        return (0...steps).flatMap { step -> [Double] in
            let progress = Double(step) / Double(steps)
            let sway = min(1, progress / 0.18) * sin(phase + progress * swings * 2 * .pi)
            let scale = progress < 0.22
                ? 0.5 + 0.5 * easeOut(progress / 0.22) : 1 + (endScale - 1) * (progress - 0.22) / 0.78
            let opacity = progress < 0.12 ? easeOut(progress / 0.12) : min(1, (1 - progress) / 0.35)
            return [amplitude * sway + drift * progress, scale, sway * lean, opacity]
        }
    }
}

struct FloatersView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let floaters: Floaters

    var body: some View {
        content
            #if !os(Android)
            // On Android, this modifier takes the touches, and a view without gestures does not.
            .allowsHitTesting(false)
            #endif
            .accessibilityHidden(true)
            .onChange(of: !reduceMotion && scenePhase == .active, initial: true) { floaters.isOn = $1 }
            .onDisappear { floaters.isOn = false }
    }

    private var content: some View {
        #if os(Android)
        ComposeView { FloaterComposer(canvas: floaters.canvas) }
        #elseif os(iOS)
        FloaterSurface(canvas: floaters.canvas)
        #else
        Color.clear
        #endif
    }
}

#if os(iOS)
private struct FloaterSurface: UIViewRepresentable {
    let canvas: FloaterCanvas

    func makeUIView(context: Context) -> FloaterCanvas { canvas }
    func updateUIView(_ view: FloaterCanvas, context: Context) {}
}

/// Core Animation moves the emojis, so a busy chat does not slow them down.
final class FloaterCanvas: UIView {
    private var pictures: [String: CGImage] = [:]

    func add(_ glyph: String, size: Double, left: Double, delay: Double, seconds: Double, path: [Double]) {
        let floater = CALayer()
        floater.contents = picture(of: glyph)
        floater.bounds = CGRect(x: 0, y: 0, width: size * 1.25, height: size * 1.25)
        floater.position = CGPoint(x: bounds.width * left, y: bounds.height + size / 2)
        floater.opacity = 0
        layer.addSublayer(floater)

        let steps = stride(from: 0, to: path.count, by: 4)
        let rise = bounds.height + size
        let move = CAKeyframeAnimation(keyPath: "transform")
        move.values = steps.map { step in
            let progress = Double(step) / Double(path.count - 4)
            var transform = CATransform3DMakeTranslation(path[step], -rise * progress, 0)
            transform = CATransform3DRotate(transform, path[step + 2] * .pi / 180, 0, 0, 1)
            return CATransform3DScale(transform, path[step + 1], path[step + 1], 1)
        }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = steps.map { path[$0 + 3] }
        let group = CAAnimationGroup()
        group.animations = [move, fade]
        group.beginTime = CACurrentMediaTime() + delay
        group.duration = seconds
        for animation in [move, fade] { animation.duration = seconds }
        CATransaction.begin()
        CATransaction.setCompletionBlock { floater.removeFromSuperlayer() }
        floater.add(group, forKey: nil)
        CATransaction.commit()
    }

    private func picture(of glyph: String) -> CGImage? {
        if let picture = pictures[glyph] { return picture }
        // As large as the largest emoji.
        let side: CGFloat = 40 * 1.25
        let picture = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let text = NSAttributedString(string: glyph, attributes: [.font: UIFont.systemFont(ofSize: 40)])
            let size = text.size()
            text.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2))
        }.cgImage
        pictures[glyph] = picture
        return picture
    }
}
#elseif !os(Android)
final class FloaterCanvas {
    func add(_ glyph: String, size: Double, left: Double, delay: Double, seconds: Double, path: [Double]) {}
}
#endif

#if SKIP
import android.graphics.Paint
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

/// Draws all emojis in one view, because Compose is slow with many views that move.
final class FloaterCanvas {
    // SKIP @nobridge
    var floaters: [DrawnFloater] = []
    // SKIP @nobridge
    let time: MutableState<Int64> = mutableStateOf(Int64(0))
    // SKIP @nobridge
    let isMoving: MutableState<Bool> = mutableStateOf(false)
    private let paint: Paint = Paint(Paint.ANTI_ALIAS_FLAG)

    init() {
        paint.textAlign = Paint.Align.CENTER
    }

    func add(_ glyph: String, size: Double, left: Double, delay: Double, seconds: Double, path: [Double]) {
        // The clock of `withFrameMillis`.
        let now = System.nanoTime() / Int64(1_000_000)
        floaters.append(
            DrawnFloater(
                glyph: glyph, size: size, left: left, start: now + Int64(delay * 1000.0), length: seconds * 1000.0,
                path: path))
        isMoving.value = true
    }

    // SKIP @nobridge
    func removeOld() {
        let now = time.value
        floaters.removeAll { Double(now - $0.start) >= $0.length }
        if floaters.isEmpty { isMoving.value = false }
    }

    // SKIP @nobridge
    func draw(canvas: android.graphics.Canvas, width: Double, height: Double, density: Double) {
        let now = time.value
        for floater in floaters {
            let progress = Double(now - floater.start) / floater.length
            if progress < 0.0 || progress >= 1.0 { continue }
            let place = progress * Double(floater.path.count / 4 - 1)
            let step = Int(place)
            let part = place - Double(step)
            func value(_ index: Int) -> Double {
                let from = floater.path[step * 4 + index]
                return from + (floater.path[step * 4 + 4 + index] - from) * part
            }
            let size = floater.size * density
            let x = floater.left * width + value(0) * density
            let y = height + size - (height + size * 1.5) * progress
            canvas.save()
            canvas.translate(Float(x), Float(y))
            canvas.rotate(Float(value(2)))
            canvas.scale(Float(value(1)), Float(value(1)))
            paint.textSize = Float(size)
            paint.alpha = Int(value(3) * 255.0)
            canvas.drawText(floater.glyph, Float(0), Float(0), paint)
            canvas.restore()
        }
    }
}

// SKIP @nobridge
struct DrawnFloater {
    let glyph: String
    let size: Double
    let left: Double
    /// In milliseconds, like `length`.
    let start: Int64
    let length: Double
    let path: [Double]
}

struct FloaterComposer: ContentComposer {
    let canvas: FloaterCanvas

    @Composable func Compose(context: ComposeContext) {
        LaunchedEffect(canvas.isMoving.value) {
            while canvas.isMoving.value {
                withFrameMillis { canvas.time.value = $0 }
                canvas.removeOld()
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
