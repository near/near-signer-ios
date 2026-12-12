import NearSignerCore
import SwiftUI

/// Full-screen review of an incoming request, shown by the overlay window. Approving hands control
/// back to the signer core, which then asks for Face ID / passcode before the key is decrypted.
struct ApprovalView: View {
    let model: AppModel
    let request: ApprovalRequest
    /// Approve ignores taps for a moment after the request becomes visible, so a tap already under
    /// way cannot approve it. The moment restarts whenever the app comes back to the foreground: a
    /// request can arrive while Control Center or a system alert hides the app.
    @State private var armed = false
    @State private var shown = false
    /// Goes true as the wait starts, so the light can sweep across Approve during it.
    @State private var arming = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var target: (wallet: Wallet?, account: Account?) { model.target(of: request) }

    private var account: Account? { target.account }

    private var accountName: String {
        account?.name ?? AccountBook.defaultName(for: request.path)
    }

    private var headline: String {
        guard request.kind == .publicKey else { return request.display.title }
        return account == nil ? "Connect \(accountName)?" : "Share \(accountName)?"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    accountCard
                    // Warnings come before the card: a host controls how tall the card gets (a long
                    // memo, a big proposal) and could otherwise push them out of sight.
                    if !request.display.warnings.isEmpty {
                        VStack(spacing: 10) {
                            ForEach(request.display.warnings, id: \.self) { warning in
                                WarningCard(text: warning)
                            }
                        }
                    }
                    if let highlight = request.display.highlight {
                        HighlightCard(highlight: highlight, ownAccount: model.ownAccountLabel(for:))
                    }
                    if !request.display.extras.isEmpty {
                        SectionCard(section: DisplaySection(title: "Also in this request", fields: request.display.extras))
                    }
                    if request.kind == .publicKey {
                        publicKeyExplanation
                    } else if request.display.highlight == nil {
                        RequestSectionsView(sections: request.display.primarySections)
                    }
                    TechnicalDetails(request: request)
                    Text("Approve only if you started this on your computer and everything above looks right.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .bottomActionBar { buttons }
        }
        // The request closes by itself; someone who can't see the countdown hears it once.
        .task(id: request.id) {
            guard let deadline = model.pendingDeadline else { return }
            let wait = deadline.timeIntervalSinceNow - 30
            guard wait > 0 else { return }
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, model.pendingRequest?.id == request.id else { return }
            AccessibilityNotification.Announcement("This request closes in 30 seconds.").post()
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            SymbolBadge(symbol: request.display.symbol, size: 64)
                .scaleEffect(shown || reduceMotion ? 1 : 0.6)
                .opacity(shown ? 1 : 0)
            DataText(headline)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            RequestBadges(network: request.display.network, isRelayed: request.display.isRelayed)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .onAppear { withSignerAnimation(reduceMotion) { shown = true } }
    }

    private var accountCard: some View {
        HStack(spacing: 12) {
            AccountAvatar(account: account)
            VStack(alignment: .leading, spacing: 2) {
                Text(accountCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                DataText(accountName)
                    .font(.headline)
                if let signerId = request.signerId {
                    DataText(signerId)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let account {
                    DataText(account.shortDisplayAddress)
                        .font(account.accountId == nil ? .footnote.monospaced() : .footnote)
                        .foregroundStyle(.secondary)
                }
                if account == nil {
                    Text("New on this phone. It joins your accounts if you approve.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private var publicKeyExplanation: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Your computer gets this account's address and public key.", systemImage: "eye")
            Label("That doesn't let it move funds. Every transaction still needs your approval here.",
                  systemImage: "hand.raised")
        }
        .font(.subheadline)
        .card()
    }

    /// At the largest text sizes the buttons stack, Approve on top, so their labels fit.
    private var stacksButtons: Bool { dynamicTypeSize.isAccessibilitySize }

    private var buttons: some View {
        // No spacing of its own: the countdown is empty until the last minute.
        VStack(spacing: 0) {
            if let deadline = model.pendingDeadline {
                ClosingCountdown(deadline: deadline)
            }
            let layout = stacksButtons ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if !stacksButtons {
                    rejectButton
                }
                approveButton
                if stacksButtons {
                    rejectButton
                }
            }
        }
        .padding()
        .task(id: model.isSceneActive) { [active = model.isSceneActive] in
            armed = false
            arming = false
            guard active else { return }
            withAnimation(.linear(duration: 1)) { arming = true }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { armed = true } }
        }
    }

    private var rejectButton: some View {
        RejectButton { model.resolve(request.id, approved: false) }
            .controlSize(.large)
            .font(.headline)
    }

    private var approveButton: some View {
        Button {
            model.resolve(request.id, approved: true)
        } label: {
            // The Face ID symbol only when Face ID (or the passcode) follows.
            Group {
                if request.needsUnlock {
                    Label(approveTitle, systemImage: SecureKeyVault.biometrySymbol)
                } else {
                    Text(approveTitle)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .mainActionButton()
        .disabled(!armed)
        // While Approve waits, a light sweeps across it, so the wait reads as on purpose.
        .overlay {
            Capsule()
                .fill(Color.accentColor.opacity(0.35))
                .scaleEffect(x: arming ? 1 : 0.001, anchor: .leading)
                .opacity(armed || reduceMotion ? 0 : 1)
                .allowsHitTesting(false)
        }
        .clipShape(Capsule())
        .sensoryFeedback(.impact(weight: .light), trigger: armed) { _, now in now }
    }

    private var approveTitle: String { request.kind == .publicKey ? "Share" : "Approve" }

    /// "Signing with", plus the wallet when there are several.
    private var accountCaption: String {
        let action = request.kind == .publicKey ? "Account" : "Signing with"
        guard model.wallets.wallets.count > 1, let wallet = target.wallet else { return action }
        return "\(action) · \(wallet.name)"
    }

    private var navigationTitle: String {
        switch request.kind {
        case .transaction: return "Review transaction"
        // The relay badge under the title says who sends it.
        case .delegateAction: return "Review transaction"
        case .message: return "Review message"
        case .publicKey: return "Account request"
        }
    }
}

/// "Closes in 0:45" in the last minute before the request is rejected by itself.
private struct ClosingCountdown: View {
    let deadline: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = Int(deadline.timeIntervalSince(context.date).rounded(.up))
            if remaining > 0, remaining < 60 {
                Text("Closes in 0:\(remaining < 10 ? "0" : "")\(remaining)")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(remaining <= 30 ? Color.orange : Color.secondary)
                    .padding(.bottom, 10)
            }
        }
    }
}

/// Hashes, nonces, path: collapsed by default. When a card summarizes the request, every field
/// of it goes here too, so the screen shows the card and nothing it repeats.
private struct TechnicalDetails: View {
    let request: ApprovalRequest

    private var summarized: Bool { request.display.highlight != nil }

    private var requestSection: DisplaySection {
        var fields = [
            DisplayField("Connection", request.transport),
            DisplayField("Received", request.receivedAt.formatted(date: .omitted, time: .standard)),
        ]
        if request.kind != .publicKey {
            fields.insert(DisplayField("Derivation path", request.path.description, style: .monospace), at: 0)
        }
        return DisplaySection(title: "Request", fields: fields)
    }

    var body: some View {
        ExpandableCard(title: summarized ? "Details" : "Technical details") {
            RequestSectionsView(sections: (summarized ? request.display.primarySections : [])
                + request.display.technicalSections + [requestSection])
            Text(ValueMenuHint.text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }
}
