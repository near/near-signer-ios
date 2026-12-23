import NearSignerCore
import SwiftUI
import UIKit

/// A window above the app for what must never end up behind a sheet, alert or share sheet:
/// approval requests, the lock screen, errors and the privacy shield. A modal presented from the app's own window
/// cannot appear while another one is open, so these live here instead. The window is hidden
/// whenever it has nothing to show, and touches then reach the app.
@MainActor
final class OverlayWindow {
    private var window: UIWindow?
    /// Hides the window once the overlay's exit transitions have played.
    private var hiding: Task<Void, Never>?

    /// How long the window stays up after it has nothing left to show: the approval's spring
    /// back down, or a fade, plays out first.
    private static let exitDuration: Duration = .milliseconds(600)
    /// How long the window still takes touches after that: enough that the second tap of a double
    /// tap on Approve or Reject can't reach a button underneath, and no longer.
    private static let touchGuard: Duration = .milliseconds(250)

    func install(model: AppModel) {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let host = UIHostingController(rootView: OverlayContent(model: model))
        host.view.backgroundColor = .clear
        let window = UIWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        window.backgroundColor = .clear
        window.rootViewController = host
        window.overrideUserInterfaceStyle = model.appearance.interfaceStyle
        window.isHidden = !model.needsOverlay
        self.window = window
    }

    /// Shows the window at once. Hides it after `exitDuration`, so what leaves can animate away;
    /// showing it again in the meantime cancels that.
    func setVisible(_ visible: Bool) {
        guard let window else { return }
        if visible {
            hiding?.cancel()
            hiding = nil
            window.isUserInteractionEnabled = true
            guard window.isHidden else { return }
            window.isHidden = false
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        } else {
            guard !window.isHidden, hiding == nil else { return }
            hiding = Task { [weak self] in
                try? await Task.sleep(for: OverlayWindow.touchGuard)
                guard !Task.isCancelled else { return }
                self?.window?.isUserInteractionEnabled = false
                try? await Task.sleep(for: OverlayWindow.exitDuration - OverlayWindow.touchGuard)
                guard !Task.isCancelled, let self else { return }
                self.window?.isHidden = true
                self.hiding = nil
            }
        }
    }

    func apply(_ appearance: AppAppearance) {
        window?.overrideUserInterfaceStyle = appearance.interfaceStyle
    }
}

private struct OverlayContent: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What covers the app appears at once, so the app switcher's snapshot never catches it
    /// half drawn, and fades away when it's done.
    private static let cover = AnyTransition.asymmetric(insertion: .identity, removal: .opacity)

    private var fade: Animation { .easeInOut(duration: 0.2) }

    var body: some View {
        ZStack {
            if let request = model.pendingRequest {
                ApprovalView(model: model, request: request)
                    .id(request.id)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            } else if let progress = model.receiving {
                ReceivingCard(progress: progress, isCancelling: model.isCancellingReceive) {
                    model.cancelReceiving(progress.id)
                }
                .transition(.opacity)
            }
            if model.isLocked {
                LockView(model: model)
                    .transition(OverlayContent.cover)
            }
            if let message = model.errorMessage {
                ErrorCard(message: message) { model.errorMessage = nil }
                    .transition(.opacity)
            }
            // Hides everything from the app switcher snapshot and while Face ID is shown.
            if model.showsPrivacyShield {
                PrivacyShield()
                    .transition(OverlayContent.cover)
            }
        }
        .animation(reduceMotion ? fade : .signer, value: model.pendingRequest?.id)
        .animation(fade, value: model.receiving == nil)
        .animation(fade, value: model.isLocked)
        .animation(fade, value: model.errorMessage)
    }
}

/// Shown while a large request (a contract deployment) arrives over Bluetooth.
private struct ReceivingCard: View {
    let progress: ReceiveProgress
    let isCancelling: Bool
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private var amountText: String {
        guard let expected = progress.expected, let fraction = progress.fraction else {
            return "\(ReceivingCard.size(progress.received)) received"
        }
        return "\(ReceivingCard.size(progress.received)) of \(ReceivingCard.size(expected)) · \(Int(fraction * 100))%"
    }

    private var speedText: String? {
        guard let rate = progress.bytesPerSecond() else { return nil }
        var text = "\(ReceivingCard.size(Int(rate)))/s"
        if let remaining = progress.secondsRemaining() {
            text += remaining < 60 ? " · about \(max(1, Int(remaining))) s left" : " · about \(Int((remaining / 60).rounded(.up))) min left"
        }
        return text
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            VStack(spacing: 16) {
                // Scrolls only when the text doesn't fit (large text, landscape), so Cancel stays
                // on screen.
                ViewThatFits(in: .vertical) {
                    details
                    ScrollView { details }
                        .scrollBounceBehavior(.basedOnSize)
                }
                Button(role: .destructive) {
                    cancel()
                } label: {
                    Text(isCancelling ? "Cancelling…" : "Cancel").frame(maxWidth: .infinity)
                }
                .sideActionButton()
                .tint(.red)
                .disabled(isCancelling)
            }
            .padding(24)
            .frame(maxWidth: 360)
            .floatingPanel()
            .accessibilityAddTraits(.isModal)
            .padding(24)
        }
    }

    private var details: some View {
        VStack(spacing: 16) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.largeTitle)
                .foregroundStyle(Color.accentColor)
                .symbolEffect(.pulse, options: .repeating, isActive: !isCancelling && !reduceMotion)
                .accessibilityHidden(true)
            Text("Receiving a request")
                .font(.headline)
            Text("Your computer is sending a large request, such as a contract deployment. Keep this app open. You'll review it when it has arrived.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let fraction = progress.fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
            }
            VStack(spacing: 4) {
                Text(amountText)
                    .font(.callout.monospacedDigit().weight(.medium))
                if let speedText {
                    Text(speedText)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct ErrorCard: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            VStack(spacing: 14) {
                // Scrolls only when the message doesn't fit (large text, landscape), so OK stays
                // on screen.
                ViewThatFits(in: .vertical) {
                    details
                    ScrollView { details }
                        .scrollBounceBehavior(.basedOnSize)
                }
                Button {
                    dismiss()
                } label: {
                    Text("OK").frame(maxWidth: .infinity)
                }
                .mainActionButton()
            }
            .padding(24)
            .frame(maxWidth: 340)
            .floatingPanel()
            .accessibilityAddTraits(.isModal)
            .padding(32)
        }
    }

    private var details: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(Color.orange)
                .accessibilityHidden(true)
            Text("Something went wrong")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
