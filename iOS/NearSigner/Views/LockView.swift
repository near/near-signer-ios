import SwiftUI

/// The app lock screen. It is shown in the overlay window, above any sheet that was open when the
/// app went to the background, and asks for Face ID by itself when the app becomes active.
struct LockView: View {
    let model: AppModel
    private let hasBiometrics = SecureKeyVault.hasBiometrics

    private var usesPasscode: Bool { !hasBiometrics || model.unlocksWithPasscode }

    private var primaryTitle: String {
        usesPasscode ? "Unlock with Passcode" : "Unlock with \(SecureKeyVault.biometryName)"
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
            AppTitle(isLocked: true)
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 12) {
                    if let error = model.unlockError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(Palette.criticalText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        Task { await model.unlock() }
                    } label: {
                        Label(primaryTitle, systemImage: usesPasscode ? "circle.grid.3x3.fill" : SecureKeyVault.biometrySymbol)
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .mainActionButton()
                    .disabled(model.isUnlocking)
                    // The other way in, remembered for next time.
                    if hasBiometrics {
                        Button(usesPasscode ? "Use \(SecureKeyVault.biometryName)" : "Use Passcode") {
                            Task { await model.unlock(withPasscode: !usesPasscode) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 4)
                        .disabled(model.isUnlocking)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
            .frame(maxWidth: 420)
        }
        // Not tied to the view's lifetime: the Face ID sheet makes the app inactive, and a
        // cancelled task must not cut the prompt short.
        .onChange(of: model.isSceneActive, initial: true) { _, active in
            if active { Task { await model.unlockAutomatically() } }
        }
    }
}

/// The app's icon and name, on the lock screen and the privacy shield. iOS draws the Face ID or
/// Touch ID prompt in the middle of the screen, so both stand clear above it, in the same place on
/// the two screens so switching between them doesn't jump.
struct AppTitle: View {
    let isLocked: Bool

    /// Half the height of the tallest prompt, the one that offers to try again, and a gap.
    private static let promptReach: CGFloat = 140

    var body: some View {
        GeometryReader { proxy in
            let top = proxy.safeAreaInsets.top
            let middle = (proxy.size.height + top + proxy.safeAreaInsets.bottom) / 2
            // The largest that fits: a small iPhone, large text and landscape leave less room.
            ViewThatFits(in: .vertical) {
                stacked(markSize: 88)
                stacked(markSize: 56)
                HStack(spacing: 12) {
                    AppMark(size: 40)
                    name
                }
            }
            .frame(width: proxy.size.width, height: max(44, middle - AppTitle.promptReach - top))
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func stacked(markSize: CGFloat) -> some View {
        VStack(spacing: 8) {
            AppMark(size: markSize)
                .padding(.bottom, 4)
            name
            Label("Locked", systemImage: "lock.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .opacity(isLocked ? 1 : 0)
                .accessibilityHidden(!isLocked)
        }
    }

    private var name: some View {
        Text("NEAR Signer")
            .font(.title.bold())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// The app icon as it appears on the Home Screen, in the light or dark version to match the
/// app's appearance. The image set is rendered from AppIcon.icon, rounded corners included
/// (scripts/render-app-mark.sh).
struct AppMark: View {
    let size: CGFloat

    var body: some View {
        Image("AppMark")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
