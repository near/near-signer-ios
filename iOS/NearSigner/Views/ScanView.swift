import NearSignerCore
import SwiftUI
import UIKit

/// A request received through the camera (README "Camera transfer"): the computer shows it as a
/// loop of QR codes; the request then goes through the usual approval screen; the answer is one
/// QR code for the computer's camera, or to type there.
struct ScanView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        switch model.cameraTransfer {
        case .scanning, nil: return "Scan Code"
        case .processing: return "Request received"
        case .response: return "Show the Computer"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.cameraTransfer {
                case let .scanning(progress):
                    ScanningView(scanner: model.cameraScanner, progress: progress, speed: model.cameraSpeed)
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
            .toolbar {
                switch model.cameraTransfer {
                case .scanning:
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { model.cancelCameraTransfer() }
                    }
                default:
                    ToolbarItem(placement: .confirmationAction) { EmptyView() }
                }
            }
        }
        // While the signer has the request, its approval screen is the way to stop; closing this
        // sheet would lose the answer.
        .interactiveDismissDisabled(model.cameraTransfer == .processing)
        // A tap of the hand when the whole request is in, and a warning when it failed. A signed
        // answer already got its tap from the model; a decline, the person's own choice, and
        // closing get none.
        .sensoryFeedback(trigger: model.cameraTransfer) { _, new in
            switch new {
            case .processing: return .success
            case let .response(response) where response.status != .ok && response.status != .userRejected: return .warning
            default: return nil
            }
        }
        .onChange(of: model.cameraTransfer == nil) { _, closed in
            if closed { dismiss() }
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
    /// Which screen is up, for the transitions between them.
    private var stage: Int {
        switch model.cameraTransfer {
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened = false

    private var cameraShown: Bool { scanner.permission == .authorized && scanner.failure == nil }

    private var fraction: Double? {
        guard let progress else { return nil }
        return Double(progress.known) / Double(max(progress.total, 1))
    }

    var body: some View {
        ZStack {
            if cameraShown {
                // The camera grows into place as the sheet opens.
                CameraPreview(session: scanner.session)
                    .ignoresSafeArea()
                    .scaleEffect(opened || reduceMotion ? 1 : 1.12)
                    .opacity(opened ? 1 : 0)
                ScanReticle(fraction: fraction)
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
        .onAppear { withSignerAnimation(reduceMotion) { opened = true } }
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
                    Label("Point your phone at the code on your computer", systemImage: "qrcode.viewfinder")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("The code keeps changing: that's normal. Hold steady until it reaches 100%.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct ProgressCard: View {
    let progress: OpticalProgress
    let speed: Double?

    private var detail: String {
        var parts = [NearFormat.byteSize(progress.length)]
        if let speed, speed > 0 {
            parts.append("\(NearFormat.byteSize(Int(speed)))/s")
            let remaining = Double(progress.length) * Double(progress.total - progress.known) / Double(max(progress.total, 1)) / speed
            parts.append(remaining < 60 ? "about \(max(1, Int(remaining.rounded(.up)))) s left"
                : "about \(Int((remaining / 60).rounded(.up))) min left")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(progress.total == 1 ? "Reading the code" : "Reading the code: \(progress.known) of \(progress.total) pieces")
                .font(.headline.monospacedDigit())
                .contentTransition(.numericText(value: Double(progress.known)))
            ProgressView(value: Double(progress.known), total: Double(max(progress.total, 1)))
            Text(detail)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            Text("Hold steady. The request opens by itself.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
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
/// the phone's part; a request the person declined gets a calm word first,
/// and its code lets the computer close its window.
private struct ResponseView: View {
    let response: OpticalResponse
    let done: () -> Void
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var declined: Bool { response.status == .userRejected }

    private var explanation: String? {
        switch response.status {
        case .ok, .userRejected: return nil
        case .parseFailed: return "The request couldn't be read, so nothing was signed."
        case .badPath: return "The computer asked for an account this phone doesn't use, so nothing was signed."
        case .publicKeyMismatch: return "The transaction names a key this phone doesn't have for that account, so nothing was signed."
        case .locked: return "The key couldn't be unlocked, so nothing was signed."
        default: return "Something went wrong, so nothing was signed."
        }
    }

    private var title: String {
        declined ? "No problem" : "Turn your phone around to face the computer"
    }

    private var subtitle: String {
        if declined {
            return "Nothing was signed, and nothing has moved. Show this code to your computer to close its window, or press Cancel there."
        }
        return response.fitsOneCode
            ? "Hold it up to the camera window on your computer, about a hand's width away."
            : "Hold it up to the camera window on your computer until it has all the codes."
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                StepLabel(step: 3)
                if declined {
                    ResultBadge(success: false, size: 72)
                }
                // The code comes first, so it is whole on screen even on the smallest iPhone: the
                // person turns the phone around and won't scroll.
                Group {
                    if response.fitsOneCode {
                        QRCodeView(value: response.text)
                    } else if let frames = try? response.frames() {
                        // A quantum-safe key or signature: more than one code holds, so a loop of
                        // codes for the camera, and the text to paste.
                        AnimatedCodeView(sender: frames)
                    }
                }
                .frame(maxWidth: declined ? 200 : 300)
                .containerRelativeFrame(.vertical) { height, _ in
                    min(height * 0.6, declined ? 200 : 300)
                }
                .shadow(color: Color.accentColor.opacity(0.18), radius: 18, y: 6)
                .scaleEffect(shown || reduceMotion ? 1 : 0.85)
                .opacity(shown ? 1 : 0)
                VStack(spacing: 6) {
                    Text(title)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let explanation {
                    VStack(spacing: 8) {
                        WarningCard(text: explanation + " This code tells your computer.")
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
                .card()
                if response.status == .ok {
                    Text(PublicKey(raw: response.result) != nil
                        ? "It carries your account's public key; the computer checks it."
                        : "It carries the signature; the computer or the network checks it against your account's key before using it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .onAppear { withSignerAnimation(reduceMotion) { shown = true } }
        .fullBrightness()
        .bottomActionBar {
            Button(action: done) {
                Text("Done").frame(maxWidth: .infinity)
            }
            .mainActionButton()
            .padding()
        }
    }
}

// MARK: - Brightness

extension View {
    /// Full screen brightness while this view is up and the app is in the foreground: a webcam
    /// reads a bright code better, and the person can't see the screen dim while it faces away.
    func fullBrightness() -> some View {
        modifier(FullBrightness())
    }
}

/// Raises the brightness of the screen the view is on, and puts the person's own setting back
/// when the view goes or the app leaves the foreground.
private struct FullBrightness: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var screen: UIScreen?
    /// The person's brightness while it is raised; nil while it isn't.
    @State private var saved: CGFloat?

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
        guard let screen, saved == nil, scenePhase == .active else { return }
        saved = screen.brightness
        screen.brightness = 1
    }

    private func restore() {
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
