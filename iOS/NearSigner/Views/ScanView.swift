import NearSignerCore
import SwiftUI
import UIKit

/// A request received through the camera (README "Camera transfer"): the computer shows it as a
/// loop of QR codes; the request then goes through the usual approval screen; the answer is one
/// QR code for the computer's camera, or to type there.
struct ScanView: View {
    let model: AppModel
    /// Off while the panel's viewfinder is still on its way here (`ScanCover`).
    var showsReticle = true
    /// Where the viewfinder is on the screen.
    var reticleMoved: (CGRect) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Kept as the screen closes, so it leaves with what was on it instead of going blank first.
    @State private var last: AppModel.CameraTransfer?

    private var transfer: AppModel.CameraTransfer? { model.cameraTransfer ?? last }

    private var title: String {
        switch transfer {
        case .scanning, nil: return "Scan Code"
        case .processing: return "Request received"
        case .response: return "Show the Computer"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch transfer {
                case let .scanning(progress):
                    ScanningView(scanner: model.cameraScanner, progress: progress, speed: model.cameraSpeed,
                                 showsReticle: showsReticle, reticleMoved: reticleMoved)
                case .processing:
                    ProcessingView()
                case let .response(response):
                    ResponseView(response: response) { model.cancelCameraTransfer() }
                case nil:
                    Color.clear
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .signer, value: stage)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            // White words over the camera's picture and the panel's green.
            .toolbarColorScheme(overCamera ? .dark : nil, for: .navigationBar)
            .toolbar {
                switch transfer {
                case .scanning:
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { model.cancelCameraTransfer() }
                    }
                default:
                    ToolbarItem(placement: .confirmationAction) { EmptyView() }
                }
            }
        }
        // A tap of the hand when the whole request is in, and a warning when it failed. An answer
        // gives its own as it lands; a decline, the person's own choice, and closing get none.
        .sensoryFeedback(trigger: model.cameraTransfer) { _, new in
            switch new {
            case .processing: return .success
            case let .response(response) where response.status != .ok && response.status != .userRejected: return .warning
            default: return nil
            }
        }
        .onChange(of: model.cameraTransfer, initial: true) { _, new in
            if let new { last = new }
        }
        // A long request takes minutes to read with nobody touching the phone, and the answer is
        // shown with the screen turned away: Auto-Lock would end both.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            if model.cameraTransfer != .processing { model.cancelCameraTransfer() }
        }
    }
}

extension ScanView {
    private var overCamera: Bool {
        stage == 0 && model.cameraScanner.permission == .authorized && model.cameraScanner.failure == nil
    }

    /// Which screen is up, for the transitions between them.
    private var stage: Int {
        switch transfer {
        case .scanning, nil: return 0
        case .processing: return 1
        case .response: return 2
        }
    }
}

/// The camera, with the progress of the request arriving over it.
private struct ScanningView: View {
    let scanner: CameraScanner
    let progress: OpticalProgress?
    let speed: Double?
    let showsReticle: Bool
    let reticleMoved: (CGRect) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cameraShown: Bool { scanner.permission == .authorized && scanner.failure == nil }

    private var fraction: Double? {
        guard let progress else { return nil }
        return Double(progress.known) / Double(max(progress.total, 1))
    }

    var body: some View {
        ZStack {
            if cameraShown {
                CameraPreview(session: scanner.session)
                    .ignoresSafeArea()
                ScanReticle(fraction: fraction)
                    .opacity(showsReticle ? 1 : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reticleMoved($0) }
                    .padding(.bottom, 120)
            } else {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()
            }
            VStack {
                StepLabel(step: 1)
                    .padding(.top, 8)
                if cameraShown {
                    Spacer()
                    status
                        // The camera's picture is what matters here, so the words leave it room.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .card()
                        .padding()
                        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .signer, value: progress == nil)
                } else {
                    // No camera to look through: what is wrong and the way out take the middle
                    // of the screen, not a card under an empty space.
                    unavailable
                        .frame(maxHeight: .infinity)
                }
            }
        }
    }

    /// The camera can't be used: access is off, not decided yet, or the camera failed.
    @ViewBuilder
    private var unavailable: some View {
        switch scanner.permission {
        case .denied:
            ContentUnavailableView {
                Label("Camera Access Is Off", systemImage: "camera.fill")
            } description: {
                Text("NEAR Signer needs the camera to read the code on your computer's screen. Turn on Camera for NEAR Signer in Settings.")
            } actions: {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Open Settings").frame(maxWidth: .infinity)
                }
                .mainActionButton()
            }
        case .undetermined:
            ContentUnavailableView {
                Label("Camera Access", systemImage: "camera.fill")
            } description: {
                Text("Allow the camera when iOS asks, so NEAR Signer can read the code on your computer's screen.")
            }
        case .authorized:
            ContentUnavailableView {
                Label("The Camera Isn't Working", systemImage: "camera.fill")
            } description: {
                Text(scanner.failure ?? "")
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch scanner.permission {
        case .denied, .undetermined:
            EmptyView()
        case .authorized:
            if let progress {
                ProgressCard(progress: progress, speed: speed)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    // No symbol: the viewfinder is right above, and both lines start at one edge.
                    Text("Point your phone at the code on your computer")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Text("The code keeps changing: that's normal. Hold steady until it reaches 100%.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

private struct ProgressCard: View {
    let progress: OpticalProgress
    let speed: Double?

    /// The viewfinder shows the percentage; this says how long that means.
    private var timeLeft: String? {
        guard let speed, speed > 0 else { return nil }
        let remaining = Double(progress.length) * Double(progress.total - progress.known) / Double(max(progress.total, 1)) / speed
        return remaining < 60 ? "About \(max(1, Int(remaining.rounded(.up)))) s left"
            : "About \(Int((remaining / 60).rounded(.up))) min left"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Hold steady")
                .font(.title2.bold())
            Text("The request opens by itself.")
                .font(.body)
                .foregroundStyle(.secondary)
            if let timeLeft {
                Text(timeLeft)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        // The ring with the percentage is drawn over the camera, out of VoiceOver's reach.
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(progress.known * 100 / max(progress.total, 1)) percent received")
    }
}

/// The request is with the signer: its approval screen is up (in the overlay window, above
/// this sheet), or the key is being unlocked.
private struct ProcessingView: View {
    var body: some View {
        VStack(spacing: 16) {
            StepLabel(step: 2)
            // Not a check mark: nothing is approved yet.
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 72, height: 72)
                .background(Color.accentColor.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
            Text("Request received")
                .font(.headline)
            Text("Check it on the screen that appears and answer there.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

/// The answer: one QR code, and the same text in groups of five for typing. The last stage of
/// the phone's part. A signature is said first, with a check that lands together with its tap of
/// the hand and then makes room for the code; a request the person declined gets a calm word
/// first, and its code lets the computer close its window. An answer's code can be pinched larger.
private struct ResponseView: View {
    let response: OpticalResponse
    /// Off when the code is shown again from the history, outside a transfer.
    var showsStep = true
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// The way in. It waits for the app to be active: until Face ID's own window is gone, the
    /// privacy shield covers this screen.
    private enum Entrance {
        case waiting
        /// "Signed", alone on the page.
        case signed
        case done
    }

    @State private var entrance = Entrance.waiting
    /// Flips on the frame the answer lands, for its tap of the hand.
    @State private var landed = false
    /// The middles of the page and of the check in its row, on the screen.
    @State private var pageCenter = CGPoint.zero
    @State private var checkCenter = CGPoint.zero

    /// How much larger than it opens the code is, 1 or `largest`; and the pinch on top of it.
    @State private var zoom: CGFloat = 1
    @GestureState(resetTransaction: Transaction(animation: ResponseView.settle)) private var pinch: CGFloat = 1
    @State private var side: CGFloat = 0
    @State private var page = CGSize.zero

    /// How long "Signed" stands alone.
    private static let pause: Duration = .milliseconds(550)
    /// A little bounce: it follows a pinch let go.
    private static let settle = Animation.spring(response: 0.36, dampingFraction: 0.84)

    private var shown: Bool { entrance == .done }

    private var declined: Bool { response.status == .userRejected }

    /// Something was signed just now: sharing a public key signs nothing.
    private var isFreshSignature: Bool {
        showsStep && response.status == .ok && PublicKey(raw: response.result) == nil
    }

    private var explanation: String? {
        switch response.status {
        case .ok, .userRejected: return nil
        case .parseFailed: return "The request couldn't be read."
        case .invalidData: return "The codes don't hold a valid NEAR Signer request."
        case .insNotSupported: return "The computer asked for something NEAR Signer doesn't do."
        case .badPath: return "The computer asked for an account this phone doesn't use."
        case .publicKeyMismatch: return "The transaction names a key this phone doesn't have for that account."
        case .locked: return "The key couldn't be unlocked."
        default: return "Something went wrong."
        }
    }

    private var title: String {
        if explanation != nil { return "Nothing was signed" }
        return declined ? "No problem" : "Turn the phone to face your computer"
    }

    private var subtitle: String {
        if declined {
            return "Nothing was signed, and nothing has moved. Show this code to your computer to close its window, or press Cancel there."
        }
        if explanation != nil { return "Show this code to your computer, so it knows and can close its window." }
        return response.fitsOneCode
            ? "\(signedPrefix)Hold the code a hand's width from the computer's camera."
            : "\(signedPrefix)Hold the codes in front of the computer's camera until it has them all."
    }

    /// Large when it carries an answer; when it only says "no", the words matter more.
    private var codeSide: CGFloat { response.status == .ok ? 370 : 200 }

    /// Said only when something was signed (sharing a public key signs nothing), and not again
    /// under the check that says it.
    private var signedPrefix: String {
        !isFreshSignature && response.status == .ok && PublicKey(raw: response.result) == nil ? "Signed. " : ""
    }

    /// As wide as the screen: the tile has the margin a reader needs around the code in it.
    private var largest: CGFloat {
        guard response.status == .ok, side > 0 else { return 1 }
        return max(1, min(page.width, page.height * 0.8) / side)
    }

    private var canZoom: Bool { largest > 1.02 }

    /// The size on screen. Past either end it gives less and less, like a scroll view's edge.
    private var scale: CGFloat {
        let wanted = zoom * pinch
        if wanted > largest { return largest + ResponseView.resistance(wanted - largest) }
        if wanted < 1 { return 1 - ResponseView.resistance(1 - wanted) }
        return wanted
    }

    private static func resistance(_ overshoot: CGFloat) -> CGFloat {
        let limit: CGFloat = 0.25
        return overshoot * limit * 0.55 / (limit + 0.55 * overshoot)
    }

    private func setZoom(_ value: CGFloat) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : ResponseView.settle) { zoom = value }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                // Where the pinch would have carried it.
                let landing = zoom * value.magnification + value.velocity * 0.15
                setZoom(landing > (1 + largest) / 2 ? largest : 1)
            }
    }

    private func enter() async {
        guard scenePhase == .active, entrance != .done else { return }
        guard showsStep else {
            withSignerAnimation(reduceMotion) { entrance = .done }
            return
        }
        if entrance == .waiting, response.status == .ok { landed.toggle() }
        if isFreshSignature, !reduceMotion, entrance == .waiting {
            AccessibilityNotification.Announcement("Signed").post()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { entrance = .signed }
            // Leaving the app ends the wait, and the code is there on the way back.
            try? await Task.sleep(for: ResponseView.pause)
        }
        withSignerAnimation(reduceMotion) { entrance = .done }
    }

    /// The check and the word over the code. While it stands alone the check is large, in the
    /// middle of the page, with the word under it.
    private var signedMark: some View {
        let alone = entrance != .done
        return HStack(spacing: 8) {
            SignedCheck(isDrawn: entrance != .waiting || reduceMotion)
                // Drawn large and shrunk, so it is sharp at both sizes.
                .scaleEffect(alone && !reduceMotion ? 1 : 28 / SignedCheck.size)
                .frame(width: 28, height: 28)
                .offset(x: alone && !reduceMotion ? pageCenter.x - checkCenter.x : 0,
                        y: alone && !reduceMotion ? pageCenter.y - checkCenter.y - 40 : 0)
                // Outside the offset: its place in the row, not where it is drawn.
                .onGeometryChange(for: CGPoint.self) { proxy in
                    let frame = proxy.frame(in: .global)
                    return CGPoint(x: frame.midX, y: frame.midY)
                } action: { checkCenter = $0 }
            Text("Signed")
                .font(.title3.bold())
                .opacity(alone ? 0 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Signed")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if isFreshSignature {
                    signedMark
                        .zIndex(1)
                } else if showsStep {
                    StepLabel(step: 3)
                }
                if declined {
                    // Not a red cross: turning a request down is never wrong.
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 72, height: 72)
                        .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                        .accessibilityHidden(true)
                }
                // The code comes first, so it is whole on screen even on the smallest iPhone: the
                // person turns the phone around and won't scroll.
                // On a white page the margin a reader needs around the code never ends.
                Group {
                    if response.fitsOneCode {
                        QRCodeView(value: response.text)
                    } else if let frames = try? response.frames() {
                        // A quantum-safe key or signature: more than one code holds, so a loop of
                        // codes for the camera, and the text to paste.
                        AnimatedCodeView(sender: frames)
                    }
                }
                .frame(maxWidth: codeSide)
                .containerRelativeFrame(.vertical) { height, _ in
                    min(height * 0.62, codeSide)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { side = $0 }
                .scaleEffect((shown || reduceMotion ? 1 : 0.85) * scale)
                // Makes room, so the words move down instead of ending up under the code.
                .frame(height: side > 0 ? side * scale : nil)
                .contentShape(Rectangle())
                .gesture(magnify, including: canZoom ? .all : .subviews)
                .onTapGesture(count: 2) { if canZoom { setZoom(zoom > 1 ? 1 : largest) } }
                .accessibilityZoomAction { action in
                    if canZoom { setZoom(action.direction == .zoomIn ? largest : 1) }
                }
                .opacity(shown ? 1 : 0)
                VStack(spacing: 6) {
                    Text(title)
                        .font(.title.bold())
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .opacity(shown ? 1 : 0)
                if let explanation {
                    VStack(spacing: 8) {
                        WarningCard(text: explanation)
                        DisclosureGroup("Details") {
                            Text(verbatim: response.status.description)
                                .font(.footnote.monospaced())
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                        }
                        .font(.footnote)
                        .padding(.horizontal, 4)
                    }
                }
                DisclosureGroup("Camera not working?") {
                    VStack(spacing: 10) {
                        if canZoom {
                            Text("Pinch the code to make it larger, or tap it twice.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if response.fitsOneCode {
                            Text("Type these letters on your computer instead.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            DataText(response.groupedText)
                                .font(.callout.monospaced())
                                .multilineTextAlignment(.center)
                                .valueMenu(response.text, title: "Answer")
                        } else {
                            // Thousands of letters: too many to type, so only the copy is offered.
                            Text("This answer is too long to type. Copy it and paste it on your computer.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        // For a phone that is online: Universal Clipboard pastes it on a Mac.
                        CopyButton(value: response.text, label: "Copy code")
                            .secondaryActionStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                }
                .font(.subheadline)
                .padding(.vertical, 12)
                .overlay(alignment: .top) { Divider() }
                .overlay(alignment: .bottom) { Divider() }
                .opacity(shown ? 1 : 0)
                if response.status == .ok {
                    Text(PublicKey(raw: response.result) != nil
                        ? "It carries your account's public key; the computer checks it."
                        : "It carries the signature; the computer or the network checks it against your account's key before using it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .opacity(shown ? 1 : 0)
                }
            }
            .padding()
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            page = frame.size
            pageCenter = CGPoint(x: frame.midX, y: frame.midY)
        }
        // The word under the check while it stands alone.
        .overlay {
            Text("Signed")
                .font(.title.bold())
                .offset(y: 46)
                .opacity(entrance == .signed && !reduceMotion ? 1 : 0)
                // Out of the way before the code is there to be read.
                .animation(.easeOut(duration: 0.12), value: entrance)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background(Color.white)
        .task(id: scenePhase) { await enter() }
        .sensoryFeedback(.success, trigger: landed)
        // Only for an answer: a code that just says "no" isn't worth lighting up the room.
        .fullBrightness(response.status == .ok)
        .bottomActionBar {
            Button(action: done) {
                Text("Done").frame(maxWidth: .infinity)
            }
            .mainActionButton()
            .padding()
        }
        // White in dark mode too: the whole screen lights the code for the computer's camera.
        .toolbarColorScheme(.light, for: .navigationBar)
        .toolbarBackground(Color.white, for: .navigationBar)
        .environment(\.colorScheme, .light)
    }
}

/// A signed answer once more, from the history: the same code, for a computer still waiting.
struct AnswerAgainView: View {
    let response: OpticalResponse
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ResponseView(response: response, showsStep: false) { dismiss() }
                .navigationTitle("Show the Computer")
                .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

/// A check that draws itself in a green disc.
private struct SignedCheck: View {
    static let size: CGFloat = 96
    let isDrawn: Bool

    private struct Mark: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.width * 0.30, y: rect.height * 0.52))
            path.addLine(to: CGPoint(x: rect.width * 0.45, y: rect.height * 0.67))
            path.addLine(to: CGPoint(x: rect.width * 0.71, y: rect.height * 0.36))
            return path
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor)
                .scaleEffect(isDrawn ? 1 : 0.5)
                .opacity(isDrawn ? 1 : 0)
            Mark()
                .trim(from: 0, to: isDrawn ? 1 : 0)
                .stroke(Palette.onAccent, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                .opacity(isDrawn ? 1 : 0)
        }
        .frame(width: SignedCheck.size, height: SignedCheck.size)
    }
}

// MARK: - Brightness

extension View {
    /// Full screen brightness while this view is up and the app is in the foreground: a webcam
    /// reads a bright code better, and the person can't see the screen dim while it faces away.
    func fullBrightness(_ isOn: Bool) -> some View {
        modifier(FullBrightness(isOn: isOn))
    }
}

/// Raises the brightness of the screen the view is on, and puts the person's own setting back
/// when the view goes or the app leaves the foreground.
private struct FullBrightness: ViewModifier {
    let isOn: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var screen: UIScreen?
    /// The person's brightness while it is raised; nil while it isn't.
    @State private var saved: CGFloat?
    @State private var ramp: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            // Kept once found: the view leaves its window before `onDisappear` restores.
            .background(ScreenReader { screen = $0 }
                .allowsHitTesting(false)
                .accessibilityHidden(true))
            .onChange(of: screen) { raise() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { raise() } else { restore() }
            }
            .onDisappear { restore() }
    }

    private func raise() {
        guard isOn, let screen, saved == nil, scenePhase == .active else { return }
        let level = screen.brightness
        saved = level
        // Eased over half a second: a jump to full is a flash in the face in a dark room.
        ramp = Task { @MainActor in
            let steps = 30
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(17))
                guard !Task.isCancelled else { return }
                let progress = CGFloat(step) / CGFloat(steps)
                screen.brightness = level + (1 - level) * progress * progress
            }
        }
    }

    private func restore() {
        ramp?.cancel()
        ramp = nil
        guard let screen, let level = saved else { return }
        screen.brightness = level
        saved = nil
    }
}

/// Reports the screen of the window scene the view is in, once it is in a window.
private struct ScreenReader: UIViewRepresentable {
    let found: (UIScreen) -> Void

    func makeUIView(context _: Context) -> ReaderView {
        let view = ReaderView()
        view.found = found
        return view
    }

    func updateUIView(_ view: ReaderView, context _: Context) {
        view.found = found
    }

    final class ReaderView: UIView {
        var found: ((UIScreen) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let screen = window?.windowScene?.screen else { return }
            // Outside the layout pass that called this, so the state change is safe.
            Task { @MainActor [found] in found?(screen) }
        }
    }
}
