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

    /// It could cost the whole account: red on top, and Approve has to be held.
    private var isCritical: Bool { !request.display.criticalRisks.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Warnings come before the request itself: a host controls how tall that gets (a
                    // long memo, a big proposal) and could otherwise push them out of sight.
                    if isCritical {
                        CriticalRiskCard(risks: request.display.criticalRisks)
                    }
                    ForEach(request.display.otherWarnings, id: \.self) { warning in
                        WarningCard(text: warning)
                    }
                    RequestSentence(display: request.display, title: headline, ownAccount: model.ownAccountLabel(for:))
                    if let notice = model.pendingRecipientNotice {
                        WarningCard(text: notice, isNotice: true)
                    }
                    ForEach(request.display.notices, id: \.self) { notice in
                        NoticeText(text: notice)
                    }
                    if request.display.isRelayed {
                        RelayedBadge()
                    }
                    RequestFacts(display: request.display, showsTimeLeft: true) { fromRow }
                    if case let .dao(action)? = request.display.highlight {
                        DAOCard(action: action)
                    }
                    if !request.display.extras.isEmpty {
                        SectionCard(section: DisplaySection(title: "Also in this request", fields: request.display.extras))
                    }
                    if request.kind == .publicKey {
                        publicKeyExplanation
                    } else if request.display.highlight == nil {
                        RequestSectionsView(sections: request.display.actionsFirst)
                    }
                    TechnicalDetails(request: request)
                    if scrollsAdvice {
                        advice
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The middle one of the camera transfer's three stages, as on the screens around it.
                if request.transport == "Camera" {
                    ToolbarItem(placement: .principal) { StepLabel(step: 2) }
                }
            }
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

    /// The account that signs, and the wallet when there are several.
    private var fromRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(fromLabel)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 2) {
                    if let address = request.signerId ?? account?.shortDisplayAddress {
                        DataText(address)
                            .font(.callout.weight(.medium))
                            .multilineTextAlignment(.trailing)
                    }
                    DataText(ownerLabel)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .font(.callout)
            .accessibilityElement(children: .combine)
            if account == nil {
                WarningCard(text: "This account is new on this phone. It joins your accounts if you approve.", isNotice: true)
            }
        }
    }

    /// A message doesn't say which of the phone's keys signs it, and may name another account inside.
    private var fromLabel: String {
        switch request.kind {
        case .publicKey: return "Account"
        case .message: return "Signing with"
        case .transaction, .delegateAction: return "From"
        }
    }

    /// "Account 1", or with several wallets "Account 1 · Savings".
    private var ownerLabel: String {
        guard model.wallets.wallets.count > 1, let wallet = target.wallet else { return accountName }
        return "\(accountName) · \(wallet.name)"
    }

    private var publicKeyExplanation: some View {
        VStack(alignment: .leading, spacing: 14) {
            explanationRow("Your computer gets this account's address and public key.", symbol: "eye")
            explanationRow("That doesn't let it move funds. Every transaction still needs your approval here.",
                           symbol: "hand.raised")
            // The computer names the account, so another one is chosen there.
            if target.wallet?.kind == .recoveryPhrase {
                explanationRow("Want a different account? Reject this, then change the account number on the website.",
                               symbol: "arrow.left.arrow.right")
            }
        }
        .font(.subheadline)
        .card()
    }

    /// The symbols share a column, so the texts start at one line.
    private func explanationRow(_ text: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .frame(minWidth: 24)
                .accessibilityHidden(true)
            Text(text)
        }
    }

    /// At the largest text sizes the buttons stack, Approve on top, so their labels fit.
    private var stacksButtons: Bool { dynamicTypeSize.isAccessibilitySize }

    /// Next to the buttons it is always in sight; at the largest text sizes it would push the
    /// request off the screen, so there it ends the page.
    private var scrollsAdvice: Bool { dynamicTypeSize.isAccessibilitySize }

    private var advice: some View {
        Text(isCritical ? "This could cost you the account, so approving takes a two-second hold. If you didn't ask for exactly this, reject it."
            : "Approve only if you started this on your computer.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private var buttons: some View {
        // No spacing of its own: the countdown is empty until the last minute.
        VStack(spacing: 0) {
            if let deadline = model.pendingDeadline {
                ClosingCountdown(deadline: deadline)
            }
            if !scrollsAdvice {
                advice
                    .padding(.bottom, 12)
            }
            if isCritical {
                // Not where Approve usually is, so a habit can't find it.
                VStack(spacing: 12) {
                    ProminentRejectButton { model.resolve(request.id, approved: false) }
                        .controlSize(.large)
                        .font(.headline)
                    HoldToApproveButton(question: request.display.criticalRisks.map { $0.headline + "." }.joined(separator: " "),
                                        isEnabled: armed,
                                        symbol: request.needsUnlock ? SecureKeyVault.biometrySymbol : nil) {
                        model.resolve(request.id, approved: true)
                    }
                }
            } else {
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
    }

    private var approveTitle: String { request.kind == .publicKey ? "Share" : "Approve" }

    private var navigationTitle: String {
        switch request.kind {
        case .transaction: return "Review transaction"
        // The relay badge under the sentence says who sends it.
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
                    .foregroundStyle(remaining <= 30 ? Palette.cautionText : Color.secondary)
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
                .padding(.horizontal, 16)
        }
    }
}
