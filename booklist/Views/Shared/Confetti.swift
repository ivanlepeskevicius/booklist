import SwiftUI

/// When emptying the Inbox earns confetti.
enum InboxZero {
    /// The Inbox count while it's on screen, nil elsewhere. Only the step from "something left" to
    /// "nothing left" celebrates — not launching into, or navigating to, an already-empty Inbox.
    static func shouldCelebrate(from previous: Int?, to current: Int?) -> Bool {
        guard let previous, let current else { return false }
        return previous > 0 && current == 0
    }
}

/// A short burst of confetti from both bottom corners, like two party poppers. Plays each time
/// `trigger` changes; draws nothing the rest of the time. Never takes clicks.
struct ConfettiView: View {
    let trigger: Int

    @State private var startDate: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let duration: TimeInterval = 3.5
    private static let particles = Particle.makeBurst(count: 140)

    var body: some View {
        Group {
            if let startDate {
                TimelineView(.animation) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(startDate)
                    Canvas { context, size in
                        for particle in Self.particles {
                            draw(particle, at: elapsed, in: size, context: &context)
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) {
            guard !reduceMotion else { return }
            let start = Date()
            startDate = start
            Task {
                try? await Task.sleep(for: .seconds(Self.duration))
                // A newer burst may have started meanwhile; leave that one running.
                if startDate == start { startDate = nil }
            }
        }
    }

    private func draw(_ p: Particle, at t: TimeInterval, in size: CGSize, context: inout GraphicsContext) {
        guard let position = p.position(at: t - p.delay, in: size) else { return }

        var piece = context
        // Fade out over the last moments, wherever the flakes are.
        piece.opacity = min(1, max(0, (Self.duration - t) / 0.8))
        piece.translateBy(x: position.x, y: position.y)
        piece.rotate(by: .radians(p.spin * t))
        // Squashing one axis back and forth looks like a flake flipping as it falls.
        piece.scaleBy(x: cos(p.flipRate * t), y: 1)
        let rect = CGRect(x: -p.size.width / 2, y: -p.size.height / 2, width: p.size.width, height: p.size.height)
        let shape = p.isRound ? Path(ellipseIn: rect) : Path(rect)
        piece.fill(shape, with: .color(p.color))
    }
}

/// One flake, fixed at creation so every burst looks the same (and the view stays cheap).
struct Particle {
    let fromLeft: Bool
    let velocity: CGVector
    let delay: TimeInterval
    let size: CGSize
    let color: Color
    let isRound: Bool
    let spin: Double
    let flipRate: Double
    let swayRate: Double
    /// Points per second once it's drifting down.
    let fallSpeed: Double

    static let gravity = 1100.0

    /// Launch speeds are tuned for a 900 pt tall window and scaled to the real one, so the
    /// highest flakes peak just under the top of any window (peak height grows with speed²).
    func launchVelocity(in size: CGSize) -> CGVector {
        let scale = (max(size.height, 1) / 900).squareRoot()
        return CGVector(dx: velocity.dx * scale, dy: velocity.dy * scale)
    }

    func apexTime(in size: CGSize) -> TimeInterval {
        -launchVelocity(in: size).dy / Self.gravity
    }

    /// Where the flake is `t` seconds after launch (nil before it launches): shot up under
    /// gravity to its highest point, then drifting down slowly and swaying, like paper does.
    func position(at t: TimeInterval, in size: CGSize) -> CGPoint? {
        guard t >= 0 else { return nil }
        let v = launchVelocity(in: size)
        let originX = fromLeft ? 0 : size.width
        let apexTime = apexTime(in: size)
        if t <= apexTime {
            return CGPoint(x: originX + v.dx * t,
                           y: size.height + v.dy * t + 0.5 * Self.gravity * t * t)
        }
        let apex = CGPoint(x: originX + v.dx * apexTime,
                           y: size.height - v.dy * v.dy / (2 * Self.gravity))
        let drift = t - apexTime
        return CGPoint(x: apex.x + v.dx * 0.12 * drift + sin(drift * swayRate) * 22,
                       y: apex.y + fallSpeed * drift)
    }

    static let palette: [Color] = [.pink, .orange, .yellow, .green, .mint, .blue, .purple, .red]

    static func makeBurst(count: Int) -> [Particle] {
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { index in
            let fromLeft = index.isMultiple(of: 2)
            // Up and inwards: 50–80° above the horizontal.
            let angle = Double.random(in: 50...80, using: &generator) * .pi / 180
            let speed = Double.random(in: 900...1400, using: &generator)
            let width = Double.random(in: 6...10, using: &generator)
            return Particle(
                fromLeft: fromLeft,
                velocity: CGVector(dx: (fromLeft ? 1 : -1) * cos(angle) * speed, dy: -sin(angle) * speed),
                delay: Double.random(in: 0...0.25, using: &generator),
                size: CGSize(width: width, height: width * Double.random(in: 0.4...1, using: &generator)),
                color: palette[index % palette.count],
                isRound: index.isMultiple(of: 5),
                spin: Double.random(in: -8...8, using: &generator),
                flipRate: Double.random(in: 4...12, using: &generator),
                swayRate: Double.random(in: 2...5, using: &generator),
                fallSpeed: Double.random(in: 110...220, using: &generator)
            )
        }
    }
}

#Preview {
    @Previewable @State var trigger = 0
    ZStack {
        Button("Celebrate") { trigger += 1 }
        ConfettiView(trigger: trigger)
    }
    .frame(width: 700, height: 500)
}
