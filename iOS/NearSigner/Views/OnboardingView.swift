import Combine
import NearSignerCore
import SwiftUI
import UIKit

struct OnboardingView: View {
    let model: AppModel
    /// Re-evaluates the passcode check when the user comes back from the Settings app.
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    enum Route: Hashable {
        case create
        case restore
        case importKey
    }

    private var needsPasscode: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return scenePhase == .active && !SecureKeyVault.deviceHasPasscode
        #endif
    }

    /// At accessibility text sizes and in landscape, pinned buttons would cover most of the
    /// screen, so they scroll with the rest instead.
    private var actionsScroll: Bool {
        dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    WelcomePanel()
                        .padding(.horizontal, -8)
                    Text("Approve on this phone. Your keys never leave it.")
                        .font(.largeTitle.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)

                    VStack(alignment: .leading, spacing: 20) {
                        FeatureRow(symbol: "lock.fill", title: "A hardware wallet for NEAR",
                                   text: "Keys are sealed by the Secure Enclave. Only \(SecureKeyVault.hasBiometrics ? "\(SecureKeyVault.biometryName) or your passcode" : "your passcode") unlocks them.")
                        FeatureRow(symbol: "eye.fill", title: "See what you sign",
                                   text: "Every request is shown in plain words before you approve it.")
                        FeatureRow(symbol: "qrcode.viewfinder", title: "Connects with QR codes",
                                   text: "No radio at all. Apps that only offer a Ledger can use Bluetooth.")
                    }

                    if !SecureKeyVault.usesSecureEnclave {
                        Text("Running without a Secure Enclave (iOS Simulator). Use test keys only.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if actionsScroll {
                        actions
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .bottomActionBar {
                if !actionsScroll {
                    actions
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .create: CreateWalletView(model: model)
                case .restore: RestoreWalletView(model: model)
                case .importKey: ImportKeyView(model: model)
                }
            }
        }
    }

    /// The ways in, with the reason they are unavailable right above them when they are.
    private var actions: some View {
        VStack(spacing: 12) {
            if needsPasscode {
                Label("Set a passcode for this iPhone first, in the Settings app. NEAR Signer keeps keys only on passcode-protected devices.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Palette.cautionText)
                    .card(padding: 12)
            }

            NavigationLink(value: Route.create) {
                Text("Create a new wallet")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .mainActionButton()
            .disabled(needsPasscode)

            NavigationLink(value: Route.restore) {
                Text("Restore with a recovery phrase")
                    .frame(maxWidth: .infinity)
            }
            .sideActionButton()
            .disabled(needsPasscode)

            NavigationLink(value: Route.importKey) {
                Text("Import a private key")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .font(.footnote)
            .disabled(needsPasscode)

            if !SecureKeyVault.supportsQuantumSafeKeys {
                Text("Quantum-safe accounts need iOS 26 or newer. Everything else works on this iPhone.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

/// The app's mark in its own viewfinder, on the panel the home screen scans from.
private struct WelcomePanel: View {
    var body: some View {
        HStack(spacing: 20) {
            AppMark(size: 60)
                .padding(18)
                .background {
                    ScanReticle.Corners(arm: 20, radius: 10)
                        .stroke(Palette.onScanPanel, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
            Text("NEAR Signer")
                .font(.title2.bold())
                .foregroundStyle(.white)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(Palette.scanPanel, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The one message about a recovery phrase that must not be missed: the same red card as a request
/// that could cost the account.
struct NoRecoveryWarning: View {
    let subject: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.title2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Lose the words, lose the wallet")
                    .font(.title3.bold())
                Text("If you lose \(subject), the wallet and all its funds are gone forever. Nobody can recover them: not NEAR Signer, not NEAR, not Apple. There is no reset, no support that can help, and no copy in iCloud.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.critical, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Tracks screen recording / mirroring so the recovery phrase is not captured.
@MainActor
final class ScreenCaptureMonitor: ObservableObject {
    @Published private(set) var isCaptured = UIScreen.main.isCaptured
    private var observer: AnyCancellable?

    init() {
        observer = NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.isCaptured = UIScreen.main.isCaptured }
    }
}

// MARK: - Create

struct CreateWalletView: View {
    let model: AppModel
    /// Called after the wallet was added (closes the Add wallet sheet).
    var onFinished: () -> Void = {}

    enum Step: Int {
        case intro = 1
        case reveal
        case verify
    }

    struct Question: Identifiable {
        let position: Int
        let options: [String]
        var id: Int { position }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var step: Step = .intro
    @State private var words: [String] = []
    @State private var questions: [Question] = []
    @State private var answers: [Int: String] = [:]
    @State private var wroteDown = false
    @State private var understandsLoss = false
    @State private var confirmLeave = false
    @State private var screenshotTaken = false
    @StateObject private var capture = ScreenCaptureMonitor()
    /// The word numbers' column grows with the text size, so "24" always fits.
    @ScaledMetric(relativeTo: .caption) private var numberWidth: CGFloat = 22

    private var allAnswered: Bool {
        !questions.isEmpty && questions.allSatisfy { answers[$0.position] != nil }
    }

    private var quizPassed: Bool {
        guard words.count == 24, !questions.isEmpty else { return false }
        return questions.allSatisfy { answers[$0.position] == words[$0.position] }
    }

    /// One column at accessibility text sizes, so no word is ever split across two lines.
    private var wordColumns: [GridItem] {
        dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible()), GridItem(.flexible())]
    }

    var body: some View {
        Group {
            switch step {
            case .intro: intro
            case .reveal: reveal
            case .verify: verify
            }
        }
        .navigationTitle("New wallet")
        .navigationBarTitleDisplayMode(.inline)
        // Past the intro the words are on screen or on paper. Leaving goes through Cancel, which
        // asks first; the back button, its swipe and the sheet's swipe down can't drop them.
        .navigationBarBackButtonHidden(step != .intro)
        .interactiveDismissDisabled(step != .intro)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("New wallet")
                        .font(.headline)
                    Text("Step \(step.rawValue) of 3")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if step != .intro {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { confirmLeave = true }
                }
            }
        }
        .confirmationDialog("Stop creating this wallet?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Discard the words", role: .destructive) { discard() }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("These 24 words won't be used. If you wrote them down, cross them out: a new wallet gets new words.")
        }
        // The words are generated once per visit to this screen; going between its steps keeps them.
        .onAppear {
            if words.isEmpty { generate() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
            if step == .reveal, !capture.isCaptured { screenshotTaken = true }
        }
        .alert("Delete that screenshot", isPresented: $screenshotTaken) {
            Button("Make new words") { remake() }
            Button("I deleted it", role: .cancel) {}
        } message: {
            Text("Anyone who sees it can take your funds. In Photos, delete the screenshot, then delete it again from Recently Deleted. If iCloud Photos is on, it may already be copied: new words are safer, and nothing has been saved yet.")
        }
    }

    // Step 1: explain what is coming.
    private var intro: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Write down your recovery phrase")
                    .font(.largeTitle.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                NoRecoveryWarning(subject: "the 24 words")
                VStack(alignment: .leading, spacing: 18) {
                    FeatureRow(symbol: "pencil", title: "Use paper",
                               text: "You'll see 24 words. Write them down in order.")
                    FeatureRow(symbol: "key.fill", title: "The words are your wallet",
                               text: "If this phone is lost, broken or reset, the words are the only way to get your funds back.")
                    FeatureRow(symbol: "camera.fill", title: "No screenshots or photos",
                               text: "Anyone who sees the words can take your funds. Never type them into a website.")
                    FeatureRow(symbol: "trash", title: "This phone is not a backup",
                               text: "Turning off the iPhone passcode or erasing the iPhone destroys the key here. Only the words bring it back.")
                }
            }
            .padding(24)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .bottomActionBar {
            bottomButton("Show my recovery phrase", enabled: !words.isEmpty) { go(to: .reveal) }
        }
    }

    // Step 2: show the words.
    private var reveal: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // The words come right away: the step before gave the warning in full, and the box
                // under them has to be ticked for it.
                Text("Write these 24 words on paper, in order")
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if capture.isCaptured {
                    Label("Screen recording or mirroring is on. Stop it to see the words.", systemImage: "eye.slash")
                        .foregroundStyle(Palette.criticalText)
                        .card()
                } else {
                    LazyVGrid(columns: wordColumns, spacing: 6) {
                        ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                            HStack(spacing: 8) {
                                Text("\(index + 1)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: numberWidth, alignment: .trailing)
                                // Never wrapped or cut: a word written down wrong loses the wallet.
                                Text(word)
                                    .font(.body.monospaced())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 10)
                            .background(Color(uiColor: .secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("I wrote down all 24 words in order", isOn: $wroteDown)
                    Toggle("I understand: if I lose these words, my funds are lost forever and nobody can recover them", isOn: $understandsLoss)
                }
                .font(.subheadline)
                .toggleStyle(CheckboxToggleStyle())
            }
            .padding(24)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .bottomActionBar {
            bottomButton("Continue", enabled: wroteDown && understandsLoss,
                         hint: "Tick both boxes under the words to continue.") {
                answers = [:]
                go(to: .verify)
            }
        }
    }

    // Step 3: check three words.
    private var verify: some View {
        ScrollView {
            if capture.isCaptured {
                Label("Screen recording or mirroring is on. Stop it to continue.", systemImage: "eye.slash")
                    .foregroundStyle(Palette.criticalText)
                    .card()
                    .padding(24)
            } else {
                verifyContent
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .bottomActionBar {
            bottomButton("Create wallet", enabled: quizPassed && !capture.isCaptured,
                         hint: capture.isCaptured ? nil : "Pick the right word for each number to continue.") {
                create()
            }
        }
    }

    private var verifyContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Check your backup")
                    .font(.title2.bold())
                Text("Tap the right word for each number, using your paper.")
                    .foregroundStyle(.secondary)
            }
            ForEach(questions) { question in
                VStack(alignment: .leading, spacing: 10) {
                    Text("Word #\(question.position + 1)")
                        .font(.headline)
                    LazyVGrid(columns: wordColumns, spacing: 10) {
                        ForEach(question.options, id: \.self) { option in
                            WordChoice(word: option, selected: answers[question.position] == option) {
                                answers[question.position] = option
                            }
                        }
                    }
                    // Says which word is off once all are answered; the right one stays unsaid.
                    if allAnswered, answers[question.position] != words[question.position] {
                        Label("Word #\(question.position + 1) doesn't match your paper.", systemImage: "xmark.circle.fill")
                            .foregroundStyle(Palette.criticalText)
                            .font(.subheadline)
                    }
                }
            }
            if allAnswered && !quizPassed {
                Label("Some words don't match. Check your paper and try again.", systemImage: "xmark.circle.fill")
                    .foregroundStyle(Palette.criticalText)
                    .font(.subheadline)
            }
            Button("Show the words again") { go(to: .reveal) }
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .padding(24)
    }

    /// The step's main button. While it's off, `hint` says what turns it on, so a greyed-out button
    /// never leaves anyone guessing (the boxes it waits for may be scrolled out of sight).
    private func bottomButton(_ title: String, enabled: Bool, hint: String? = nil,
                              action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            if let hint, !enabled {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            Button(action: action) {
                Text(title)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .mainActionButton()
            .disabled(!enabled)
            .accessibilityHint(enabled ? "" : hint ?? "")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func go(to next: Step) {
        withSignerAnimation(reduceMotion) { step = next }
    }

    private func generate() {
        guard let generated = try? BIP39.generateMnemonic(wordCount: 24), generated.count == 24 else {
            model.errorMessage = "Could not generate a recovery phrase."
            return
        }
        words = generated
        // Three positions; the other choices are words from the same phrase, so the order matters.
        let positions = Array(generated.indices.shuffled().prefix(3)).sorted()
        questions = positions.map { position in
            let correct = generated[position]
            let others = Array(Set(generated).subtracting([correct]).shuffled().prefix(3))
            return Question(position: position, options: (others + [correct]).shuffled())
        }
        answers = [:]
    }

    /// New words after a screenshot of the old ones: they have to be written down again.
    private func remake() {
        generate()
        wroteDown = false
        understandsLoss = false
    }

    /// Leaves without a wallet. The words are dropped here, not kept for a later visit.
    private func discard() {
        words = []
        questions = []
        answers = [:]
        dismiss()
    }

    private func create() {
        do {
            // Keep the words if storing failed (for example, no device passcode).
            if model.addWallet(try KeyMaterial.fromMnemonic(words.joined(separator: " ")), phraseWords: words.count) {
                words = []
                questions = []
                answers = [:]
                onFinished()
            }
        } catch {
            model.errorMessage = entryErrorMessage(error)
        }
    }
}

private struct WordChoice: View {
    let word: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(word)
                .font(.body.monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .foregroundStyle(selected ? Palette.onAccent : Color.primary)
                .background(selected ? Color.accentColor : Color(uiColor: .tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The error from reading a recovery phrase or a private key, in words for the person entering it.
private func entryErrorMessage(_ error: Error) -> String {
    switch error {
    case let error as BIP39Error:
        switch error {
        case .invalidWordCount:
            return "A recovery phrase has 12, 15, 18, 21 or 24 words. Check that none is missing."
        case let .unknownWord(word):
            return "\"\(word)\" isn't a recovery phrase word. Check the spelling."
        default:
            return "These words don't form a valid phrase. Check the order and spelling."
        }
    case let error as KeyError:
        switch error {
        // The core names the 4032-byte form "expanded" in its reason.
        case let .invalidSecretKey(reason) where reason.contains("expanded"):
            return "This is the long form of a quantum-safe key. NEAR Signer needs its short form, the 32-byte seed."
        case .invalidSecretKey:
            return SecureKeyVault.supportsQuantumSafeKeys
                ? "That isn't a private key NEAR Signer can use. Copy the whole key, with ed25519: or ml-dsa-65: at the start, from your wallet's export."
                : "That isn't a private key NEAR Signer can use. Copy the whole key, with ed25519: at the start, from your wallet's export."
        case .mlDsaUnavailable:
            return "Quantum-safe keys need iOS 26 or newer."
        default:
            return error.description
        }
    default:
        return String(describing: error)
    }
}

// MARK: - Restore

struct RestoreWalletView: View {
    let model: AppModel
    var onFinished: () -> Void = {}
    @State private var phrase = ""
    @State private var pasted = PastedSecret()
    @FocusState private var focused: Bool
    @StateObject private var capture = ScreenCaptureMonitor()

    private var status: (ok: Bool, text: String) {
        let words = BIP39.normalize(phrase)
        if words.isEmpty { return (false, "Enter your 12 or 24 words, separated by spaces.") }
        if let unknown = words.first(where: { !BIP39.isWord($0) }) {
            return (false, "\"\(unknown)\" isn't a recovery phrase word. Check the spelling.")
        }
        guard [12, 15, 18, 21, 24].contains(words.count) else { return (false, "\(words.count) words so far.") }
        do {
            _ = try BIP39.validate(words)
            return (true, "Valid \(words.count)-word phrase.")
        } catch {
            return (false, "These words don't form a valid phrase. Check the order and spelling.")
        }
    }

    var body: some View {
        Form {
            Section {
                if capture.isCaptured {
                    Label("Screen recording or mirroring is on. Stop it to enter your recovery phrase.", systemImage: "eye.slash")
                        .foregroundStyle(Palette.criticalText)
                } else {
                    TextEditor(text: $phrase)
                        .frame(minHeight: 150)
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.asciiCapable)
                        .focused($focused)
                        .onChange(of: phrase) { old, new in pasted.textChanged(from: old, to: new) }
                }
            } header: {
                Text("Recovery Phrase")
            } footer: {
                Label(status.text, systemImage: status.ok ? "checkmark.circle.fill" : "info.circle")
                    .foregroundStyle(status.ok ? Color.accentColor : Color.secondary)
            }

            Section {} footer: {
                Text("Use the phrase from your Ledger or another NEAR wallet. It never leaves this phone. Keep your paper copy: erasing the iPhone or turning off its passcode destroys the key here, and without the phrase the funds are lost forever. Nobody can recover them.")
            }

            Section {
                DisclosureGroup("Phrase from near-cli-rs?") {
                    Text("Accounts that near-cli-rs creates from a phrase use the path m/44'/397'/0', which Ledger-compatible apps can't use. Import that account's private key instead, or add this phone's key to the account.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .bottomActionBar {
            Button {
                restore()
            } label: {
                Text("Restore wallet")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .mainActionButton()
            .disabled(!status.ok)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
        .navigationTitle("Restore wallet")
        .onDisappear { pasted.clear() }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focused = true }
    }

    private func restore() {
        // Whatever the outcome (a typo, a duplicate wallet), the pasted phrase leaves the pasteboard.
        defer { pasted.clear() }
        do {
            if model.addWallet(try KeyMaterial.fromMnemonic(phrase), phraseWords: BIP39.normalize(phrase).count) {
                phrase = ""
                onFinished()
            }
        } catch {
            model.errorMessage = entryErrorMessage(error)
        }
    }
}

// MARK: - Private key

struct ImportKeyView: View {
    let model: AppModel
    var onFinished: () -> Void = {}
    @State private var secret = ""
    @State private var pasted = PastedSecret()
    @StateObject private var capture = ScreenCaptureMonitor()

    /// Whether the text starts like a key this phone can read. The rest is checked on import.
    private var hasKeyPrefix: Bool {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("ed25519:") || (SecureKeyVault.supportsQuantumSafeKeys && trimmed.hasPrefix("ml-dsa-65:"))
    }

    var body: some View {
        Form {
            Section {
                if capture.isCaptured {
                    Label("Screen recording or mirroring is on. Stop it to enter the key.", systemImage: "eye.slash")
                        .foregroundStyle(Palette.criticalText)
                } else {
                    SecureField(SecureKeyVault.supportsQuantumSafeKeys ? "ed25519:… or ml-dsa-65:…" : "ed25519:…", text: $secret)
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: secret) { old, new in pasted.textChanged(from: old, to: new) }
                }
            } header: {
                Text("Private Key")
            } footer: {
                Text(SecureKeyVault.supportsQuantumSafeKeys
                    ? "For advanced users. A key from ~/.near-credentials or near-cli-rs export (ed25519:…), or the 32-byte seed of a quantum-safe key (ml-dsa-65:…), which then signs in software, not in the Secure Enclave. An imported key is a wallet with a single account. Keep a copy: erasing the iPhone or turning off its passcode destroys it here, and without a copy the funds are lost forever. Nobody can recover them."
                    : "For advanced users. A key from ~/.near-credentials or near-cli-rs export. An imported key is a wallet with a single account. Keep a copy: erasing the iPhone or turning off its passcode destroys it here, and without a copy the funds are lost forever. Nobody can recover them.")
            }
            Section {} footer: {
                if !secret.isEmpty, !hasKeyPrefix {
                    Label(SecureKeyVault.supportsQuantumSafeKeys
                        ? "A private key starts with ed25519: or ml-dsa-65:. Copy the whole key."
                        : "A private key starts with ed25519:. Copy the whole key.",
                        systemImage: "info.circle")
                }
            }
        }
        .bottomActionBar {
            Button {
                importKey()
            } label: {
                Text("Import key")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .mainActionButton()
            .disabled(!hasKeyPrefix)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
        .navigationTitle("Import private key")
        .onDisappear { pasted.clear() }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func importKey() {
        // Whatever the outcome (a typo, a duplicate wallet), the pasted key leaves the pasteboard.
        defer { pasted.clear() }
        do {
            if model.addWallet(try KeyMaterial.fromNearSecretKey(secret)) {
                secret = ""
                onFinished()
            }
        } catch {
            model.errorMessage = entryErrorMessage(error)
        }
    }
}

/// Clears the pasteboard after a secret was pasted into a field, if nothing was copied since.
/// It never reads the pasteboard: since iOS 16 a read asks the user for permission, and a refusal
/// would leave the secret there. A paste shows as the text growing by several characters at once
/// (dictation can look the same; clearing the pasteboard then is harmless).
struct PastedSecret {
    private var changeCount: Int?

    mutating func textChanged(from old: String, to new: String) {
        if new.count - old.count >= 8 { changeCount = UIPasteboard.general.changeCount }
    }

    mutating func clear() {
        if let changeCount, changeCount == UIPasteboard.general.changeCount { UIPasteboard.general.items = [] }
        changeCount = nil
    }
}
