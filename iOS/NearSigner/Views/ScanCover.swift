import SwiftUI

/// The scan screen over the home screen. It grows out of the scan panel and goes back into it, so
/// it is plain where it came from and where it went; dragging it down takes it back by hand.
/// Under Reduce Motion it fades instead.
///
/// It follows the model: open while there is a camera transfer, and gone (`closed`) once the
/// transfer has ended and the way back has played. Turning around halfway is fine.
struct ScanCover<Panel: View>: View {
    let model: AppModel
    /// The panel and the viewfinder in it, on the screen; no viewfinder on the compact panel.
    let origin: CGRect
    let finder: CGRect?
    /// A copy of the panel, which fades as the scanner takes its place.
    @ViewBuilder let panel: Panel
    let closed: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 in the panel, 1 over the whole screen.
    @State private var progress: CGFloat = 0
    /// Fully open, so the scanner's own viewfinder takes over from the one that traveled.
    @State private var arrived = false
    /// The scanner's viewfinder on the screen, once it has one.
    @State private var reticle: CGRect?
    /// How fast the finger left it, in `progress` a second.
    @State private var releaseVelocity: CGFloat = 0
    @GestureState private var isDragging = false

    private var isOpen: Bool { model.cameraTransfer != nil }

    private var isScanning: Bool {
        if case .scanning = model.cameraTransfer { return true }
        return false
    }

    var body: some View {
        GeometryReader { geometry in
            let screen = ScanCover.screen(geometry)
            GrowingPanel(progress: progress, fades: reduceMotion, origin: origin, screen: screen,
                         space: geometry.frame(in: .global).origin, finder: finder, reticle: reticle, arrived: arrived,
                         panel: panel) {
                // With no viewfinder traveling to it, the scanner's own comes and goes with its picture.
                ScanView(model: model, showsReticle: arrived || reduceMotion || finder == nil,
                         reticleMoved: { reticle = $0 })
            }
            // Only the scanner goes back by hand. While the signer has the request, its approval
            // screen is the way to stop, and the answer closes with Done only: a swipe while
            // turning the phone around must not take it away.
            .gesture(drag(over: origin.minY - screen.minY), including: isScanning && arrived || isDragging ? .all : .subviews)
        }
        .allowsHitTesting(isOpen)
        // Nothing but the code belongs on a page a camera looks at, and the clock would be
        // unreadable over the scanner's picture.
        .statusBarHidden(isOpen)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { if isScanning { model.cancelCameraTransfer() } }
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
        .onDisappear { AccessibilityNotification.ScreenChanged().post() }
        .onChange(of: isOpen, initial: true) { move() }
        // The request came in, or the system took the touch away, while a finger held the screen
        // partway down: it goes back up.
        .onChange(of: isScanning) { if isOpen, progress < 1 { move() } }
        .onChange(of: isDragging) { _, dragging in
            if !dragging, isOpen, progress < 1 { move() }
        }
    }

    /// The whole screen: the space the cover is given, and the safe areas around it.
    private static func screen(_ geometry: GeometryProxy) -> CGRect {
        let frame = geometry.frame(in: .global)
        let insets = geometry.safeAreaInsets
        return CGRect(x: frame.minX - insets.leading, y: frame.minY - insets.top,
                      width: frame.width + insets.leading + insets.trailing,
                      height: frame.height + insets.top + insets.bottom)
    }

    /// Goes all the way open or all the way back, whichever the model says, from wherever it is
    /// and as fast as the finger left it.
    private func move() {
        let target: CGFloat = isOpen ? 1 : 0
        let distance = target - progress
        let speed = abs(distance) > 0.01 ? releaseVelocity / distance : 0
        releaseVelocity = 0
        if target == 0 { arrived = false }
        let animation: Animation = reduceMotion ? .easeInOut(duration: 0.2)
            // A little bounce only after a flick, which brings its own momentum.
            : speed > 1 ? .interpolatingSpring(duration: 0.36, bounce: 0.14, initialVelocity: speed)
            : .signer
        withAnimation(animation) {
            progress = target
        } completion: {
            // Turned around on the way: the later move finishes it.
            guard (isOpen ? 1 : 0) == target, progress == target else { return }
            if isOpen { arrived = true } else { closed() }
        }
    }

    /// The top edge stays under the finger. Let go, the screen goes where the flick would have
    /// carried it.
    private func drag(over distance: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                guard isScanning, distance > 0 else { return }
                let position = min(1, max(0, 1 - value.translation.height / distance))
                progress = position
                // A finger that moves sideways or up leaves the screen fully open, and then nothing
                // moves it afterwards that would say so.
                arrived = position == 1
            }
            .onEnded { value in
                guard isScanning, distance > 0 else { return }
                releaseVelocity = -value.velocity.height / distance
                if value.predictedEndTranslation.height > distance / 2 {
                    // The model's change moves it.
                    model.cancelCameraTransfer()
                } else {
                    move()
                }
            }
    }
}

/// The panel at `progress` of its way to being the screen. Animatable, so every part of it
/// follows the same spring.
private struct GrowingPanel<Panel: View, Content: View>: View, Animatable {
    var progress: CGFloat
    /// Reduce Motion: in place over the whole screen, and fading.
    let fades: Bool
    let origin: CGRect
    let screen: CGRect
    /// Where this view's own space starts on the screen.
    let space: CGPoint
    let finder: CGRect?
    let reticle: CGRect?
    let arrived: Bool
    let panel: Panel
    @ViewBuilder let content: Content

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func local(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -space.x, dy: -space.y) }

    private func mix(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * progress }

    private func mix(_ from: CGRect, _ to: CGRect) -> CGRect {
        CGRect(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY),
               width: max(1, mix(from.width, to.width)), height: max(1, mix(from.height, to.height)))
    }

    /// How far along a part is that starts and ends within the way.
    private func part(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
        min(1, max(0, (progress - start) / (end - start)))
    }

    var body: some View {
        if fades {
            content.opacity(progress)
        } else {
            ZStack {
                Color.black.opacity(0.2 * part(0, 1))
                    .ignoresSafeArea()
                ZStack {
                    Palette.scanPanel
                        .ignoresSafeArea()
                    // After the panel's words have gone, so the two are never read through each other.
                    content
                        .opacity(part(0.35, 0.75))
                    let panelFrame = local(origin)
                    panel
                        .frame(width: panelFrame.width + 2 * ScanPanel.margin)
                        .position(x: panelFrame.midX, y: panelFrame.midY)
                        .opacity(1 - part(0, 0.35))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    travelingFinder
                }
                // Round like the panel, then like the screen's own corners.
                .clipShape(Window(rect: local(mix(origin, screen)), radius: arrived ? 0 : mix(ScanPanel.radius, 44)))
            }
        }
    }

    /// The panel's viewfinder on its way to being the scanner's. Without one to become (the
    /// camera is off), it fades with the panel.
    @ViewBuilder
    private var travelingFinder: some View {
        if let finder, !arrived {
            let frame = local(reticle.map { mix(finder, $0) } ?? finder)
            ScanReticle.Corners(arm: mix(26, 45), radius: mix(12, 20))
                .stroke(Palette.onScanPanel.mix(with: .white, amount: part(0, 1)),
                        style: StrokeStyle(lineWidth: mix(4, 5), lineCap: .round, lineJoin: .round))
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
                .opacity(reticle == nil ? 1 - part(0, 0.35) : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// A rounded window at a place of its own, which may reach past the view into the safe areas.
    private struct Window: Shape {
        let rect: CGRect
        let radius: CGFloat

        func path(in _: CGRect) -> Path {
            Path(roundedRect: rect, cornerRadius: min(radius, rect.width / 2, rect.height / 2), style: .continuous)
        }
    }
}

private extension Color {
    /// `Color.mix(with:by:)` is iOS 18 and later.
    func mix(with other: Color, amount: CGFloat) -> Color {
        let from = UIColor(self).components, to = UIColor(other).components
        return Color(red: from.0 + (to.0 - from.0) * amount, green: from.1 + (to.1 - from.1) * amount,
                     blue: from.2 + (to.2 - from.2) * amount)
    }
}

private extension UIColor {
    var components: (CGFloat, CGFloat, CGFloat) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: nil)
        return (red, green, blue)
    }
}
