import NearSignerCore
import SwiftUI

struct AccountDetailView: View {
    let model: AppModel
    let accountID: UUID

    var body: some View {
        if let owner = model.account(id: accountID) {
            AccountDetailContent(model: model, wallet: owner.wallet, account: owner.account)
        } else {
            ContentUnavailableView("Account removed", systemImage: "person.crop.circle.badge.xmark")
        }
    }
}

private struct AccountDetailContent: View {
    let model: AppModel
    let wallet: Wallet
    let account: Account
    @State private var showing: AddressKind = .name
    @State private var renaming = false
    @State private var draftName = ""
    @State private var editingAccountId = false
    @State private var draftAccountId = ""
    @State private var confirmRemove = false
    @State private var suggestionToUse: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// "NEAR name" is the on-chain name (alice.near); "nickname" is the label kept on this phone.
    enum AddressKind: String, CaseIterable, Identifiable {
        case name = "NEAR name"
        case address = "Address"
        case publicKey = "Key"

        var id: String { rawValue }
    }

    /// "NEAR name" only when the account has one.
    private var kinds: [AddressKind] {
        account.accountId == nil ? [.address, .publicKey] : AddressKind.allCases
    }

    private var selected: AddressKind {
        kinds.contains(showing) ? showing : kinds[0]
    }

    private var value: String {
        switch selected {
        case .name: return account.accountId ?? account.implicitAccountId
        case .address: return account.implicitAccountId
        case .publicKey: return account.publicKeyString
        }
    }

    private var explanation: String {
        switch selected {
        case .name:
            return "Your NEAR name. Others can send NEAR or tokens to it."
        case .address:
            return account.isQuantumSafe
                ? "Send NEAR to this address to start using the account. The first transaction you approve here activates it."
                : "Send NEAR to this address to start using the account."
        case .publicKey:
            return "To use an account you already have from this phone, add this public key to it."
        }
    }

    var body: some View {
        let suggestions = account.suggestedAccountIds(in: model.history)
        List {
            Section {
                VStack(spacing: 16) {
                    AccountAvatar(account: account, size: 64)
                    VStack(spacing: 4) {
                        Text(account.name)
                            .font(.title2.bold())
                        if model.wallets.wallets.count > 1 {
                            Text(wallet.name)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    kindPicker
                    QRCodeView(value: value)
                        .frame(maxWidth: 220)
                    // Copy and Share below give the exact value; selecting this text would also
                    // copy the invisible line-break points.
                    DataText(value)
                        .font(selected == .name ? .body.weight(.semibold) : .footnote.monospaced())
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        CopyButton(value: value)
                            .secondaryActionStyle()
                        ShareLink(item: value) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .secondaryActionStyle()
                    }
                    // In a List row a Label's icon is drawn at list-icon size and in the tint,
                    // while the glass button draws its text in black: the standard label, all
                    // in the tint, keeps icon and word matched.
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(Color.accentColor)
                    Text(explanation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section {
                Button {
                    draftAccountId = account.accountId ?? ""
                    editingAccountId = true
                } label: {
                    LabeledContent {
                        DataText(account.accountId ?? "Not set")
                            .foregroundStyle(account.accountId == nil ? Color.secondary : Color.primary)
                    } label: {
                        Label("NEAR name", systemImage: "at")
                    }
                }
                .foregroundStyle(Color.primary)
            } footer: {
                Text("If this key controls an account with a NEAR name such as alice.near, add the name. The phone is offline, so it can't check it.")
            }

            // The website asks for the account by this number, whatever its nickname here.
            if wallet.kind == .recoveryPhrase, let number = account.index, number > 0 {
                Section {
                    LabeledContent {
                        Text(verbatim: String(number))
                    } label: {
                        Label("Account number", systemImage: "number")
                    }
                } footer: {
                    Text("To connect this account, choose \(account.isQuantumSafe ? "Quantum-safe" : "Classic") and account number \(String(number)) on the website, then scan its code.")
                }
            }

            if !suggestions.isEmpty {
                Section {
                    // The whole row is the button: a small Use button alone is a hard target.
                    ForEach(suggestions, id: \.self) { accountId in
                        Button {
                            suggestionToUse = accountId
                        } label: {
                            HStack {
                                Label(accountId, systemImage: "person.crop.circle")
                                    .foregroundStyle(Color.primary)
                                Spacer()
                                Text("Use")
                                    .fontWeight(.semibold)
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Use \(accountId)")
                    }
                } header: {
                    Text("Seen in Requests You Approved")
                } footer: {
                    Text("Use a name only if you recognize it: an app can send a request in any account's name.")
                }
            }

            Section {
                Button {
                    draftName = account.name
                    renaming = true
                } label: {
                    LabeledContent {
                        Text(account.name)
                    } label: {
                        Label("Nickname", systemImage: "pencil")
                    }
                }
                .foregroundStyle(Color.primary)
                if wallet.accounts.count > 1 {
                    Button(role: .destructive) {
                        confirmRemove = true
                    } label: {
                        // The icon too: a list would draw it in the app's green.
                        Label {
                            Text("Remove from list")
                        } icon: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(Palette.criticalText)
                        }
                        .foregroundStyle(Palette.criticalText)
                    }
                }
            } footer: {
                if wallet.accounts.count > 1 {
                    Text("Only you see the nickname. Removing only hides the account on this phone. Its funds stay on NEAR, and you can add it again anytime.")
                } else {
                    Text("Only you see the nickname. It stays on this phone.")
                }
            }

            Section {
                switch wallet.kind {
                case .privateKey:
                    LabeledContent("Key", value: "Imported private key")
                case .secureEnclave:
                    LabeledContent("Key", value: "Phone-only key")
                case .recoveryPhrase:
                    LabeledContent("Derivation path") {
                        Text(account.path.description)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                    }
                }
                LabeledContent("Key type", value: account.isQuantumSafe ? "ML-DSA-65 (quantum-safe)" : "ed25519 (classic)")
            } header: {
                Text("Advanced")
            } footer: {
                if account.isQuantumSafe {
                    Text("The address is the key's universal account ID. On chain, an access key for it is stored as its hash (ml-dsa-65-hash:…).")
                } else {
                    Text("The address is the key's implicit account ID.")
                }
            }
        }
        .navigationTitle(account.name)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Nickname", isPresented: $renaming) {
            TextField("Nickname", text: $draftName)
            Button("Save") {
                // A blank name keeps the old one.
                if !draftName.trimmingCharacters(in: .whitespaces).isEmpty {
                    model.renameAccount(account.id, to: draftName)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("NEAR name", isPresented: $editingAccountId) {
            TextField("alice.near", text: $draftAccountId)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Save") { model.setAccountId(account.id, to: draftAccountId) }
            if account.accountId != nil {
                Button("Remove name", role: .destructive) { model.setAccountId(account.id, to: nil) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The NEAR name of the account this key controls.")
        }
        .alert("Use \(suggestionToUse ?? "")?", isPresented: Binding(
            get: { suggestionToUse != nil }, set: { if !$0 { suggestionToUse = nil } }
        )) {
            Button("Use as NEAR name") {
                if let name = suggestionToUse { model.setAccountId(account.id, to: name) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only if you know this key controls \(suggestionToUse ?? "it"). The name becomes the address shown for receiving funds, and funds sent to a wrong name go to someone else.")
        }
        .confirmationDialog("Remove \(account.name) from the list?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                dismiss()
                model.removeAccount(account.id)
            }
        } message: {
            Text("You can add it again later. Its funds are not affected.")
        }
    }

    /// Segments while their labels fit; a menu at the largest text sizes, where they would be cut.
    @ViewBuilder
    private var kindPicker: some View {
        let picker = Picker("Show", selection: Binding(get: { selected }, set: { showing = $0 })) {
            ForEach(kinds) { kind in
                Text(kind.rawValue).tag(kind)
            }
        }
        if dynamicTypeSize >= .xxLarge {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.segmented)
        }
    }
}

struct AddAccountView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// Quantum-safe first where the wallet and the system allow it.
    @State private var keyType: KeyType = SecureKeyVault.supportsQuantumSafeKeys ? .mlDsa65 : .ed25519
    @State private var useCustomPath = false
    @State private var pathText = ""
    @State private var working = false

    /// Accounts of the active wallet, where the new account goes.
    private var book: AccountBook { model.activeWallet?.book ?? AccountBook() }

    /// Quantum-safe accounts come from the recovery phrase (NEP-649) and need iOS 26 (CryptoKit's
    /// ML-DSA-65).
    private var quantumSafeAllowed: Bool {
        (model.activeWallet?.canHaveQuantumSafeAccounts ?? false) && SecureKeyVault.supportsQuantumSafeKeys
    }

    /// The type actually used: quantum-safe only where allowed.
    private var chosenType: KeyType { quantumSafeAllowed ? keyType : .ed25519 }

    private var customPath: BIP32Path? {
        guard let path = BIP32Path(pathText, keyType: chosenType), AccountBook.isValidAccountPath(path) else { return nil }
        return path
    }

    private var path: BIP32Path? {
        guard useCustomPath else { return book.nextStandardPath(keyType: chosenType) }
        guard let customPath, book.account(for: customPath) == nil else { return nil }
        return customPath
    }

    private var customPathMessage: String {
        guard !pathText.isEmpty else { return "Enter 5 hardened levels, such as m/44'/397'/0'/0'/1'." }
        guard let customPath else { return "That isn't a valid path. Use 5 hardened levels, such as m/44'/397'/0'/0'/1'." }
        if book.account(for: customPath) != nil { return "You already have an account of this type with this path." }
        return "This path is valid."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AccountTypeOption(
                        symbol: "lock.shield.fill", title: "Quantum-safe",
                        detail: "Protected against future quantum computers. Its address starts with 0u.",
                        badge: "Recommended", selected: chosenType == .mlDsa65, enabled: quantumSafeAllowed
                    ) { keyType = .mlDsa65 }
                    AccountTypeOption(
                        symbol: "key.fill", title: "Classic",
                        detail: "Works with every NEAR app, wallet and Ledger tool.",
                        badge: nil, selected: chosenType == .ed25519, enabled: true
                    ) { keyType = .ed25519 }
                } header: {
                    Text("Account type")
                } footer: {
                    Text(typeFooter)
                }

                Section {
                    TextField(path.map(AccountBook.defaultName(for:)) ?? "Nickname", text: $name)
                } header: {
                    Text("Nickname")
                } footer: {
                    Text("Only you see the nickname. It stays on this phone.")
                }

                Section {
                    Toggle("Custom derivation path", isOn: $useCustomPath)
                    if useCustomPath {
                        TextField("m/44'/397'/0'/0'/1'", text: $pathText)
                            .font(.body.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                } header: {
                    Text("Advanced")
                } footer: {
                    if useCustomPath {
                        Text(customPathMessage)
                    } else {
                        Text("Leave this off unless another wallet gave you a specific path.")
                    }
                }
            }
            .navigationTitle("New account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if working {
                        ProgressView()
                    } else {
                        Button("Add") { add() }
                            .disabled(path == nil)
                    }
                }
            }
            .interactiveDismissDisabled(working)
        }
    }

    /// One plain sentence about the choice, or why quantum-safe isn't available.
    private var typeFooter: String {
        if !SecureKeyVault.supportsQuantumSafeKeys { return "Quantum-safe accounts need iOS 26 or newer." }
        if !(model.activeWallet?.canHaveQuantumSafeAccounts ?? false) {
            return "Quantum-safe accounts come from a recovery phrase; this wallet holds a single key."
        }
        if chosenType == .mlDsa65, model.activeWallet?.hasShortPhrase == true {
            return "Your recovery phrase backs it up. A 12-word phrase makes it only as strong as 12 words; new wallets use 24."
        }
        return chosenType == .mlDsa65
            ? "Your recovery phrase backs it up. Send NEAR to its address to create it; apps that only know Ledger keys can't use it yet."
            : "Your recovery phrase backs it up, as on a Ledger."
    }

    private func add() {
        guard let path else { return }
        working = true
        Task { @MainActor in
            let added = await model.addAccount(name: name, path: path)
            working = false
            if added { dismiss() }
        }
    }
}

/// One choice of a list of options: a symbol, a title with an optional tag, one line under it, and
/// a check mark when chosen. The whole row is the button.
struct AccountTypeOption: View {
    let symbol: String
    let title: String
    let detail: String
    let badge: String?
    let selected: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: RowColumns.spacing) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(enabled ? Color.accentColor : Color.secondary)
                    .frame(width: RowColumns.tile, height: RowColumns.tile)
                    .background((enabled ? Color.accentColor : Color.secondary).opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.body.weight(.semibold))
                        if let badge, enabled {
                            Text(badge)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .foregroundStyle(Color.accentColor)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.5))
            }
            .padding(.vertical, 4)
            .rowSeparator(after: RowColumns.tile)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.primary : Color.secondary)
        .disabled(!enabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
