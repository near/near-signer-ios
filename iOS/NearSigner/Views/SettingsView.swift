import NearSignerCore
import SwiftUI

/// Pushed from Home.
struct SettingsView: View {
    let model: AppModel
    @State private var confirmErase = false
    @State private var confirmClear = false
    @State private var showGuide = false

    private var securityDone: Int { model.securityItems.filter(\.done).count }

    var body: some View {
        Form {
            // What matters most first: the wallets and how safe they are, then how computers
            // connect, then how the app looks.
            Section {
                NavigationLink {
                    WalletListView(model: model)
                } label: {
                    LabeledContent {
                        Text(String(model.wallets.wallets.count))
                    } label: {
                        Label("Wallets", systemImage: "wallet.pass")
                    }
                }
                NavigationLink {
                    SecurityView(model: model)
                } label: {
                    LabeledContent {
                        Text("\(securityDone) of \(model.securityItems.count)")
                    } label: {
                        Label("Security checklist", systemImage: model.securityComplete ? "checkmark.shield" : "exclamationmark.shield")
                    }
                }
                NavigationLink {
                    AdvancedSettingsView(model: model)
                } label: {
                    Label("Advanced", systemImage: "slider.horizontal.3")
                }
            }

            Section {
                Toggle(isOn: Binding(get: { model.appLockEnabled },
                                     set: { value in Task { await model.setAppLock(value) } })) {
                    Label("Lock app", systemImage: SecureKeyVault.biometrySymbol)
                }
            } header: {
                Text("Security")
            } footer: {
                Text("Asks for \(SecureKeyVault.biometryName == "Passcode" ? "your passcode" : "\(SecureKeyVault.biometryName) or your passcode") each time you open NEAR Signer. Computers can't connect until it's unlocked.")
            }

            Section {
                Toggle(isOn: Binding(get: { model.bluetoothEnabled }, set: { model.setBluetoothEnabled($0) })) {
                    Label("Ledger Mode", systemImage: "antenna.radiowaves.left.and.right")
                }
                Button {
                    showGuide = true
                } label: {
                    Label("How to connect", systemImage: "questionmark.circle")
                }
            } header: {
                Text("Connection")
            } footer: {
                Text("For apps that ask for a Ledger: your computer finds this phone over Bluetooth while NEAR Signer is open. Scanning codes works without it.")
            }

            Section("Appearance") {
                Picker("Appearance", selection: Binding(get: { model.appearance }, set: { model.setAppearance($0) })) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Button(HistoryDeletion.action, role: .destructive) { confirmClear = true }
                    .disabled(model.history.isEmpty)
            } footer: {
                Text("Your accounts aren't affected.")
            }

            Section {
                Button("Remove all wallets from this phone", role: .destructive) { confirmErase = true }
            } footer: {
                Text("Deletes every key from this phone. Wallets can be restored later from their recovery phrases. To remove a single wallet, use Wallets.")
            }

            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                LabeledContent("Works with", value: "Apps that show a QR code, or support Ledger")
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $showGuide) {
            ConnectGuideView(ledgerMode: Binding(get: { model.bluetoothEnabled }, set: { model.setBluetoothEnabled($0) }))
        }
        .alert("Remove all wallets?", isPresented: $confirmErase) {
            Button("Remove all", role: .destructive) { Task { await model.removeAllWallets() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Without every recovery phrase (or a copy of each imported key), the funds in these wallets are lost forever: nobody can recover them.")
        }
        .confirmationDialog(HistoryDeletion.title, isPresented: $confirmClear, titleVisibility: .visible) {
            Button(HistoryDeletion.action, role: .destructive) { model.clearHistory() }
        } message: {
            Text(HistoryDeletion.message)
        }
    }
}

struct AdvancedSettingsView: View {
    let model: AppModel
    @State private var confirmStrict = false

    private var strictName: String { SecureKeyVault.strictName }
    private var biometry: String { SecureKeyVault.strictBiometryName }

    private var appVersion: String {
        NearAPDU.reportedAppVersion.map(String.init).joined(separator: ".")
    }

    var body: some View {
        Form {
            Section {
                Toggle("Require pairing", isOn: Binding(
                    get: { model.requirePairing }, set: { value in Task { await model.setRequirePairing(value) } }))
            } footer: {
                Text("Pairing encrypts the Bluetooth link. Turn it off only if your computer can't pair.")
            }

            Section {
                Toggle("Share known addresses automatically", isOn: Binding(
                    get: { model.autoSharePublicKeys }, set: { value in Task { await model.setAutoSharePublicKeys(value) } }))
            } footer: {
                Text("A computer asks before it gets an account's address for the first time. With this on, it can read that address again without asking. Signing always asks.")
            }

            Section {
                // Turning it on can lock the wallets for good, so it's confirmed first.
                Toggle(strictName, isOn: Binding(
                    get: { model.strictBiometrics },
                    set: { value in
                        if value {
                            confirmStrict = true
                        } else {
                            Task { await model.setStrictBiometrics(false) }
                        }
                    }
                ))
            } footer: {
                Text("Only \(biometry), not the passcode, can sign or weaken security settings, so someone who learns your passcode can't use the wallet. If your \(biometry) changes, the wallets stop working and must be restored from their recovery phrases. A phone-only key keeps the setting it was created with.")
            }

            Section("Compatibility") {
                LabeledContent("Bluetooth name", value: BLEPeripheral.localName)
                LabeledContent("Emulates", value: "Ledger Nano X")
                LabeledContent("NEAR app version", value: appVersion)
                #if targetEnvironment(simulator)
                LabeledContent("Simulator bridge", value: "127.0.0.1:\(SimulatorBridge.port)")
                #endif
            }
        }
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Turn on \(strictName)?", isPresented: $confirmStrict) {
            Button("Turn On", role: .destructive) { Task { await model.setStrictBiometrics(true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only \(biometry) will sign. If your \(biometry) changes (for example, if it's set up again), these wallets stop working for good, and only their recovery phrases bring them back. Turn this on only if you have every recovery phrase, and a copy of each imported key.")
        }
    }
}

extension SecureKeyVault {
    /// The biometry Strict mode accepts: Face ID, Touch ID or Optic ID, named for this iPhone
    /// ("Face ID" when it has none set up).
    static var strictBiometryName: String { biometryName == "Passcode" ? "Face ID" : biometryName }

    /// "Strict Face ID", or the same with this iPhone's biometry.
    static var strictName: String { "Strict \(strictBiometryName)" }
}

struct SecurityView: View {
    let model: AppModel

    var body: some View {
        List {
            Section {
                ForEach(model.securityItems) { item in
                    ChecklistRow(symbol: item.done ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                                 tint: item.done ? .accentColor : .orange, title: item.title, text: item.detail)
                        // VoiceOver says what the mark shows.
                        .accessibilityValue(item.done ? "Done" : "Not done")
                }
            } footer: {
                Text("Bluetooth keeps working in Airplane Mode. NEAR Signer never needs the internet. Turning off the iPhone passcode or erasing the iPhone destroys the keys on this phone: keep every recovery phrase. Deleting the app doesn't remove them; use Remove all wallets from this phone.")
            }

            Section {
                ChecklistRow(symbol: "lock.shield", title: "Turn on Lockdown Mode",
                             text: "Settings › Privacy & Security › Lockdown Mode.")
                ChecklistRow(symbol: "icloud.slash", title: "Keep the phone to itself",
                             text: "Sign out of iCloud and remove apps you don't need.")
                ChecklistRow(symbol: "hand.raised", title: "Use Guided Access",
                             text: "Keeps NEAR Signer on screen. Settings › Accessibility › Guided Access.")
            } header: {
                Text("For a Dedicated Signing Phone")
            }
        }
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A symbol level with the title, and what to do under it: the same in both of Security's lists.
private struct ChecklistRow: View {
    let symbol: String
    var tint: Color = .accentColor
    let title: String
    let text: String
    /// The size of `.body`, and the symbol's column, which grow with the text size setting.
    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 17
    @ScaledMetric(relativeTo: .title3) private var column: CGFloat = RowColumns.symbol

    var body: some View {
        HStack(alignment: .firstLineCenter, spacing: RowColumns.spacing) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: column)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .firstLineCenter(fontSize: fontSize)
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .rowSeparator(after: column)
        .accessibilityElement(children: .combine)
    }
}
