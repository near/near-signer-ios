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

    /// The screens behind the two buttons next to the wallet's name.
    private enum Screen: Hashable {
        case history
        case settings
        case security
    }

    @State private var path = NavigationPath()
    @State private var height: CGFloat = 0
    /// The scan screen is up, or on its way back into the panel.
    @State private var showsScanner = false
    /// The scan panel and its viewfinder on the screen: where the scan screen grows from.
    @State private var panelFrame = CGRect.zero
    @State private var finderFrame = CGRect.zero
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The camera's panel says what to do until a computer's first request; after that it is only its
    /// buttons, so the accounts and the requests keep most of the screen. A small screen (an iPhone
    /// SE), landscape and the largest text sizes never have room for the words.
    private var isPanelCompact: Bool {
        model.hasReceivedRequest || height < 700 || dynamicTypeSize.isAccessibilitySize
    }

    /// How far above the camera's panel the list fades out.
    private static let listFade: CGFloat = 24

    /// What was asked last, without the one the result row above already shows.
    private var recent: [HistoryRecord] {
        Array(model.history.lazy.filter { $0.id != model.lastResult?.id }.prefix(3))
    }

    enum Sheet: String, Identifiable {
        case addAccount
        case guide
        case intro
        case wallets

        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let result = model.lastResult {
                    Section {
                        NavigationLink(value: RecordLink(id: result.id)) {
                            LastResultRow(record: result, onDismiss: { model.dismissLastResult() })
                        }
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
                                .labelStyle(.tileRow)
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

                // What's left of the security checklist, in words; gone once it's all done.
                if !model.securityComplete {
                    Section {
                        NavigationLink(value: Screen.security) {
                            SecurityReminderRow(stepsLeft: model.securityItems.filter { !$0.done }.count)
                        }
                    }
                }

                if !recent.isEmpty {
                    Section {
                        ForEach(recent) { record in
                            NavigationLink(value: RecordLink(id: record.id)) {
                                HistoryRow(record: record, accountName: model.accountLabel(for: record))
                            }
                        }
                    } header: {
                        HStack {
                            Text("Recent requests")
                            Spacer()
                            Button("See all") { path.append(Screen.history) }
                                .font(.subheadline)
                                .textCase(nil)
                                .accessibilityLabel("See all requests")
                        }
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
                            .labelStyle(.tileRow)
                    }
                } footer: {
                    Text("Debug builds only.")
                }
                #endif
            }
            .topBar { header }
            // The camera is what the app is for, so it stays under the thumb: no radio needed
            // (README "Camera transfer").
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    UndoBar(model: model)
                    ScanPanel(isCompact: isPanelCompact, showGuide: { sheet = .guide },
                              panelMoved: { panelFrame = $0 }, finderMoved: { finderFrame = $0 }) {
                        model.startCameraTransfer()
                        showsScanner = true
                    }
                    // The scan screen carries a copy of it while it is up.
                    .opacity(showsScanner && !reduceMotion ? 0 : 1)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, HomeView.listFade)
                // The page's own color down to the edge, so no line of the list shows around the panel.
                // Above it the list fades out: cut off, half a row looks broken.
                .background {
                    let page = Color(uiColor: .systemGroupedBackground)
                    VStack(spacing: 0) {
                        LinearGradient(colors: [page.opacity(0), page], startPoint: .top, endPoint: .bottom)
                            .frame(height: HomeView.listFade)
                            .allowsHitTesting(false)
                        page
                    }
                    .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .navigationTitle(model.activeWallet?.name ?? "NEAR Signer")
            .navigationDestination(for: Screen.self) { screen in
                switch screen {
                case .history: HistoryView(model: model)
                case .settings: SettingsView(model: model)
                case .security: SecurityView(model: model)
                }
            }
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
                    ConnectGuideView(ledgerMode: ledgerModeBinding, isFirstRun: true)
                }
            }
        }
        .accessibilityHidden(showsScanner)
        .overlay {
            if showsScanner {
                ScanCover(model: model, origin: panelFrame, finder: isPanelCompact ? nil : finderFrame) {
                    ScanPanel(isCompact: isPanelCompact, showsFinder: false, showGuide: {}, scan: {})
                } closed: {
                    showsScanner = false
                }
            }
        }
    }
}

extension HomeView {
    /// The wallet's name is the title and the wallet switcher: a large title can't carry a menu on
    /// iOS 26, so this header draws it. It stays put while the list scrolls. Like the system's bars
    /// it stops growing at the largest text sizes, where it would take the accounts' room.
    private var header: some View {
        HStack(spacing: 8) {
            WalletTitleMenu(model: model, manage: { sheet = .wallets })
            HeaderButton(title: "History", symbol: "clock") { path.append(Screen.history) }
            HeaderButton(title: "Settings", symbol: "gearshape") { path.append(Screen.settings) }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        // Where the system puts a large title, so it doesn't shift on the way to History.
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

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
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.leading)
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
        .accessibilityLabel("\(model.activeWallet?.name ?? "NEAR Signer"), wallet")
        .accessibilityHint("Switches between wallets.")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Home's reminder of the security checklist: what's left, in one line.
struct SecurityReminderRow: View {
    let stepsLeft: Int

    var body: some View {
        HStack(spacing: RowColumns.spacing) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title3)
                .foregroundStyle(.orange)
                .frame(minWidth: RowColumns.tile)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Finish securing your wallet")
                    .font(.subheadline.weight(.semibold))
                Text(stepsLeft == 1 ? "1 step left" : "\(stepsLeft) steps left")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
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
        HStack(alignment: .top, spacing: RowColumns.spacing) {
            ConnectionIcon(state: state)
                .font(.title3)
                .frame(width: RowColumns.tile, height: RowColumns.tile)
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

/// The camera's panel at the bottom of the home screen: one big button and the way to the guide.
/// Until it is compact, a viewfinder above them has what to do on the computer in it.
struct ScanPanel: View {
    let isCompact: Bool
    /// Off in the copy on the scan screen, where the viewfinder travels by itself.
    var showsFinder = true
    let showGuide: () -> Void
    /// Where the panel and its viewfinder are on the screen.
    var panelMoved: (CGRect) -> Void = { _ in }
    var finderMoved: (CGRect) -> Void = { _ in }
    let scan: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let radius: CGFloat = 32
    /// The page's margin beside the panel, the same as beside the cards above it.
    static let margin: CGFloat = 16

    var body: some View {
        VStack(spacing: isCompact ? 4 : 14) {
            if !isCompact {
                Text("Choose NEAR Signer on the website, then scan its code.")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)
                    .frame(maxWidth: 270)
                    .background {
                        ScanReticle.Corners(arm: 26, radius: 12)
                            .stroke(Palette.onScanPanel, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                            .opacity(showsFinder ? 1 : 0)
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { finderMoved($0) }
                    // It looks like a camera, so it opens one.
                    .contentShape(Rectangle())
                    .onTapGesture(perform: scan)
            }
            Button(action: scan) {
                HStack(spacing: 8) {
                    // Otherwise the viewfinder above the button says it. At the largest text sizes
                    // the words need the whole width.
                    if isCompact, !dynamicTypeSize.isAccessibilitySize {
                        Image(systemName: "qrcode.viewfinder")
                            .imageScale(.large)
                            .accessibilityHidden(true)
                    }
                    Text("Scan Code")
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .font(.headline)
                .foregroundStyle(Palette.onScanButton)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(Palette.onScanPanel)
            Button(action: showGuide) {
                Text("How to connect")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, isCompact ? 16 : 24)
        .padding(.bottom, 4)
        .frame(maxWidth: 520)
        .background(Palette.scanPanel, in: RoundedRectangle(cornerRadius: ScanPanel.radius, style: .continuous))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { panelMoved($0) }
        .padding(.horizontal, ScanPanel.margin)
    }
}

/// A round button beside the wallet's name.
private struct HeaderButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.primary)
                .frame(width: 44, height: 44)
                .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        // The bar's buttons don't grow with the text size; touching and holding one shows it large.
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

// MARK: - Rows

struct LastResultRow: View {
    let record: HistoryRecord
    let onDismiss: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// At the largest text sizes the words get the row's whole width, under the symbol.
    private var stacks: Bool { dynamicTypeSize.isAccessibilitySize }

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
        Group {
            if stacks {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        symbol
                        Spacer()
                        dismissButton
                    }
                    words
                }
            } else {
                HStack(spacing: RowColumns.spacing) {
                    symbol
                    words
                    Spacer(minLength: 0)
                    dismissButton
                }
            }
        }
        .accessibilityAction(named: "Dismiss", onDismiss)
    }

    private var symbol: some View {
        Image(systemName: record.outcome.symbol)
            .font(.title2)
            .foregroundStyle(record.outcome.color)
            .frame(minWidth: stacks ? nil : RowColumns.tile)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(headline)
                .font(.subheadline.weight(.semibold))
            DataText(record.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(stacks ? nil : 2)
            if record.outcome == .failed, let reason = record.failureReason {
                DataText(reason)
                    .font(.footnote)
                    .foregroundStyle(Palette.criticalText)
                    .lineLimit(stacks ? nil : 3)
            }
        }
    }

    private var dismissButton: some View {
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
}

struct AccountRow: View {
    let account: Account
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// At the largest text sizes everything stacks and wraps, so no name is cut.
    private var stacks: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let row = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: RowColumns.spacing))
        row {
            AccountAvatar(account: account)
            VStack(alignment: .leading, spacing: 2) {
                // The NEAR name when there is one: it's what websites and other people see.
                DataText(account.accountId ?? account.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(stacks ? nil : 2)
                    .truncationMode(.middle)
                // On one line when it fits; otherwise the second part goes under the first.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        kind.fixedSize()
                        Text("·")
                            .accessibilityHidden(true)
                        detail.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        kind
                        detail
                            .lineLimit(stacks ? nil : 1)
                            .truncationMode(.middle)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .rowSeparator(after: stacks ? nil : RowColumns.tile)
    }

    /// Before the rest, so a renamed account still says what it is.
    private var kind: some View {
        Text(account.keyType == .mlDsa65 ? "Quantum-safe" : "Classic")
    }

    private var detail: Text {
        account.accountId != nil ? Text(account.name) : Text(account.shortAddress).monospaced()
    }
}
