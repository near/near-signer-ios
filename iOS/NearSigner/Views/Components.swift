import CoreImage.CIFilterBuiltins
import NearSignerCore
import SwiftUI
import UIKit

// MARK: - Colors

/// What each color says, the same on every screen: the accent is for what you can do, orange for
/// what to check, and `critical` only for losing an account.
enum Palette {
    /// Text and icons on the accent color: white on the dark green of light mode, near black on
    /// the light green of dark mode, where white would be too faint to read.
    static let onAccent = Color("OnAccent")
    /// The camera's panel on the home screen, dark in both modes, with what goes on it.
    static let scanPanel = Color("ScanPanel")
    static let onScanPanel = Color(red: 0.50, green: 0.89, blue: 0.75)
    static let onScanButton = Color(red: 0.05, green: 0.11, blue: 0.09)
    /// White text goes on `critical`; `criticalText` goes on the screen's background, also for error
    /// messages: the system's red is too faint for small text.
    static let critical = Color("Critical")
    static let criticalText = Color("CriticalText")
    /// Words in the "check this" color. Orange itself is for symbols: as text on white it is too
    /// faint to read.
    static let cautionText = Color("CautionText")
}

// MARK: - Cards

extension View {
    /// Rounded card on the grouped background. Adapts to light and dark mode.
    func card(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Rows

/// The columns of a row with a symbol: the same on every screen, so text lines up down a page.
enum RowColumns {
    /// Beside a tile or a badge, which marks what the row is about.
    static let tile: CGFloat = 40
    /// Beside a plain symbol, where the system's own rows have their text.
    static let symbol: CGFloat = 28
    static let spacing: CGFloat = 12
}

/// A plain row in a list of rows with tiles: its symbol stands in the middle of their column.
struct TileRowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: RowColumns.spacing) {
            configuration.icon
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(minWidth: RowColumns.tile)
            configuration.title
        }
        .rowSeparator(after: RowColumns.tile)
    }
}

extension LabelStyle where Self == TileRowLabelStyle {
    static var tileRow: TileRowLabelStyle { TileRowLabelStyle() }
}

extension View {
    /// The line under a list row starts at the row's text, `column` points and the usual space
    /// in. Left alone, it starts at the first text it finds, which can be the number in a tile.
    /// With no column (a row that stacks at the largest text sizes) it starts at the edge.
    func rowSeparator(after column: CGFloat?) -> some View {
        alignmentGuide(.listRowSeparatorLeading) { dimensions in
            dimensions[.leading] + (column.map { $0 + RowColumns.spacing } ?? 0)
        }
    }
}

extension VerticalAlignment {
    private enum FirstLineCenter: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    /// The middle of the capitals and figures in the first line, where a symbol beside it looks
    /// level. The text says where that is with `firstLineCenter(fontSize:)`; anything else uses
    /// its own middle.
    static let firstLineCenter = VerticalAlignment(FirstLineCenter.self)
}

extension View {
    /// See `VerticalAlignment.firstLineCenter`. In the system font a capital is 0.705 of the size.
    func firstLineCenter(fontSize: CGFloat) -> some View {
        alignmentGuide(.firstLineCenter) { $0[.firstTextBaseline] - fontSize * 0.705 / 2 }
    }
}

// MARK: - Liquid Glass

// On iOS 26 and later, controls that float above the content use Liquid Glass, as system bars
// and sheets do. Earlier systems keep the bordered buttons and opaque bars.
extension View {
    /// The main action of a screen or bar.
    @ViewBuilder
    func prominentActionStyle() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent).foregroundStyle(Palette.onAccent)
        } else {
            buttonStyle(.borderedProminent).foregroundStyle(Palette.onAccent)
        }
    }

    /// A screen's main full-width button: large, with headline text, the same on every screen.
    func mainActionButton() -> some View {
        prominentActionStyle()
            .controlSize(.large)
            .font(.headline)
            // At the largest text sizes, smaller words rather than ones cut off.
            .minimumScaleFactor(0.6)
    }

    /// The full-width button beside or under the main one: as large, but quieter.
    func sideActionButton() -> some View {
        secondaryActionStyle()
            .controlSize(.large)
            .font(.headline)
            // At the largest text sizes, smaller words rather than ones cut off.
            .minimumScaleFactor(0.6)
    }

    /// An action beside the main one.
    @ViewBuilder
    func secondaryActionStyle() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// Pins buttons to the bottom edge. On iOS 26 and later they float over the content, which
    /// ends at a hard edge beneath them; earlier, they sit on a bar.
    @ViewBuilder
    func bottomActionBar(@ViewBuilder _ content: () -> some View) -> some View {
        if #available(iOS 26, *) {
            // A hard edge: text scrolled under the buttons is cut off cleanly instead of showing
            // through the glass of a secondary button.
            safeAreaBar(edge: .bottom) { content() }
                .scrollEdgeEffectStyle(.hard, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom) { content().background(.bar) }
        }
    }

    /// Pins a header to the top edge, with the content fading out beneath it.
    @ViewBuilder
    func topBar(@ViewBuilder _ content: () -> some View) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .top) { content() }
        } else {
            safeAreaInset(edge: .top) { content().background(.bar) }
        }
    }

    /// A card that floats above the app like an alert: Liquid Glass on iOS 26 and later.
    @ViewBuilder
    func floatingPanel() -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        } else {
            background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

/// Turns a request down: a quiet button, so Approve stays the only prominent action on the
/// screen. Not red: turning a request down is always safe.
struct RejectButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Reject").frame(maxWidth: .infinity)
        }
        .secondaryActionStyle()
        .tint(.primary)
    }
}

/// Rejects a request that could cost the account: here this is the prominent button.
struct ProminentRejectButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Reject").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(.primary)
        .foregroundStyle(Color(uiColor: .systemBackground))
    }
}

/// Approves a request that could cost the account: only after two seconds of holding, so a habit
/// or a stray tap can't. Lifting the finger, sliding off or leaving the app starts it over.
/// VoiceOver, Switch Control and keyboards can't hold: for them it is a button that asks again.
struct HoldToApproveButton: View {
    /// Asked by the button that stands in for holding.
    let question: String
    let isEnabled: Bool
    /// What follows, as on the plain Approve button: Face ID, Touch ID or the passcode.
    var symbol: String?
    let approve: () -> Void

    private static let duration = 2.0

    @GestureState private var isPressed = false
    @State private var isFilling = false
    @State private var size = CGSize.zero
    @State private var isAsking = false

    private var isHolding: Bool { isPressed && isEnabled }

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
            }
            Text(isHolding ? "Keep holding…" : "Hold to approve")
        }
        .font(.headline)
        .foregroundStyle(Palette.criticalText)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background {
            // Not decoration: it says how much longer to hold, so it also runs under Reduce Motion.
            Rectangle()
                .fill(Palette.criticalText.opacity(0.22))
                .scaleEffect(x: isFilling ? 1 : 0, anchor: .leading)
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(Capsule())
        .overlay { Capsule().strokeBorder(Palette.criticalText, lineWidth: 2) }
        .contentShape(Capsule())
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .opacity(isEnabled ? 1 : 0.5)
        .gesture(DragGesture(minimumDistance: 0).updating($isPressed) { value, pressed, _ in
            // A finger that drifts a little off the edge still holds; one that slides away doesn't.
            pressed = CGRect(origin: .zero, size: size).insetBy(dx: -20, dy: -20).contains(value.location)
        })
        .task(id: isHolding) {
            guard isHolding else {
                withAnimation(.easeOut(duration: 0.2)) { isFilling = false }
                return
            }
            withAnimation(.linear(duration: HoldToApproveButton.duration)) { isFilling = true }
            try? await Task.sleep(for: .seconds(HoldToApproveButton.duration))
            if !Task.isCancelled { approve() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: isHolding) { _, now in now }
        .accessibilityRepresentation {
            Button("Approve") { isAsking = true }
                .disabled(!isEnabled)
                .accessibilityHint("Asks you to confirm")
        }
        .alert("Approve this request?", isPresented: $isAsking) {
            Button("Approve", role: .destructive) { if isEnabled { approve() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(question)
        }
    }
}

/// Closes a sheet: the system close button (an X) on iOS 26 and later, Done earlier.
struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, *) {
            Button(role: .close, action: action)
        } else {
            Button("Done", action: action)
        }
    }
}

/// A heading that opens to show more below it: details one tap away.
struct ExpandableCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 12) {
            Button {
                withSignerAnimation(reduceMotion) { expanded.toggle() }
            } label: {
                HStack {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .card()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityHint(expanded ? "Hides the details" : "Shows the details")
            if expanded {
                content
            }
        }
    }
}

// MARK: - Request rendering

/// Renders sections built by the core. Live approvals and history details use the same view,
/// so what the user approved can be reviewed later exactly as shown.
struct RequestSectionsView: View {
    let sections: [DisplaySection]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                SectionCard(section: section)
            }
        }
    }
}

struct SectionCard: View {
    let section: DisplaySection

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DataText(section.title.trimmingCharacters(in: .whitespaces))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(section.fields.enumerated()), id: \.offset) { index, field in
                if index > 0 { Divider() }
                DisplayFieldView(field: field)
            }
        }
        .card()
        // Inner actions of a relayed meta-transaction are indented.
        .padding(.leading, section.title.hasPrefix("  ") ? 16 : 0)
    }
}

struct DisplayFieldView: View {
    let field: DisplayField

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(field.label)
                .font(.caption)
                .foregroundStyle(.secondary)
            switch field.style {
            case .text:
                DataText(field.value)
                    .valueMenu(field.value, title: field.label)
            case .monospace:
                DataText(field.value)
                    .font(.callout.monospaced())
                    .valueMenu(field.value, title: field.label)
            case .amount:
                DataText(field.value)
                    .font(.title3.weight(.semibold))
                    .valueMenu(field.value, title: field.label)
            case .warning:
                // A red mark, not red text: red text on a card is hard to read.
                Label {
                    DataText(field.value)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
                .font(.body.weight(.bold))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Warning: \(field.value)")
            case .code:
                // Scrolls both ways: nothing in a long value is out of reach.
                ScrollView([.horizontal, .vertical]) {
                    Text(field.value)
                        .font(.footnote.monospaced())
                        .padding(10)
                }
                .frame(maxHeight: 280)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .valueMenu(field.value, title: field.label)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A warning on an orange card. The text keeps the primary color, so it reads well in light and
/// dark mode; the orange is in the mark and the card. VoiceOver says "Warning" first.
struct WarningCard: View {
    let text: String
    /// Something to check rather than something wrong: a calmer mark, and VoiceOver says "Check".
    var isNotice = false

    var body: some View {
        Label {
            DataText(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: isNotice ? "info.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(Color.orange)
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.primary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isNotice ? "Check" : "Warning"): \(text)")
    }
}

/// Worth knowing about a request that is part of everyday use: plain text, no color of a warning.
struct NoticeText: View {
    let text: String

    var body: some View {
        Label {
            DataText(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle")
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// What the request could cost, in white on red above everything else on the screen.
struct CriticalRiskCard: View {
    let risks: [CriticalRisk]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(Array(risks.enumerated()), id: \.offset) { _, risk in
                VStack(alignment: .leading, spacing: 8) {
                    DataText(NearFormat.headline(risk.headline))
                        .font(.title.bold())
                    DataText(risk.explanation)
                        .font(.body)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Danger: \(risk.headline). \(risk.explanation)")
                .accessibilityAddTraits(.isHeader)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.critical, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

// MARK: - Badges

extension DisplaySymbol {
    var systemImage: String {
        switch self {
        case .send: return "arrow.up.right"
        case .call: return "curlybraces"
        case .createAccount: return "person.badge.plus"
        case .deploy: return "shippingbox.fill"
        case .stake: return "chart.line.uptrend.xyaxis"
        case .addKey: return "key.fill"
        case .deleteKey: return "key"
        case .deleteAccount: return "trash.fill"
        case .relay: return "arrow.triangle.2.circlepath"
        case .initialize: return "sparkles"
        case .gasKey: return "fuelpump.fill"
        case .message: return "signature"
        case .publicKey: return "person.crop.circle.badge.checkmark"
        case .multiple: return "list.bullet"
        case .swap: return "arrow.left.arrow.right"
        case .deposit: return "tray.and.arrow.down.fill"
        case .withdraw: return "tray.and.arrow.up.fill"
        case .dao: return "building.columns.fill"
        case .vote: return "hand.thumbsup.fill"
        }
    }
}

extension HistoryRecord.Kind {
    var label: String {
        switch self {
        case .transaction: return "Transaction"
        case .delegateAction: return "Transaction"
        case .message: return "Message"
        case .publicKey: return "Address shared"
        }
    }

    /// Icon for records written before symbols were stored.
    var fallbackSymbol: DisplaySymbol {
        switch self {
        case .transaction: return .multiple
        case .delegateAction: return .relay
        case .message: return .message
        case .publicKey: return .publicKey
        }
    }
}

extension HistoryRecord {
    var displaySymbol: DisplaySymbol { symbol ?? kind.fallbackSymbol }
}

/// Icon in a tinted circle.
struct SymbolBadge: View {
    let symbol: DisplaySymbol
    var tint: Color = .accentColor
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol.systemImage)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.15), in: Circle())
            .accessibilityHidden(true)
    }
}

/// Marks a meta-transaction, and explains itself when tapped. Who sends a transaction rarely
/// matters to the user, so it isn't in the title.
struct RelayedBadge: View {
    @State private var explained = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var explanation: String {
        let text = RequestDisplay.relayedExplanation
        return text.prefix(1).uppercased() + text.dropFirst() + "."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withSignerAnimation(reduceMotion) { explained.toggle() }
            } label: {
                Label("Relayed", systemImage: DisplaySymbol.relay.systemImage)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .foregroundStyle(Color.secondary)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
                    // The capsule stays small; the area that takes the tap is 44 points.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Relayed")
            .accessibilityHint("Explains who sends this transaction")
            if explained {
                Text(explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension HistoryRecord.Outcome {
    var label: String {
        switch self {
        case .approved: return "Signed"
        case .rejected: return "Rejected"
        case .failed: return "Failed"
        }
    }

    var symbol: String {
        switch self {
        case .approved: return "checkmark.circle.fill"
        case .rejected: return "hand.raised.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .approved: return .accentColor
        case .rejected: return .secondary
        case .failed: return .red
        }
    }

    /// The same meaning in words small enough to need more contrast.
    var textColor: Color {
        switch self {
        case .approved: return .accentColor
        case .rejected: return .primary
        case .failed: return Palette.criticalText
        }
    }
}

struct OutcomeBadge: View {
    let record: HistoryRecord

    private var text: String {
        record.kind == .publicKey && record.outcome == .approved ? "Shared" : record.outcome.label
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(record.outcome.textColor)
            .background(record.outcome.color.opacity(0.14), in: Capsule())
    }
}

// MARK: - Accounts

/// The account's number on a neutral tile. No colors: with a handful of them, a stranger's account
/// and yours could get the same one and look related.
struct AccountAvatar: View {
    let account: Account?
    var size: CGFloat = 40

    private var text: String {
        guard let account else { return "+" }
        if let index = account.index { return String(index) }
        return String(account.name.prefix(1)).uppercased()
    }

    /// A quantum-safe account and a classic one share their numbers (both trees start at 1), so
    /// the quantum-safe one has its number in a shield: "1" and "1" never look alike.
    private var isQuantumSafe: Bool { account?.keyType == .mlDsa65 }

    var body: some View {
        ZStack {
            if isQuantumSafe {
                Image(systemName: "shield")
                    .font(.system(size: size * 0.72, weight: .medium))
            }
            Text(text)
                .font(.system(size: size * (isQuantumSafe ? 0.3 : text.count > 2 ? 0.32 : 0.42), weight: .bold, design: .rounded))
        }
        .foregroundStyle(.primary)
        .frame(width: size, height: size)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - Utilities

/// Request and account data. An id that wraps breaks at any character, without the hyphen iOS
/// would otherwise add (see `NearFormat.wrappingIDs`). VoiceOver reads the original text.
struct DataText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(verbatim: NearFormat.wrappingIDs(text))
            .accessibilityLabel(text)
    }
}

/// Puts `value` on the pasteboard and says so to VoiceOver. The caller plays the haptic.
@MainActor
func copyToPasteboard(_ value: String) {
    UIPasteboard.general.string = value
    AccessibilityNotification.Announcement("Copied").post()
}

struct CopyButton: View {
    let value: String
    var label = "Copy"
    @State private var copied = false
    /// Counts copies, so each one plays the haptic, even while "Copied" is still shown.
    @State private var copies = 0
    @State private var reset: Task<Void, Never>?

    var body: some View {
        Button {
            copyToPasteboard(value)
            copied = true
            copies += 1
            // Another tap starts the wait again, so "Copied" doesn't vanish early.
            reset?.cancel()
            reset = Task {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                copied = false
            }
        } label: {
            Label(copied ? "Copied" : label, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .sensoryFeedback(.success, trigger: copies)
    }
}

/// Touch and hold a value to copy it, see all of it full screen, or show it as a QR code. This
/// phone is meant to stay offline, so a QR code is how a value usually reaches another device.
struct ValueMenu: ViewModifier {
    /// Built only when used: a raw request can be megabytes.
    let value: () -> String
    /// Whether the value can be cut off or scroll where it's shown, so full screen helps.
    let isLong: Bool
    let fitsQRCode: Bool
    let title: String
    @State private var showsQRCode = false
    @State private var showsFullScreen = false
    @State private var copies = 0

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Copy", systemImage: "doc.on.doc") {
                    copyToPasteboard(value())
                    copies += 1
                }
                if isLong {
                    Button("Show Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") { showsFullScreen = true }
                }
                if fitsQRCode {
                    Button("Show QR Code", systemImage: "qrcode") { showsQRCode = true }
                } else {
                    // Said, not hidden, so a missing QR code isn't a mystery.
                    Button("Too Long for a QR Code", systemImage: "qrcode") {}
                        .disabled(true)
                }
            }
            .sensoryFeedback(.success, trigger: copies)
            .sheet(isPresented: $showsQRCode) {
                QRCodeSheet(title: title, value: value())
            }
            .fullScreenCover(isPresented: $showsFullScreen) {
                FullValueView(title: title, value: value())
            }
    }
}

extension View {
    /// See `ValueMenu`.
    func valueMenu(_ value: String, title: String) -> some View {
        modifier(ValueMenu(value: { value }, isLong: value.count > 80 || value.contains("\n"),
                           fitsQRCode: QRCode.fits(value), title: title))
    }
}

/// A value on a screen of its own: all of it, scrolling, and selectable in part.
struct FullValueView: View {
    let title: String
    let value: String
    @Environment(\.dismiss) private var dismiss

    /// A text view slows down on megabytes (a contract deployment's raw request); Copy still
    /// copies everything.
    private static let shownLimit = 200_000

    private var shown: String {
        guard value.utf8.count > FullValueView.shownLimit else { return value }
        return String(value.prefix(FullValueView.shownLimit))
            + "\n… (only the start is shown; Copy copies all \(NearFormat.byteSize(value.utf8.count)))"
    }

    var body: some View {
        NavigationStack {
            SelectableText(text: shown)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CopyButton(value: value)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        CloseButton { dismiss() }
                    }
                }
        }
    }
}

/// Read-only text that scrolls and can be selected in part. UIKit, because SwiftUI's Text can't
/// turn off iOS 26's hyphenation, which would show a "-" that isn't in the value, and copying a
/// selection must give the exact characters (no zero-width spaces, unlike `DataText`).
private struct SelectableText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.backgroundColor = .systemBackground
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 32, right: 12)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        guard view.attributedText?.string != text else { return }
        let style = NSMutableParagraphStyle()
        style.hyphenationFactor = 0
        style.usesDefaultHyphenation = false
        view.attributedText = NSAttributedString(string: text, attributes: [
            .font: UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 13, weight: .regular)),
            .foregroundColor: UIColor.label,
            .paragraphStyle: style,
        ])
    }
}

enum ValueMenuHint {
    static let text = "Touch and hold a value to copy it, see it full screen, or show it as a QR code."
}

/// A value as a QR code, to scan with another device.
struct QRCodeSheet: View {
    let title: String
    let value: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    QRCodeView(value: value)
                        .frame(maxWidth: 320)
                    Text("Scan with another device's camera.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if value.contains("\n") {
                        // JSON and other multi-line values keep their indents.
                        DataText(value)
                            .font(.footnote.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        DataText(value)
                            .font(.footnote.monospaced())
                            .multilineTextAlignment(.center)
                    }
                }
                .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    CloseButton { dismiss() }
                }
            }
        }
    }
}

/// QR code on a white tile, so it scans in dark mode too. It fills the largest square that fits.
/// Every module is a whole number of pixels, so none comes out wider than its neighbors, and the
/// white margin around the code is at least four modules wide, as cameras expect.
struct QRCodeView: View {
    let value: String
    /// The error correction level. "L" makes larger squares: right for a loop, which comes round again.
    var correction = "M"
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let code = QRCode.render(value, correction: correction) {
            GeometryReader { geometry in
                let layout = QRCode.layout(modules: code.modules,
                                           side: min(geometry.size.width, geometry.size.height),
                                           displayScale: displayScale)
                let side = layout.module * CGFloat(code.modules)
                Image(uiImage: code.image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: side, height: side)
                    .padding(layout.margin)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("QR code")
            .accessibilityAddTraits(.isImage)
        } else {
            Label("Too long for a QR code. Copy it instead.", systemImage: "qrcode")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// A loop of QR codes for a message too long for one: `sender`'s frames, ten a second, for as
/// long as the view is up (a fountain code: the reader can start anywhere and miss some). It opens
/// with the plain fragments, so a computer already watching has everything after one round.
struct AnimatedCodeView: View {
    let sender: OpticalSender
    @State private var start = Date()

    /// Three pictures of a 30-a-second webcam for each code; a missed one comes round again.
    private static let interval = 0.1

    var body: some View {
        TimelineView(.periodic(from: start, by: AnimatedCodeView.interval)) { context in
            let tick = max(0, Int((context.date.timeIntervalSince(start) / AnimatedCodeView.interval).rounded()))
            QRCodeView(value: sender.frame(UInt32(tick % max(1, sender.fragmentCount * 64))).text,
                       correction: "L")
        }
        .accessibilityLabel("Animated QR code")
    }
}

enum QRCode {
    /// The most a QR code holds in byte mode at error correction level M (version 40).
    static let capacity = 2331

    static func fits(_ string: String) -> Bool { string.utf8.count <= capacity }

    /// The white margin a camera needs around the code, in modules.
    static let quietZone = 4

    /// The tile's own margin, in points, so its rounded corners never touch the code.
    static let minimumMargin: CGFloat = 12

    /// A code as an image with one pixel per module, and how many modules wide it is (with the
    /// generator's own thin border).
    struct Rendered {
        let image: UIImage
        let modules: Int
    }

    /// One for every code: making a context is slow, and an animated code draws ten a second.
    private static let context = CIContext()

    static func render(_ string: String, correction: String = "M") -> Rendered? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = correction
        guard let output = filter.outputImage,
              let cgImage = context.createCGImage(output, from: output.extent) else { return nil }
        return Rendered(image: UIImage(cgImage: cgImage), modules: cgImage.width)
    }

    /// The size of a module in points (whole pixels) and the margin around the code, for a code
    /// `modules` wide on a tile at most `side` points wide.
    static func layout(modules: Int, side: CGFloat, displayScale: CGFloat) -> (module: CGFloat, margin: CGFloat) {
        let scale = max(1, displayScale)
        let count = CGFloat(max(1, modules))
        var pixels = (side * scale / (count + CGFloat(2 * quietZone))).rounded(.down)
        // Small modules: four of them make less than the tile's margin, so the margin decides.
        if pixels * CGFloat(quietZone) < minimumMargin * scale {
            pixels = ((side - 2 * minimumMargin) * scale / count).rounded(.down)
        }
        let module = max(1, pixels) / scale
        return (module, max(module * CGFloat(quietZone), minimumMargin))
    }
}

/// Number in a circle, for step-by-step instructions. The circle grows with the text size.
struct StepNumber: View {
    let number: Int
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = RowColumns.symbol

    var body: some View {
        Text(String(number))
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Palette.onAccent)
            .frame(width: size, height: size)
            .background(Color.accentColor, in: Circle())
            .accessibilityHidden(true)
    }
}
