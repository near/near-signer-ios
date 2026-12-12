import NearSignerCore
import SwiftUI
import UIKit

struct HomeView: View {
    let model: AppModel
    @State private var sheet: Sheet?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// "Face ID", "Touch ID", or "your passcode" on a phone without biometrics.
    private var confirmWith: String {
        SecureKeyVault.hasBiometrics ? SecureKeyVault.biometryName : "your passcode"
    }

    /// Opens a history entry. Account rows already navigate by plain UUID.
    private struct RecordLink: Hashable {
        let id: UUID
    }

    enum Sheet: String, Identifiable {
        case addAccount
        case guide
        case intro
        case scan
        case security
        case wallets

        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            List {
                // The wallet's name is the title and the wallet switcher: a large title can't
                // carry a menu on iOS 26, so this header draws it.
                Section {} header: {
                    WalletTitleMenu(model: model, manage: { sheet = .wallets })
                }

                // What's left of the security checklist, in words; gone once it's all done.
                if !model.securityComplete {
                    Section {
                        Button {
                            sheet = .security
                        } label: {
                            SecurityReminderRow(stepsLeft: model.securityItems.filter { !$0.done }.count)
                        }
                        .foregroundStyle(.primary)
                    }
                }

                // The camera first: it needs no radio (README "Camera transfer").
                Section {
                    ScanCard(showGuide: { sheet = .guide }) {
                        model.startCameraTransfer()
                        sheet = .scan
                    }
                }

                // Ledger Mode is turned on from How to connect or Settings; here only while it's on.
                if model.bluetoothEnabled {
                    Section {
                        ConnectionCard(state: model.connection,
                                       showGuide: { sheet = .guide },
                                       enableBluetooth: { model.setBluetoothEnabled(true) })
                        Button("Turn Off Ledger Mode") { setLedgerMode(false) }
                    } header: {
                        Text("Ledger Mode")
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }

                if let result = model.lastResult {
                    Section {
                        NavigationLink(value: RecordLink(id: result.id)) {
                            LastResultRow(record: result, onDismiss: { model.dismissLastResult() })
                        }
                    }
                } else if let last = model.history.first {
                    Section {
                        NavigationLink(value: RecordLink(id: last.id)) {
                            HistoryRow(record: last, accountName: model.accountLabel(for: last))
                        }
                    } header: {
                        Text("Last request")
                    }
                }

                Section {
                    ForEach(model.accounts) { account in
                        NavigationLink(value: account.id) {
                            AccountRow(account: account)
                        }
                    }
                    if model.canAddAccounts {
                        Button {
                            sheet = .addAccount
                        } label: {
                            Label("Add account", systemImage: "plus.circle.fill")
                        }
                    }
                } header: {
                    Text("Accounts")
                } footer: {
                    if model.accounts.isEmpty {
                        Text("Add Account 1 to see its address. You'll confirm with \(confirmWith).")
                    } else if model.wallets.wallets.count > 1 {
                        Text("Computers connect to \(model.activeWallet?.name ?? "this wallet"). Tap the wallet name to switch.")
                    }
                }

                #if DEBUG
                Section {
                    Menu {
                        ForEach(AppModel.DemoRequest.allCases) { demo in
                            Button(demo.rawValue) { model.simulateIncomingRequest(demo) }
                        }
                    } label: {
                        Label("Simulate a request", systemImage: "wand.and.stars")
                    }
                } footer: {
                    Text("Debug builds only.")
                }
                #endif
            }
            .navigationTitle(model.activeWallet?.name ?? "NEAR Signer")
            .navigationDestination(for: UUID.self) { id in
                AccountDetailView(model: model, accountID: id)
            }
            .navigationDestination(for: RecordLink.self) { link in
                if let record = model.history.first(where: { $0.id == link.id })
                    ?? model.lastResult.flatMap({ $0.id == link.id ? $0 : nil }) {
                    HistoryDetailView(model: model, record: record)
                }
            }
            // The header above is the title; the bar stays hidden here and appears on the
            // screens pushed from it.
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: model.showConnectIntro, initial: true) { _, show in
                guard show else { return }
                model.showConnectIntro = false
                sheet = .intro
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .addAccount:
                    AddAccountView(model: model)
                case .wallets:
                    WalletsView(model: model)
                case .guide:
                    ConnectGuideView(ledgerMode: ledgerModeBinding)
                case .intro:
                    ConnectIntroView()
                case .scan:
                    ScanView(model: model)
                case .security:
                    NavigationStack {
                        SecurityView(model: model)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    CloseButton { self.sheet = nil }
                                }
                            }
                    }
                }
            }
        }
    }
}

extension HomeView {
    private func setLedgerMode(_ on: Bool) {
        withSignerAnimation(reduceMotion) { model.setBluetoothEnabled(on) }
    }

    private var ledgerModeBinding: Binding<Bool> {
        Binding(get: { model.bluetoothEnabled }, set: { setLedgerMode($0) })
    }
}

/// The home screen's title, "Wallet 1 ⌄": tapping it lists the wallets to switch to.
struct WalletTitleMenu: View {
    let model: AppModel
    let manage: () -> Void

    var body: some View {
        Menu {
            ForEach(model.wallets.wallets) { wallet in
                Button {
                    model.setActiveWallet(wallet.id)
                } label: {
                    if wallet.id == model.activeWallet?.id {
                        Label(wallet.name, systemImage: "checkmark")
                    } else {
                        Text(wallet.name)
                    }
                }
            }
            Divider()
            Button(action: manage) {
                Label("Manage Wallets…", systemImage: "wallet.pass")
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.activeWallet?.name ?? "NEAR Signer")
                    .font(.largeTitle.bold())
                    .lineLimit(2)
                Image(systemName: "chevron.down")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        // Black like a title, not tinted like a button; level with where the system draws one.
        .tint(.primary)
        .textCase(nil)
        .padding(.leading, -20)
        .padding(.bottom, -8)
        .accessibilityLabel("\(model.activeWallet?.name ?? "NEAR Signer"), wallet")
        .accessibilityHint("Switches between wallets.")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Home's reminder of the security checklist: what's left, in one line.
struct SecurityReminderRow: View {
    let stepsLeft: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title3)
                .foregroundStyle(.orange)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Finish securing your wallet")
                    .font(.subheadline.weight(.semibold))
                Text(stepsLeft == 1 ? "1 step left" : "\(stepsLeft) steps left")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the security checklist.")
    }
}

// MARK: - Connection

extension ConnectionState {
    var title: String {
        switch self {
        case .starting: return "Starting…"
        case .disabled: return "Ledger Mode is off"
        case .needsPermission: return "Allow Bluetooth"
        case .bluetoothOff: return "Bluetooth is off"
        case .unsupported: return "Bluetooth unavailable"
        case .waiting: return "Waiting for a Ledger app"
        case let .connected(count): return count == 1 ? "Computer connected" : "\(count) computers connected"
        case let .simulator(count): return count == 0 ? "Simulator mode" : "Test host connected"
        case .failed: return "Bluetooth problem"
        }
    }

    var message: String {
        switch self {
        case .starting: return "Getting Bluetooth ready."
        case .disabled: return "Apps that ask for a Ledger can't reach this phone until you turn it on."
        case .needsPermission: return "NEAR Signer uses Bluetooth to talk to your computer."
        case .bluetoothOff: return "Turn on Bluetooth in Control Center. It works in Airplane Mode too."
        case .unsupported: return "This device can't act as a Bluetooth accessory."
        case .waiting: return "On your computer, choose Ledger in the app, then NEAR Signer in the Bluetooth list. Keep this screen open."
        case .connected: return "Requests to sign will appear here."
        case .simulator: return "The Simulator has no Bluetooth. Test hosts on this Mac connect to 127.0.0.1:9999."
        case let .failed(message): return message
        }
    }

    var symbol: String {
        switch self {
        case .starting, .waiting: return "antenna.radiowaves.left.and.right"
        case .disabled, .needsPermission, .bluetoothOff, .unsupported: return "antenna.radiowaves.left.and.right.slash"
        case .connected: return "checkmark.circle.fill"
        case .simulator: return "desktopcomputer"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .starting, .disabled: return .secondary
        case .needsPermission, .bluetoothOff: return .orange
        case .unsupported, .failed: return .red
        case .waiting: return .accentColor
        case .connected: return .green
        case .simulator: return .purple
        }
    }
}

struct ConnectionIcon: View {
    let state: ConnectionState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: state.symbol)
            .foregroundStyle(state.tint)
            .symbolEffect(.pulse, options: .repeating, isActive: state.isWaiting && !reduceMotion)
    }
}

struct ConnectionCard: View {
    let state: ConnectionState
    let showGuide: () -> Void
    let enableBluetooth: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ConnectionIcon(state: state)
                .font(.title2)
                .frame(width: 48, height: 48)
                .background(state.tint.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(state.title)
                    .font(.headline)
                Text(state.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                action
                    .padding(.top, 6)
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var action: some View {
        switch state {
        case .needsPermission:
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .prominentActionStyle()
        case .disabled:
            Button("Turn On", action: enableBluetooth)
                .prominentActionStyle()
        case .waiting, .simulator:
            Button("How to connect", action: showGuide)
                .secondaryActionStyle()
        default:
            EmptyView()
        }
    }
}

// MARK: - Scan

/// The home screen's first card: what to do on the computer, and one big button.
struct ScanCard: View {
    let showGuide: () -> Void
    let scan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Connect your computer")
                    .font(.headline)
                Text("Choose NEAR Signer on the website, then scan its code.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: scan) {
                Label("Scan Code", systemImage: "camera.viewfinder")
                    .font(.headline)
                    // In a List row the icon takes the accent tint, green on the green button:
                    // invisible, yet still taking room and pushing the text off center.
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
            }
            .mainActionButton()
            Button("How to connect", action: showGuide)
                .font(.subheadline)
                .frame(maxWidth: .infinity)
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Rows

struct LastResultRow: View {
    let record: HistoryRecord
    let onDismiss: () -> Void

    /// A camera answer reaches the computer only if its camera read the code, which the phone
    /// can't know.
    private var viaCamera: Bool { record.transport == "Camera" }

    private var headline: String {
        switch record.outcome {
        case .approved:
            if viaCamera {
                return record.kind == .publicKey ? "Address shown as a code" : "Signed. Answer shown as a code"
            }
            return record.kind == .publicKey ? "Address shared with your computer" : "Signed and sent to your computer"
        case .rejected:
            return "Request rejected"
        case .failed:
            return "Request failed"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: record.outcome.symbol)
                .font(.title2)
                .foregroundStyle(record.outcome.color)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(headline)
                    .font(.subheadline.weight(.semibold))
                DataText(record.title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if record.outcome == .failed, let reason = record.failureReason {
                    DataText(reason)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    // A plain gray: `.secondary` inside a button is a shade of the green tint.
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .frame(width: 28, height: 28)
                    .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    // A small circle, with room around it to tap.
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            // Borderless, so the button keeps its own taps inside the row's NavigationLink.
            .buttonStyle(.borderless)
            .accessibilityLabel("Dismiss")
        }
        .accessibilityAction(named: "Dismiss", onDismiss)
    }
}

struct AccountRow: View {
    let account: Account

    var body: some View {
        HStack(spacing: 12) {
            AccountAvatar(account: account)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name)
                    .font(.body.weight(.semibold))
                // The kind first, so a renamed account still says what it is.
                HStack(spacing: 4) {
                    Text(account.keyType == .mlDsa65 ? "Quantum-safe" : "Classic")
                    Text("·")
                        .accessibilityHidden(true)
                    if let accountId = account.accountId {
                        Text(accountId)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text(account.shortAddress)
                            .monospaced()
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
