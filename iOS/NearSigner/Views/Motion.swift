import SwiftUI

// The app's motion, shared by the camera transfer's screens: one spring for things that move, a
// stage label that says where the person is in the phone's part of a request, and a viewfinder
// that closes in on a code once it is reading it. Under Reduce Motion everything still changes,
// without moving: springs become short fades.

extension Animation {
    /// The spring things move on: quick, and without bounce. Nothing here is flicked, so nothing
    /// overshoots; the approval screen would lift off the bottom edge if it did.
    static let signer = Animation.spring(response: 0.4, dampingFraction: 1)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let names = ["Scan the code", "Approve", "Show the computer"]

    private var name: String {
        Self.names.indices.contains(step - 1) ? Self.names[step - 1] : "Step \(step) of \(total)"
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...total, id: \.self) { index in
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
        .animation(reduceMotion ? nil : .signer, value: step)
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
            Corners(arm: 45, radius: 20)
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

    /// Four rounded corners of a rectangle, also around the home screen's scan panel.
    struct Corners: Shape {
        let arm: CGFloat
        let radius: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let corners: [(CGPoint, CGFloat, CGFloat)] = [
                (CGPoint(x: rect.minX, y: rect.minY), 1, 1),
                (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
                (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
                (CGPoint(x: rect.minX, y: rect.maxY), 1, -1),
            ]
            for (corner, dx, dy) in corners {
                path.move(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
                path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * radius))
                path.addQuadCurve(to: CGPoint(x: corner.x + dx * radius, y: corner.y), control: corner)
                path.addLine(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
            }
            return path
        }
    }
}
