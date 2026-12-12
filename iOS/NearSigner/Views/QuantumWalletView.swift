import NearSignerCore
import SwiftUI

/// Makes a phone-only key wallet: an ML-DSA-65 key the Secure Enclave generates and keeps, with no
/// recovery phrase. Says what that means before the key exists. The screens call it a "phone-only
/// key" that "can't be backed up"; the technical names stay out of the way.
struct QuantumWalletView: View {
    let model: AppModel
    /// Called after the wallet was added (closes the Add wallet sheet).
    var onFinished: () -> Void = {}

    @State private var understandsNoPhrase = false
    @State private var keepsAnotherKey = false
    @State private var creating = false

    /// ML-DSA-65 in the Secure Enclave came with iOS 26; older systems can read about it only.
    private let supported = SecureKeyVault.supportsQuantumSafeKeys

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.tint)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                    .accessibilityHidden(true)
                Text("A key that never leaves this phone")
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                if !supported {
                    WarningCard(text: "Phone-only keys need iOS 26 or newer. Update this iPhone to create one; recovery-phrase and imported-key wallets work as before.")
                }
                Text("Your recovery phrase already gives you a quantum-safe account that the phrase backs up. A phone-only key is for people who want one with no backup at all, held by the phone's security chip.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 16) {
                    point("cpu", "Made in the security chip",
                          "The phone's security chip makes a quantum-safe key and keeps it. The key never leaves the chip, not even to this app: signing happens inside it, after \(SecureKeyVault.biometryName).")
                    point("person.text.rectangle", "Its own NEAR account",
                          "The key comes with its own address, starting with 0u. Send NEAR to it to start using the account; the first transaction you approve here activates it. To use the key with an account you already have, add its public key to that account.")
                    point("qrcode.viewfinder", "Camera and Bluetooth",
                          "Computers reach it with QR codes (Scan Code), or over Bluetooth in Ledger Mode, like any account here. Apps and tools that only know Ledger keys can't use it.")
                    point("exclamationmark.triangle", "Can't be backed up",
                          "There is nothing to write down and nothing to export. If this phone is lost, reset or replaced, the key is gone with it. Keep another key on any account that matters.")
                }
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: $understandsNoPhrase) {
                        Text("I understand this key exists only on this phone and has no recovery phrase: losing the phone loses the key, and no one can recover it.")
                            .font(.subheadline)
                    }
                    Toggle(isOn: $keepsAnotherKey) {
                        Text("I'll keep another key on any account that matters.")
                            .font(.subheadline)
                    }
                }
                .toggleStyle(CheckboxToggleStyle())
                #if targetEnvironment(simulator)
                Text("The iOS Simulator has no Secure Enclave: a software key stands in. Use test funds only.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                #endif
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .navigationTitle("Phone-only key")
        .navigationBarTitleDisplayMode(.inline)
        .bottomActionBar {
            Button {
                create()
            } label: {
                Group {
                    if creating {
                        ProgressView()
                    } else {
                        Text("Create phone-only key")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .mainActionButton()
            .disabled(!supported || !understandsNoPhrase || !keepsAnotherKey || creating)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func create() {
        creating = true
        Task { @MainActor in
            // The chip makes the key on the main thread: a moment first, so the spinner is drawn.
            try? await Task.sleep(for: .milliseconds(100))
            let added = model.addQuantumSafeWallet()
            creating = false
            if added { onFinished() }
        }
    }
}

/// A toggle drawn as a checkbox with its label beside it. VoiceOver hears a checkbox: the label,
/// then checked or unchecked.
struct CheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(configuration.isOn ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                configuration.label
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "Checked" : "Unchecked")
    }
}
