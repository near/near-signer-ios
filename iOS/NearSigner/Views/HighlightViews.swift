import NearSignerCore
import SwiftUI
import UIKit

/// What a request does, as one sentence in large type: "Send 250 USDC to bob.near". The approval
/// screen and the history show the same one, and each fact is on the screen once.
struct RequestSentence: View {
    let display: RequestDisplay
    /// For a request without a sentence of its own.
    let title: String
    /// "Account 2" when an account id is one of this phone's accounts.
    let ownAccount: @MainActor (String) -> String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch display.highlight {
            case let .tokenMove(move):
                SentencePart(TokenMoveWords.verb(move)) { AmountLine(amount: move.amount) }
                if let received = TokenMoveWords.received(move) {
                    SentencePart("to get") { DataText(received).font(.title.bold()) }
                } else if let words = TokenMoveWords.beforeCounterparty(move), let counterparty = move.counterparty {
                    SentencePart(words) {
                        RecipientName(accountId: counterparty, label: words.capitalized, ownName: ownAccount(counterparty))
                    }
                }
            case let .swap(swap):
                SentencePart("Pay") { amounts(swap.give) }
                SentencePart("to receive") { amounts(swap.receive) }
            case let .dao(action):
                switch action.kind {
                case let .propose(summary, _):
                    SentencePart("Propose") { phrase(summary) }
                case let .vote(proposalId, vote, _):
                    SentencePart(action.isVote ? "Vote" : "Action") { VoteText(vote: vote) }
                    SentencePart("on") { phrase("Proposal #\(String(proposalId))") }
                }
                SentencePart("in") { phrase(action.dao).valueMenu(action.dao, title: "DAO") }
            case nil:
                DataText(NearFormat.headline(title))
                    .font(.title.bold())
                    .accessibilityLabel(title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func phrase(_ text: String) -> some View {
        DataText(NearFormat.headline(text))
            .font(.title.bold())
            .accessibilityLabel(text)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func amounts(_ amounts: [TokenAmount]) -> some View {
        if amounts.isEmpty {
            Text("Nothing").font(.title.bold())
        }
        ForEach(Array(amounts.enumerated()), id: \.offset) { _, amount in
            AmountLine(amount: amount)
        }
    }
}

/// A small word ("to") with what it introduces under it, read together.
private struct SentencePart<Content: View>: View {
    let words: String
    @ViewBuilder let content: Content

    init(_ words: String, @ViewBuilder content: () -> Content) {
        self.words = words
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(words)
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)
            content
        }
    }
}

/// A token's icon and amount, with the name that tells apart tokens sharing a symbol.
private struct AmountLine: View {
    let amount: TokenAmount

    /// "Tether USD" under "5 USDt"; nothing when the name only repeats the symbol.
    private var tokenName: String? {
        guard let token = amount.token, token.name.caseInsensitiveCompare(token.symbol) != .orderedSame else { return nil }
        return token.name
    }

    var body: some View {
        HStack(alignment: .firstLineCenter, spacing: 12) {
            TokenIcon(amount: amount, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                TokenAmountText(amount: amount)
                if let tokenName {
                    Text(tokenName)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                TokenIssuerText(amount: amount)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// How a token move reads.
private enum TokenMoveWords {
    static func verb(_ move: TokenMove) -> String {
        switch move.kind {
        case .send: return "Send"
        case .deposit: return "Deposit"
        case .withdraw: return "Withdraw"
        case .wrap: return "Wrap"
        case .unwrap: return "Unwrap"
        }
    }

    static func beforeCounterparty(_ move: TokenMove) -> String? {
        switch move.kind {
        case .send, .withdraw: return "to"
        case .deposit: return "credited to"
        case .wrap, .unwrap: return nil
        }
    }

    static func received(_ move: TokenMove) -> String? {
        switch move.kind {
        case .wrap: return "\(move.amount.formatted) wNEAR"
        case .unwrap: return "\(move.amount.formatted) NEAR"
        default: return nil
        }
    }
}

/// The rest of the request, one fact a line, under the sentence.
struct RequestFacts<From: View>: View {
    let display: RequestDisplay
    /// On a request still waiting for an answer; in the history the time left means nothing.
    var showsTimeLeft = false
    @ViewBuilder let from: From

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            from
            switch display.highlight {
            case let .tokenMove(move):
                if let venue = move.venue { fact("Through", venue) }
                if move.kind == .wrap || move.kind == .unwrap, let contract = move.counterparty {
                    fact("Contract", contract, monospaced: true)
                }
                if let message = move.message {
                    Divider()
                    MessageBlock(message: message)
                }
                if let memo = move.memo, !memo.isEmpty { fact("Memo", memo, lineLimit: 4) }
            case let .swap(swap):
                if let rate = swap.rate { fact("Rate", rate) }
                if let deadline = swap.deadline {
                    Divider()
                    DeadlineRow(deadline: deadline, showsTimeLeft: showsTimeLeft)
                }
            case let .dao(action):
                if let bond = action.bond { fact("Bond", bond) }
            case nil:
                EmptyView()
            }
            if let network = display.network { fact("Network", network.capitalized) }
            if case let .tokenMove(move)? = display.highlight, move.kind == .send, move.amount.tokenId.isEmpty {
                Divider()
                Text("The recipient gets exactly \(move.amount.text). The network fee is paid on top.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    @ViewBuilder
    private func fact(_ label: String, _ value: String, monospaced: Bool = false, lineLimit: Int? = nil) -> some View {
        Divider()
        CardRow(label: label, value: value, monospaced: monospaced, lineLimit: lineLimit)
    }
}

/// Until when a swap can be used, in this phone's time zone, with the time left. The exact value
/// is under Details; one that isn't a plain UTC time is shown as sent.
private struct DeadlineRow: View {
    let deadline: String
    let showsTimeLeft: Bool

    var body: some View {
        if let date = NearFormat.utcDate(deadline) {
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Valid until")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .fontWeight(.medium)
                        .multilineTextAlignment(.trailing)
                        .valueMenu(deadline, title: "Valid until")
                }
                if showsTimeLeft {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let expired = date <= context.date
                        Text(NearFormat.timeLeft(until: date, now: context.date))
                            .font(.footnote)
                            .foregroundStyle(expired ? Palette.cautionText : Color.secondary)
                    }
                }
            }
            .font(.callout)
            .accessibilityElement(children: .combine)
        } else {
            CardRow(label: "Valid until", value: deadline)
        }
    }
}

/// The token's icon from the built-in list, or its first letter.
struct TokenIcon: View {
    let amount: TokenAmount
    var size: CGFloat = 44

    var body: some View {
        if let icon = amount.token?.icon {
            Image(icon)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                // NEAR's black circle would vanish on the black of dark mode.
                .overlay {
                    if icon == TokenRegistry.near.icon { Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1) }
                }
                .accessibilityHidden(true)
        } else {
            Text(String(amount.symbol.prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color.gray.gradient, in: Circle())
                .accessibilityHidden(true)
        }
    }
}

/// "1,000.5" large, with the symbol beside it.
struct TokenAmountText: View {
    let amount: TokenAmount
    var size: CGFloat = 40
    /// Grows and shrinks with the text size setting, like the text around it.
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1

    private var scaledSize: CGFloat { size * scale }

    /// Large figures look loose at the font's own spacing. Only amounts are set tighter, never an
    /// account's name: "rn" must not close up into "m" where the letters are what to check.
    private static let tracking: CGFloat = -0.03

    var body: some View {
        if amount.isKnown {
            // Never truncated, and the unit never follows part of the number: "12 480 NEAR" with
            // ".75" on the next line reads as another amount.
            ViewThatFits(in: .horizontal) {
                inline(1)
                inline(0.8)
                stacked(1, wraps: false)
                stacked(0.7, wraps: false)
                stacked(0.7, wraps: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(amount.raw.description)
                    .font(.system(size: scaledSize * 0.7, weight: .bold, design: .rounded))
                    .tracking(scaledSize * 0.7 * TokenAmountText.tracking)
                    .firstLineCenter(fontSize: scaledSize * 0.7)
                    .fixedSize(horizontal: false, vertical: true)
                DataText("units of \(amount.symbol)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Label("Unknown token", systemImage: "questionmark.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.cautionText)
            }
        }
    }

    private func inline(_ factor: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            number(factor).fixedSize()
            unit(factor).fixedSize()
        }
    }

    private func stacked(_ factor: CGFloat, wraps: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            number(factor).fixedSize(horizontal: !wraps, vertical: true)
            unit(factor).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func number(_ factor: CGFloat) -> some View {
        Text(amount.formatted)
            .font(.system(size: scaledSize * factor, weight: .bold, design: .rounded))
            .tracking(scaledSize * factor * TokenAmountText.tracking)
            .firstLineCenter(fontSize: scaledSize * factor)
    }

    private func unit(_ factor: CGFloat) -> some View {
        Text(amount.symbol)
            .font(.system(size: scaledSize * factor * 0.55, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
    }
}

/// Who minted an internal NEAR Intents token, when the issuer isn't a trusted one. Anyone can
/// mint a token under any name, so the issuer is shown in full.
struct TokenIssuerText: View {
    let amount: TokenAmount

    var body: some View {
        if amount.hasUntrustedIssuer, let issuer = amount.issuer {
            DataText("Issued by \(issuer)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .valueMenu(issuer, title: "Token issuer")
        }
    }
}

struct CardRow: View {
    let label: String
    let value: String
    var monospaced = false
    /// Host-supplied text (a memo) is capped, so it can't push the rest out of view. The rest is
    /// under Details, and the row says so when the cap cuts it.
    var lineLimit: Int?
    @State private var isCut = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                LimitedText(text: value, lineLimit: lineLimit, isCut: $isCut)
                    .font(monospaced ? .callout.monospaced() : .callout.weight(.medium))
                    .multilineTextAlignment(.trailing)
                    .valueMenu(value, title: label)
            }
            if isCut {
                Text("The full \(label.lowercased()) is under Details.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
    }
}

/// Host text capped at `lineLimit` lines, which tells whether the cap cut it: the whole text is
/// laid out hidden behind it, at the same width, and the two heights are compared. Measured
/// rather than guessed, so it holds at every text size and screen width.
private struct LimitedText: View {
    let text: String
    let lineLimit: Int?
    @Binding var isCut: Bool
    @State private var shownHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    var body: some View {
        DataText(text)
            .lineLimit(lineLimit)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                shownHeight = height
                update()
            }
            .background(alignment: .topLeading) {
                if lineLimit != nil {
                    DataText(text)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            fullHeight = height
                            update()
                        }
                }
            }
    }

    private func update() {
        // A point of slack for rounding.
        let cut = lineLimit != nil && fullHeight > shownHeight + 1
        if cut != isCut { isCut = cut }
    }
}

/// The `msg` the receiving contract acts on, in the core's JSON layout (or as sent, if it isn't
/// JSON). Where the tokens end up can depend on it, so it's on the card; a long one is capped and
/// continues under Details.
private struct MessageBlock: View {
    let message: String
    private static let lineLimit = 12
    @State private var isCut = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Message")
                .font(.callout)
                .foregroundStyle(.secondary)
            LimitedText(text: message, lineLimit: MessageBlock.lineLimit, isCut: $isCut)
                .font(.footnote.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .valueMenu(message, title: "Message")
            if isCut {
                Text("The full message is under Details.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Who receives the funds: the full account id in large type, what kind of account it is when it
/// isn't a name, and whether it is one of this phone's own accounts. No picture stands in for a
/// stranger: the letters are what to check.
private struct RecipientName: View {
    let accountId: String
    let label: String
    /// "Account 2" when the recipient is one of this phone's accounts.
    let ownName: String?
    @State private var showsTechnicalName = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What kind of account it is, in plain words; nil for a named one.
    private var kind: String? {
        switch technicalName {
        case nil: return nil
        case "implicit account": return "An address made from a key. If no account has it yet, this transfer creates one."
        case "ETH-implicit account": return "An Ethereum-style address on NEAR"
        case "deterministic account": return "A contract's own address"
        case "universal account": return "An address made from its keys (such as a quantum-safe key). If no account has it yet, this transfer creates one."
        default: return "An address on NEAR"
        }
    }

    /// The term NEAR's documentation uses for it ("implicit account"), one tap away.
    private var technicalName: String? { NearFormat.accountKind(accountId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DataText(accountId)
                // Addresses (64 hex characters, or `0x…`) are set in a fixed-width font.
                .font(technicalName == nil ? .title.bold() : .title3.monospaced().weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .valueMenu(accountId, title: label)
            if let ownName {
                Label("Your account · \(ownName)", systemImage: "checkmark.seal.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            } else if let kind, let technicalName {
                Button {
                    withSignerAnimation(reduceMotion) { showsTechnicalName.toggle() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(kind)
                        if showsTechnicalName {
                            Text("Technical name: \(technicalName)")
                                .monospaced()
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// What a proposal does, under the sentence that names it: for a new proposal from the bytes to
/// sign, for a vote only as the website tells it. Nothing when a vote comes with no description.
struct DAOCard: View {
    let action: DAOAction

    var body: some View {
        switch action.kind {
        case let .propose(_, description):
            if !action.details.isEmpty || !description.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    heading("The proposal")
                    ProposalDetails(sections: action.details)
                    // What the proposal does comes first; the free-text description is all in Details.
                    if !description.isEmpty {
                        if !action.details.isEmpty { Divider() }
                        ProposalDescription(text: description)
                    }
                }
                .card()
            }
        case let .vote(proposalId, _, summary):
            if let summary {
                VStack(alignment: .leading, spacing: 14) {
                    heading("What the website says it does")
                    WebsiteClaim(proposalId: proposalId, summary: summary)
                    ProposalDetails(sections: action.details)
                }
                .card()
            } else {
                WarningCard(text: "The website didn't say what proposal #\(String(proposalId)) does. Read it on your computer first.",
                            isNotice: true)
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A proposal's free-text description, capped at four lines; the rest is under Details, and it
/// says so when the cap cuts it.
private struct ProposalDescription: View {
    let text: String
    @State private var isCut = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LimitedText(text: text, lineLimit: 4, isCut: $isCut)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if isCut {
                Text("The full description is under Details.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// What a vote's proposal does, as the website describes it, with a mark that opens the reason:
/// the vote names only the proposal number, and the phone can't look the proposal up.
private struct WebsiteClaim: View {
    let proposalId: UInt64
    let summary: String
    @State private var explained = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DataText(summary)
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            // Always in words, not only a mark: the summary reads like a fact.
            Button {
                withSignerAnimation(reduceMotion) { explained.toggle() }
            } label: {
                Label("From the website. Not checked by this phone.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.cautionText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityHint("Explains where this description comes from")
            if explained {
                Text("This is how the website describes proposal #\(String(proposalId)). NEAR Signer can't check it offline.")
                    .font(.footnote)
                    .foregroundStyle(Palette.cautionText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A proposal's amounts, recipients and calls.
private struct ProposalDetails: View {
    let sections: [DisplaySection]

    var body: some View {
        ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
            VStack(alignment: .leading, spacing: 10) {
                let title = section.title.trimmingCharacters(in: .whitespaces)
                if !title.isEmpty {
                    DataText(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(section.fields.enumerated()), id: \.offset) { _, field in
                    DisplayFieldView(field: field)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The vote, as large as an amount. In no color: green and red would say which vote is the good one.
private struct VoteText: View {
    let vote: String

    private var symbol: String {
        switch vote {
        case "Approve": return "hand.thumbsup.fill"
        case "Reject": return "hand.thumbsdown.fill"
        default: return "checkmark.circle"
        }
    }

    /// The size of `.largeTitle`, which grows with the text size setting.
    @ScaledMetric(relativeTo: .largeTitle) private var fontSize: CGFloat = 34

    var body: some View {
        HStack(alignment: .firstLineCenter, spacing: 10) {
            Image(systemName: symbol)
                .font(.title2)
                .accessibilityHidden(true)
            DataText(vote)
                .font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
                .firstLineCenter(fontSize: fontSize)
        }
    }
}
