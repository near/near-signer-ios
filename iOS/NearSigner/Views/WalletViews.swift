import NearSignerCore
import SwiftUI

/// Lists the wallets (recovery phrases, imported keys, phone-only keys). Tapping one makes it
/// the wallet computers connect to.
struct WalletsView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WalletListView(model: model, close: { dismiss() })
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        CloseButton { dismiss() }
                    }
                }
        }
    }
}

/// The list itself: in a sheet from the wallet's name, or pushed from Settings.
struct WalletListView: View {
    let model: AppModel
    /// Closes the sheet the list is in; nil where it was pushed, and goes back.
    var close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var renaming: Wallet?
    @State private var draftName = ""
    @State private var removing: Wallet?

    var body: some View {
        List {
            Section {
                ForEach(model.wallets.wallets) { wallet in
                    HStack(spacing: 12) {
                        Button {
                            model.setActiveWallet(wallet.id)
                            leave()
                        } label: {
                            WalletRow(wallet: wallet, isActive: wallet.id == model.activeWallet?.id)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Color.primary)

                        Menu {
                            Button("Rename", systemImage: "pencil") {
                                draftName = wallet.name
                                renaming = wallet
                            }
                            Button("Remove from this phone", systemImage: "trash", role: .destructive) {
                                removing = wallet
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Options for \(wallet.name)")
                    }
                    .rowSeparator(after: RowColumns.tile)
                }
            } footer: {
                Text("Computers connect to the selected wallet. Each recovery phrase, private key or phone-only key is a separate wallet.")
            }

            Section {
                NavigationLink {
                    AddWalletView(model: model, onFinished: { leave() })
                } label: {
                    Label("Add wallet", systemImage: "plus.circle.fill")
                        .labelStyle(.tileRow)
                }
            }
        }
        .navigationTitle("Wallets")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Rename wallet", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        )) {
            TextField("Name", text: $draftName)
            Button("Save") {
                if let wallet = renaming, !draftName.trimmingCharacters(in: .whitespaces).isEmpty {
                    model.renameWallet(wallet.id, to: draftName)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(removing.map { "Remove \($0.name)?" } ?? "", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        )) {
            Button("Remove", role: .destructive) {
                guard let wallet = removing else { return }
                Task {
                    if await !model.removeWallet(wallet.id) { leave() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removing.map { Self.removalWarning(for: $0) } ?? "")
        }
    }

    /// Once a wallet was chosen or added.
    private func leave() {
        if let close { close() } else { dismiss() }
    }

    /// What removing a wallet destroys, true to its kind: a phone-only key has no copy anywhere.
    private static func removalWarning(for wallet: Wallet) -> String {
        switch wallet.kind {
        case .recoveryPhrase:
            return "Its key is deleted from this phone. Without the recovery phrase, the funds are lost forever: nobody can recover them."
        case .privateKey:
            return "The private key is deleted from this phone. Without a copy of it, the funds are lost forever: nobody can recover them."
        case .secureEnclave:
            return "This key exists only on this phone and can't be backed up. Removing it destroys it for good: any account that only this key controls, and its funds, are lost forever."
        }
    }
}

struct WalletRow: View {
    let wallet: Wallet
    let isActive: Bool

    private var subtitle: String {
        let accounts = wallet.accounts.count == 1 ? "1 account" : "\(wallet.accounts.count) accounts"
        switch wallet.kind {
        case .recoveryPhrase: return "Recovery phrase · \(accounts)"
        case .privateKey: return wallet.singleKeyType == .mlDsa65 ? "Quantum-safe private key" : "Private key"
        case .secureEnclave: return "Phone-only key · can't be backed up"
        }
    }

    private var symbol: String {
        switch wallet.kind {
        case .recoveryPhrase: return "list.bullet.rectangle.portrait.fill"
        case .privateKey: return "key.fill"
        case .secureEnclave: return "lock.shield.fill"
        }
    }

    var body: some View {
        HStack(spacing: RowColumns.spacing) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: RowColumns.tile, height: RowColumns.tile)
                .background(Color.accentColor.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            // Inside a button's label text centers by default; a wrapped subtitle must stay left.
            VStack(alignment: .leading, spacing: 2) {
                Text(wallet.name)
                    .font(.body.weight(.semibold))
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if isActive {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("Selected")
            }
        }
        .padding(.vertical, 2)
    }
}

/// The three ways to add a wallet, reusing the onboarding screens.
struct AddWalletView: View {
    let model: AppModel
    let onFinished: () -> Void

    var body: some View {
        List {
            Section {
                NavigationLink {
                    CreateWalletView(model: model, onFinished: onFinished)
                } label: {
                    Label("Create a new wallet", systemImage: "sparkles")
                }
                NavigationLink {
                    RestoreWalletView(model: model, onFinished: onFinished)
                } label: {
                    Label("Restore with a recovery phrase", systemImage: "list.bullet.rectangle.portrait")
                }
            } footer: {
                Text("Each wallet has its own accounts (a new wallet's recovery phrase gives a classic and a quantum-safe account). You can switch between wallets at any time.")
            }
            Section {
                NavigationLink {
                    ImportKeyView(model: model, onFinished: onFinished)
                } label: {
                    Label("Import a private key", systemImage: "key")
                }
                NavigationLink {
                    QuantumWalletView(model: model, onFinished: onFinished)
                } label: {
                    Label("Phone-only key", systemImage: "lock.shield")
                }
                .disabled(!SecureKeyVault.supportsQuantumSafeKeys)
            } header: {
                Text("Advanced")
            } footer: {
                Text(SecureKeyVault.supportsQuantumSafeKeys
                    ? "A private key from another wallet or tool. Or a phone-only key: a quantum-safe key the phone's security chip makes and keeps, which can't be backed up."
                    : "A private key from another wallet or tool. Or a phone-only key: a quantum-safe key the phone's security chip makes and keeps, which can't be backed up. Phone-only keys need iOS 26 or newer.")
            }
        }
        .navigationTitle("Add wallet")
        .navigationBarTitleDisplayMode(.inline)
    }
}
