import NearSignerCore
import SwiftUI

/// A made-up request to answer, from the walkthrough: the approval screen's own parts, with
/// nothing behind them. It never reaches the signer, no key is used, and nothing is recorded.
/// The strip on top says so on every screen, so it can't be taken for a real request.
struct PracticeView: View {
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Nil until the person answers.
    @State private var approved: Bool?

    private static let display = RequestDisplay(
        title: "Send 5 NEAR to practice.near",
        highlight: .tokenMove(TokenMove(kind: .send, amount: TokenAmount(raw: "5000000000000000000000000", tokenId: "")!,
                                        counterparty: "practice.near")))

    var body: some View {
        Group {
            if let approved {
                result(approved)
                    .transition(.opacity)
            } else {
                request
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .topBar {
            PracticeStrip()
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
        .navigationTitle("Practice")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: approved)
    }

    private func answer(_ value: Bool?) {
        withSignerAnimation(reduceMotion) { approved = value }
    }

    private var request: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                RequestSentence(display: PracticeView.display, title: PracticeView.display.title, ownAccount: { _ in nil })
                VStack(alignment: .leading, spacing: 6) {
                    Text("Compare with your computer")
                        .font(.headline)
                    Text("Say the website asked you to send **5 NEAR** to **practice.near**. Does this match?")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .card()
            }
            .padding()
        }
        .bottomActionBar {
            Group {
                // As on a real request: at the largest text sizes the buttons stack, Approve on top.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 12) {
                        approveButton
                        rejectButton
                    }
                } else {
                    HStack(spacing: 12) {
                        rejectButton
                        approveButton
                    }
                }
            }
            .padding()
        }
    }

    private var rejectButton: some View {
        RejectButton { answer(false) }
            .controlSize(.large)
            .font(.headline)
    }

    private var approveButton: some View {
        Button { answer(true) } label: {
            Text("Approve").frame(maxWidth: .infinity)
        }
        .mainActionButton()
    }

    private func result(_ approved: Bool) -> some View {
        // Centered, or scrolling from its start when it doesn't fit.
        ViewThatFits(in: .vertical) {
            resultText(approved)
                .frame(maxHeight: .infinity)
            ScrollView { resultText(approved) }
        }
        .bottomActionBar {
            VStack(spacing: 4) {
                Button(action: finish) {
                    Text("Finish").frame(maxWidth: .infinity)
                }
                .mainActionButton()
                Button("Try again") { answer(nil) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .padding(.horizontal)
            .padding(.top)
        }
    }

    private func resultText(_ approved: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(approved ? "It matched, so you approved" : "Rejecting is always safe")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text(approved
                ? "For a real request, \(SecureKeyVault.hasBiometrics ? SecureKeyVault.biometryName : "your passcode") comes next, then a code to show your computer. This time nothing was signed."
                : "This one did match, but when you're not sure, reject. Nothing moves, and the website can ask again.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
    }
}

/// Marks everything that is only practice.
struct PracticeStrip: View {
    var body: some View {
        Text("Practice. Nothing here is real.")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.cautionText)
            .multilineTextAlignment(.center)
            // It stays on screen, so it leaves the request room.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background {
                // Opaque, so nothing scrolls through the words.
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.orange.opacity(0.2)))
            }
    }
}
