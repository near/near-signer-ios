import SwiftUI

// The app's motion, shared by the camera transfer's screens: one spring for things that move, a
// stage label that says where the person is in the phone's part of a request, a viewfinder
// that closes in on a code once it is reading it, and a badge for how a request ended. Under
// Reduce Motion everything still changes, without moving: springs become short fades.

extension Animation {
    /// The spring things move on: quick, with a little bounce, like the system's sheets.
    static let signer = Animation.spring(response: 0.42, dampingFraction: 0.78)
}

/// Runs `body` with the app's spring, or with none when Reduce Motion is on.
@MainActor
func withSignerAnimation(_ reduceMotion: Bool, _ body: () -> Void) {
    withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .signer, body)
}

/// The phone's part of a request, in a capsule: scan, approve, show the answer, with dots for
/// where the person is. Named rather than numbered: the computer counts the steps of its whole
/// flow (a sign-in with a message is six), so a "Step 1 of 3" here would contradict it.
struct StepLabel: View {
    let step: Int
    var total = 3

    private static let names = ["Scan the code", "Approve", "Show the computer"]

    private var name: String {
        Self.names.indices.contains(step - 1) ? Self.names[step - 1] : "Step \(step) of \(total)"
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1 ... total, id: \.self) { index in
                Capsule()
                    .fill(index <= step ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: index == step ? 18 : 6, height: 6)
            }
            Text(name)
                .font(.footnote.weight(.semibold))
                .contentTransition(.interpolate)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .animation(.signer, value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}

/// The square the camera looks through. Its corners breathe while it looks for a code, close in
/// and turn green once a request is arriving, and fill a ring as its pieces come in.
struct ScanReticle: View {
    /// Nil while it looks; 0 to 1 once a request is arriving.
    let fraction: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var locked: Bool { fraction != nil }

    /// Breathes while it looks: stops once a request is arriving and starts again if it starts
    /// over, and stops at once when Reduce Motion is turned on.
    private var breathes: Bool { !locked && !reduceMotion }

    var body: some View {
        ZStack {
            Corners()
                .stroke(locked ? Color.green : Color.white,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.35), radius: 6)
            if let fraction {
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: 6)
                    .frame(width: 92, height: 92)
                Circle()
                    .trim(from: 0, to: max(0.02, fraction))
                    .stroke(Color.green, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 92, height: 92)
                    .animation(.easeOut(duration: 0.25), value: fraction)
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: fraction))
                    .animation(.easeOut(duration: 0.25), value: fraction)
                    .shadow(color: .black.opacity(0.4), radius: 4)
            }
        }
        .frame(width: 250, height: 250)
        // The breath and the closing in scale on separate modifiers, so neither cuts the other off.
        .phaseAnimator([1.0, 1.03]) { content, scale in
            content.scaleEffect(breathes ? scale : 1)
        } animation: { _ in
            .easeInOut(duration: 1.4)
        }
        .scaleEffect(locked ? 0.8 : 1)
        .animation(reduceMotion ? nil : .signer, value: locked)
        .accessibilityHidden(true)
    }

    /// Four rounded corners of a square.
    private struct Corners: Shape {
        func path(in rect: CGRect) -> Path {
            let arm = rect.width * 0.18
            let radius = rect.width * 0.08
            var path = Path()
            for (corner, dx, dy) in [(CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0),
                                     (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                                     (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0),
                                     (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0)]
            {
                path.move(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
                path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * radius))
                path.addQuadCurve(to: CGPoint(x: corner.x + dx * radius, y: corner.y), control: corner)
                path.addLine(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
            }
            return path
        }
    }
}

/// How a request ended: a check that draws itself in a ring that springs in and ripples once, or
/// a cross that shakes once. Plays when it appears.
struct ResultBadge: View {
    let success: Bool
    var size: CGFloat = 88
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var tint: Color { success ? .green : .red }

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint, lineWidth: 2)
                .scaleEffect(shown && !reduceMotion ? 1.6 : 1)
                .opacity(shown && !reduceMotion ? 0 : (reduceMotion ? 0 : 0.6))
                .animation(.easeOut(duration: 0.9).delay(0.2), value: shown)
            Circle()
                .fill(tint.opacity(0.16))
            Mark(success: success)
                .trim(from: 0, to: shown ? 1 : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round, lineJoin: .round))
                .padding(size * 0.3)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.4).delay(0.2), value: shown)
        }
        .frame(width: size, height: size)
        .scaleEffect(shown || reduceMotion ? 1 : 0.4)
        .opacity(shown || reduceMotion ? 1 : 0)
        .modifier(Shake(amount: !success && shown && !reduceMotion ? 1 : 0))
        .animation(reduceMotion ? nil : .signer, value: shown)
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }

    private struct Mark: Shape {
        let success: Bool

        func path(in rect: CGRect) -> Path {
            var path = Path()
            if success {
                path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.05))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY - rect.height * 0.12))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.12))
            } else {
                path.move(to: CGPoint(x: rect.minX + rect.width * 0.1, y: rect.minY + rect.height * 0.1))
                path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.1, y: rect.maxY - rect.height * 0.1))
                path.move(to: CGPoint(x: rect.maxX - rect.width * 0.1, y: rect.minY + rect.height * 0.1))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.1, y: rect.maxY - rect.height * 0.1))
            }
            return path
        }
    }

    /// One shake: a damped sideways wiggle as `amount` goes from 0 to 1.
    private struct Shake: GeometryEffect {
        var amount: CGFloat
        var animatableData: CGFloat {
            get { amount }
            set { amount = newValue }
        }

        func effectValue(size _: CGSize) -> ProjectionTransform {
            let offset = sin(amount * .pi * 4) * 8 * (1 - amount)
            return ProjectionTransform(CGAffineTransform(translationX: offset, y: 0))
        }
    }
}
