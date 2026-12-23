import Foundation

/// Human-readable rendering of a request. Built once by the core and shown verbatim by the UI,
/// so the iOS app, the simulator and the tests all display exactly the same information.
public struct RequestDisplay: Equatable, Sendable {
    public var title: String
    /// Category of the request, used by the UI to pick an icon.
    public var symbol: DisplaySymbol
    /// "mainnet" or "testnet" when the account names tell; nil otherwise.
    public var network: String?
    /// What could cost the whole account. Each one also has its line in `warnings`.
    public var criticalRisks: [CriticalRisk]
    public var warnings: [String]
    /// Worth knowing, but part of a normal request: shown calmly, under what the request does.
    public var notices: [String]
    /// Every account the request moves tokens to, for the "New recipient" notice.
    public var recipients: [String]
    public var sections: [DisplaySection]
    /// Summary of a recognized operation (token transfer, swap, DAO action) for a dedicated card.
    public var highlight: Highlight?
    /// What a recognized request does besides what its card shows, such as a storage deposit paid
    /// first. Shown next to the card; the sections list them too.
    public var extras: [DisplayField]
    /// A meta-transaction (NEP-366): an app submits it and pays the network fee. The UI marks it
    /// with an icon rather than in the title.
    public var isRelayed: Bool

    public init(title: String, symbol: DisplaySymbol = .multiple, network: String? = nil,
                warnings: [String] = [], sections: [DisplaySection] = [], highlight: Highlight? = nil,
                extras: [DisplayField] = [], isRelayed: Bool = false, criticalRisks: [CriticalRisk] = [],
                notices: [String] = [], recipients: [String] = []) {
        self.notices = notices
        self.recipients = recipients
        self.criticalRisks = criticalRisks
        self.title = title
        self.symbol = symbol
        self.network = network
        self.warnings = warnings
        self.sections = sections
        self.highlight = highlight
        self.extras = extras
        self.isRelayed = isRelayed
    }

    public static let relayedExplanation = "an app sends this for you and pays the network fee"

    /// Sections a person needs to decide: accounts, amounts, actions.
    public var primarySections: [DisplaySection] { sections.filter { !$0.isTechnical } }

    /// `primarySections` with what the actions do before who signs and where, which the screen
    /// already says above them: a new key is in sight without scrolling. What a batch attaches in
    /// total stays on top, since the action that takes it can be far down.
    public var actionsFirst: [DisplaySection] {
        let sections = primarySections
        guard sections.count > 1, let overview = sections.first,
              overview.title == "Transaction" || overview.title == "Relayed transaction" else { return sections }
        var last = overview
        var first: [DisplaySection] = []
        if sections.count > 2, let index = last.fields.firstIndex(where: { $0.label == RequestDisplay.totalLabel && $0.style == .amount }) {
            first = [DisplaySection(title: "In total", fields: [last.fields.remove(at: index)])]
        }
        return first + Array(sections.dropFirst()) + [last]
    }

    static let totalLabel = "Total attached NEAR"

    /// Hashes, nonces and paths: shown on demand.
    public var technicalSections: [DisplaySection] { sections.filter(\.isTechnical) }

    /// The same display with every string passed through `NearFormat.visible`.
    public func sanitized() -> RequestDisplay {
        RequestDisplay(
            title: NearFormat.visible(title),
            symbol: symbol,
            network: network.map { NearFormat.visible($0) },
            warnings: warnings.map { NearFormat.visible($0) },
            sections: sections.map { $0.sanitized() },
            highlight: highlight?.sanitized(),
            extras: extras.map { DisplayField(NearFormat.visible($0.label), NearFormat.visible($0.value), style: $0.style) },
            isRelayed: isRelayed,
            criticalRisks: criticalRisks.map { $0.sanitized() },
            notices: notices.map { NearFormat.visible($0) },
            recipients: recipients.map { NearFormat.visible($0) })
    }

    /// Who gets the tokens of a transfer or a withdrawal, as the sentence names it.
    public var recipientId: String? {
        guard case let .tokenMove(move)? = highlight else { return nil }
        return move.recipient
    }

    /// Asks to check the accounts among `recipients` that the phone knows nothing about. One the
    /// sentence doesn't name is named here; a host decides how many there are, so three at most.
    public func newRecipientNotice(_ new: [String]) -> String? {
        guard let first = new.first else { return nil }
        if case let .tokenMove(move)? = highlight, new.count == 1, move.counterparty == first {
            return "New recipient: this phone's history has no earlier transfer to this account. Check every letter."
        }
        let names = new.prefix(3).map { NearFormat.shortAccountId($0) }.joined(separator: ", ")
        let more = new.count > 3 ? " and \(new.count - 3) more" : ""
        return new.count == 1
            ? "New recipient: \(names). This phone's history has no earlier transfer to this account. Check every letter."
            : "New recipients: \(names)\(more). This phone's history has no earlier transfer to these accounts. Check every letter."
    }

    /// The warnings `criticalRisks` doesn't already restate.
    public var otherWarnings: [String] {
        warnings.filter { warning in !criticalRisks.contains { $0.warning == warning } }
    }

    /// Plain-text rendering, used by the terminal simulator.
    public var text: String {
        var lines = [title]
        if isRelayed { lines.append("  (relayed: \(RequestDisplay.relayedExplanation))") }
        for risk in criticalRisks { lines.append("  !! \(risk.headline). \(risk.explanation)") }
        for warning in otherWarnings { lines.append("  ! \(warning)") }
        for notice in notices { lines.append("  i \(notice)") }
        for section in sections {
            lines.append("")
            lines.append("[\(section.title)]")
            for field in section.fields {
                if field.value.contains("\n") {
                    lines.append("  \(field.label):")
                    lines.append(contentsOf: field.value.split(separator: "\n", omittingEmptySubsequences: false)
                        .map { "    \($0)" })
                } else {
                    lines.append("  \(field.label): \(field.value)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

public struct DisplaySection: Equatable, Sendable {
    public var title: String
    public var fields: [DisplayField]
    public var isTechnical: Bool

    public init(title: String, fields: [DisplayField], isTechnical: Bool = false) {
        self.title = title
        self.fields = fields
        self.isTechnical = isTechnical
    }

    /// The same section with every string passed through `NearFormat.visible`.
    func sanitized() -> DisplaySection {
        DisplaySection(title: NearFormat.visible(title), fields: fields.map { field in
            DisplayField(NearFormat.visible(field.label),
                         NearFormat.visible(field.value, allowNewlines: field.style == .code),
                         style: field.style)
        }, isTechnical: isTechnical)
    }
}

/// What a request does, in one word. The UI maps it to an icon.
public enum DisplaySymbol: String, Codable, Sendable, CaseIterable {
    case send
    case call
    case createAccount
    case deploy
    case stake
    case addKey
    case deleteKey
    case deleteAccount
    case relay
    case initialize
    case gasKey
    case message
    case publicKey
    case multiple
    case swap
    case deposit
    case withdraw
    case dao
    case vote
}

public struct DisplayField: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        case text
        /// Keys, hashes, account ids: show in a monospaced font, never truncate.
        case monospace
        /// NEAR amounts: show prominently.
        case amount
        /// Multi-line content such as function call arguments.
        case code
        case warning
    }

    public var label: String
    public var value: String
    public var style: Style

    public init(_ label: String, _ value: String, style: Style = .text) {
        self.label = label
        self.value = value
        self.style = style
    }
}

public enum NearFormat {
    /// Makes invisible and layout-changing characters visible as `\u{…}`: controls, format
    /// characters (bidi overrides, zero-width), default-ignorable characters (fillers, variation
    /// selectors), the blank Braille pattern, spaces other than U+0020 and the narrow no-break
    /// space used for digit grouping, and line and paragraph separators. A host could otherwise
    /// hide or reorder text on the approval screen. `allowNewlines` keeps `\n` and `\t` (for
    /// multi-line values such as function-call arguments). Combining marks beyond the third on one
    /// character are escaped too: a tall stack of them draws over the lines around it.
    public static func visible(_ text: String, allowNewlines: Bool = false) -> String {
        var result = ""
        result.unicodeScalars.reserveCapacity(text.unicodeScalars.count)
        var marks = 0
        for scalar in text.unicodeScalars {
            let category = scalar.properties.generalCategory
            marks = category == .nonspacingMark || category == .enclosingMark ? marks + 1 : 0
            if isHidden(scalar, allowNewlines: allowNewlines) || marks > maxCombiningMarks {
                result += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// Enough for every script's real text (Vietnamese and Indic scripts use two or three).
    static let maxCombiningMarks = 3

    private static func isHidden(_ scalar: Unicode.Scalar, allowNewlines: Bool) -> Bool {
        switch scalar.properties.generalCategory {
        case .control:
            return !(allowNewlines && (scalar == "\n" || scalar == "\t"))
        case .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned:
            return true
        case .spaceSeparator:
            return scalar != " " && scalar != "\u{202F}"
        default:
            return scalar.properties.isDefaultIgnorableCodePoint || scalar == "\u{2800}"
        }
    }

    /// Formats yoctoNEAR without rounding: every significant digit is kept. A single yoctoNEAR,
    /// the confirmation many contracts require, reads "1 yoctoNEAR" rather than 24 decimals.
    public static func near(_ yocto: U128) -> String {
        if yocto == U128(1) { return "1 yoctoNEAR" }
        let digits = yocto.description
        let decimals = 24
        let padded = String(repeating: "0", count: max(0, decimals + 1 - digits.count)) + digits
        let integer = padded.dropLast(decimals)
        var fraction = String(padded.suffix(decimals))
        while fraction.hasSuffix("0") { fraction.removeLast() }
        return (fraction.isEmpty ? String(integer) : "\(integer).\(fraction)") + " NEAR"
    }

    /// Formats gas as Tgas without rounding.
    public static func gas(_ gas: UInt64) -> String {
        let tera: UInt64 = 1_000_000_000_000
        let integer = gas / tera
        var fraction = String(gas % tera)
        fraction = String(repeating: "0", count: 12 - fraction.count) + fraction
        while fraction.hasSuffix("0") { fraction.removeLast() }
        return (fraction.isEmpty ? "\(integer)" : "\(integer).\(fraction)") + " Tgas"
    }

    /// "7 days 12 hours" from nanoseconds, whole seconds, nothing rounded up.
    static func duration(nanoseconds: UInt64) -> String {
        var rest = nanoseconds / 1_000_000_000
        var parts: [String] = []
        for (size, name) in [(UInt64(86_400), "day"), (3_600, "hour"), (60, "minute"), (1, "second")] where rest >= size {
            let count = rest / size
            rest %= size
            parts.append("\(count) \(name)\(count == 1 ? "" : "s")")
        }
        return parts.isEmpty ? "0 seconds" : parts.joined(separator: " ")
    }

    /// A deadline a message carries, when it is a plain UTC time (`2026-12-23T00:14:02Z`, with or
    /// without a fraction). Nil for anything else, an impossible date included: it is then shown
    /// as sent, never guessed.
    public static func utcDate(_ text: String) -> Date? {
        let plain = text.replacingOccurrences(of: #"\.[0-9]{1,9}Z$"#, with: "Z", options: .regularExpression)
        let formatter = ISO8601DateFormatter()
        guard let date = formatter.date(from: plain), formatter.string(from: date) == plain else { return nil }
        return date
    }

    /// "12 min left", whole units, nothing rounded up; "expired" once it has passed.
    public static func timeLeft(until date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "expired" }
        if seconds < 60 { return "less than a minute left" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min left" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h left" }
        let days = Int(seconds / 86_400)
        return days == 1 ? "1 day left" : "\(days) days left"
    }

    /// Network guessed from the account suffix. Transactions do not carry a chain id;
    /// the block hash binds them to one chain.
    public static func inferredNetwork(_ accountId: String) -> String? {
        if accountId.hasSuffix(".near") || accountId == "near" { return "mainnet" }
        if accountId.hasSuffix(".testnet") || accountId == "testnet" { return "testnet" }
        return nil
    }

    /// NEAR account id rules: 2–64 characters; lowercase letters and digits, with `-` or `_`
    /// between them, in parts separated by dots.
    public static func isValidAccountId(_ accountId: String) -> Bool {
        guard (2...64).contains(accountId.count) else { return false }
        var previousWasSeparator = true
        for character in accountId {
            if character.isASCII && (character.isLowercase || character.isNumber) {
                previousWasSeparator = false
            } else if character == "-" || character == "_" || character == "." {
                if previousWasSeparator { return false }
                previousWasSeparator = true
            } else {
                return false
            }
        }
        return !previousWasSeparator
    }

    /// True for named accounts (alice.near), false for implicit ones (64 hex characters, 0x…,
    /// 0s…, 0u…).
    public static func isNamedAccount(_ accountId: String) -> Bool {
        accountKind(accountId) == nil
    }

    public static func accountKind(_ accountId: String) -> String? {
        if accountId.count == 64, accountId.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) {
            return "implicit account"
        }
        if accountId.count == 42, accountId.hasPrefix("0x") { return "ETH-implicit account" }
        if accountId.count == 42, accountId.hasPrefix("0s") { return "deterministic account" }
        if UniversalAccount.isUniversalId(accountId) { return "universal account" }
        return nil
    }

    /// For titles: implicit ids shortened to "5bb0a9…8123ca", named accounts as they are. The
    /// cards and fields show the full id.
    public static func shortAccountId(_ accountId: String) -> String {
        accountKind(accountId) == nil ? accountId : "\(accountId.prefix(6))…\(accountId.suffix(6))"
    }

    /// For display only; copy and share the original text. iOS 26 hyphenates a word that doesn't
    /// fit at the end of a line, so an account id, key or token id could show a "-" it doesn't
    /// have. This puts a zero-width space between the characters of every word that looks like an
    /// id (letters with digits or `.:_/@`, or 20 characters long), so the line can break anywhere
    /// in it and never needs a hyphen. Other words, and punctuation around an id, are left alone.
    public static func wrappingIDs(_ text: String) -> String {
        var result = ""
        var word: [Character] = []
        func flush() {
            result += breakable(word)
            word.removeAll()
        }
        for character in text {
            if character.isWhitespace {
                flush()
                result.append(character)
            } else {
                word.append(character)
            }
        }
        flush()
        return result
    }

    /// For large headlines: an id that ends the text starts a line of its own ("Add key to",
    /// "alice.near"), so it isn't broken in the middle when a whole line would hold it.
    public static func headline(_ text: String) -> String {
        guard let space = text.lastIndex(of: " ") else { return text }
        let last = String(text[text.index(after: space)...])
        return wrappingIDs(last) == last ? text : "\(text[..<space])\n\(last)"
    }

    private static let leadingMarks: Set<Character> = ["(", "[", "\"", "'", "“", "‘"]
    private static let trailingMarks: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "\"", "'", "”", "’"]

    private static func breakable(_ word: [Character]) -> String {
        var start = 0
        var end = word.count
        while start < end, leadingMarks.contains(word[start]) { start += 1 }
        while end > start, trailingMarks.contains(word[end - 1]) { end -= 1 }
        let core = word[start..<end]
        guard core.contains(where: \.isLetter),
              core.count >= 20 || core.contains(where: { $0.isNumber || ".:_/@".contains($0) }) else {
            return String(word)
        }
        return String(word[..<start]) + core.map(String.init).joined(separator: "\u{200B}") + String(word[end...])
    }

    /// A function call's attached deposit. Real amounts show large; the 1 yoctoNEAR contracts ask
    /// as a confirmation doesn't.
    static func depositField(_ deposit: U128) -> DisplayField {
        DisplayField("Deposit", near(deposit), style: deposit > U128(1) ? .amount : .text)
    }

    /// Function call arguments: JSON laid out by `json`, otherwise the text or, for binary data,
    /// base64.
    public static func arguments(_ data: Data, limit: Int = 16_000) -> String {
        if data.isEmpty { return "(none)" }
        if let text = json(data) {
            return truncated(text, limit: limit, totalBytes: data.count)
        }
        if let text = String(data: data, encoding: .utf8), text.allSatisfy({ !$0.isNewline || $0 == "\n" }),
           text.unicodeScalars.allSatisfy({ $0.value >= 0x20 || $0 == "\n" || $0 == "\t" }) {
            return truncated("text: " + text, limit: limit, totalBytes: data.count)
        }
        return truncated("base64: " + data.base64EncodedString(), limit: limit, totalBytes: data.count)
    }

    /// A message for a contract (`msg`) or a signed message: JSON laid out by `json`, otherwise
    /// exactly as sent.
    public static func message(_ text: String, limit: Int = 16_000) -> String {
        let data = Data(text.utf8)
        return truncated(json(data) ?? text, limit: limit, totalBytes: data.count)
    }

    /// The JSON layout every screen uses: Foundation's pretty printing, keys sorted. Nil if `data`
    /// isn't JSON, or repeats a key (the layout would keep only one of the values).
    public static func json(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              !JSONInspector.hasDuplicateKeys(data) else { return nil }
        return json(object: object)
    }

    static func json(object: Any) -> String? {
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: options) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private static func truncated(_ text: String, limit: Int, totalBytes: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "\n… (truncated, \(totalBytes) bytes total; the hash covers all bytes)"
    }

    /// "1.2 MB (1,234,567 bytes)".
    public static func byteSize(_ count: Int) -> String {
        let exact = "\(tokenAmount(U128(UInt64(count)), decimals: 0)) bytes"
        guard count >= 1024 else { return exact }
        let units = ["KB", "MB", "GB"]
        var value = Double(count) / 1024
        var unit = 0
        while value >= 1024 && unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        return String(format: "%.1f %@ (%@)", value, units[unit], exact)
    }

    /// Readable fields for contract code: size, the code hash explorers show (base58 sha256),
    /// and whether it is a WebAssembly module. The bytes themselves are never displayed.
    static func codeFields(_ code: Data) -> (fields: [DisplayField], warnings: [String]) {
        let isWasm = code.starts(with: [0x00, 0x61, 0x73, 0x6D])
        var fields = [
            DisplayField("Code size", byteSize(code.count)),
            DisplayField("Code hash", Base58.encode(Data(SHA256.hash(data: code))), style: .monospace),
            DisplayField("Format", isWasm ? "WebAssembly module" : "Not WebAssembly"),
        ]
        if isWasm, code.count >= 8 {
            let version = code[code.startIndex + 4..<code.startIndex + 8].enumerated()
                .reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
            fields[2] = DisplayField("Format", "WebAssembly module, version \(version)")
        }
        let warnings = isWasm ? [] : ["The code is not a WebAssembly module, so it cannot run as a contract."]
        return (fields, warnings)
    }
}

// MARK: - Transaction rendering

public enum RequestRenderer {
    public static func render(transaction tx: Transaction, hash: Data) -> RequestDisplay {
        let risks = CriticalRisk.find(in: tx.actions, receiverId: tx.receiverId)
        let notices = Recognizers.notices(for: tx.actions, receiverId: tx.receiverId)
        let recipients = Recognizers.recipients(of: tx.actions, signerId: tx.signerId, receiverId: tx.receiverId)
        var warnings: [String] = []
        var overview: [DisplayField] = [
            DisplayField("From (signer)", tx.signerId, style: .monospace),
            DisplayField("To (receiver)", tx.receiverId, style: .monospace),
        ]
        if let kind = NearFormat.accountKind(tx.receiverId) {
            overview.append(DisplayField("Receiver type", kind))
        }
        let network = NearFormat.inferredNetwork(tx.signerId) ?? NearFormat.inferredNetwork(tx.receiverId)
        if let network {
            overview.append(DisplayField("Network (from account names)", network))
        }
        let total = totalDeposit(tx.actions)
        if !total.isZero {
            overview.append(totalField(total, actionCount: tx.actions.count))
        }

        var sections = [DisplaySection(title: "Transaction", fields: overview)]
        var depositWarnings = transferWarning(tx.actions, receiverId: tx.receiverId)
        var renderedActions: [RenderedAction] = []
        for (index, action) in tx.actions.enumerated() {
            let rendered = render(action: action, signerId: tx.signerId, receiverId: tx.receiverId,
                                  signingKey: tx.publicKey)
            renderedActions.append(rendered)
            warnings.append(contentsOf: rendered.warnings)
            depositWarnings.append(contentsOf: rendered.depositWarning.map { [$0] } ?? [])
            sections.append(DisplaySection(
                title: tx.actions.count > 1 ? "Action \(index + 1) of \(tx.actions.count): \(rendered.name)" : rendered.name,
                fields: rendered.fields))
            sections.append(contentsOf: rendered.nested)
        }

        var details: [DisplayField] = [
            DisplayField("Transaction hash", Base58.encode(hash), style: .monospace),
            DisplayField("Signer public key", tx.publicKey.description, style: .monospace),
            DisplayField("Nonce", tx.nonce.description),
            DisplayField("Block hash", Base58.encode(tx.blockHash), style: .monospace),
        ]
        if case let .v1(mode) = tx.version {
            details.append(DisplayField("Format", "TransactionV1, nonce mode \(mode == .strict ? "strict" : "monotonic")"))
        }
        sections.append(DisplaySection(title: "Details", fields: details, isTechnical: true))

        if let recognized = activation(tx, rendered: renderedActions)
            ?? Recognizers.recognize(actions: tx.actions, signerId: tx.signerId, receiverId: tx.receiverId) {
            // The summary's warnings come first, then every generic one except "attaches NEAR"
            // (the card shows the attached total itself).
            return RequestDisplay(title: recognized.title, symbol: recognized.symbol, network: network,
                                  warnings: unique(recognized.warnings + warnings),
                                  sections: recognizedSections(recognized, from: tx.signerId, network: network,
                                                               total: totalDeposit(tx.actions), generic: sections),
                                  highlight: recognized.highlight, extras: recognized.extras,
                                  criticalRisks: risks, notices: notices, recipients: recipients)
        }
        return RequestDisplay(title: title(for: tx.actions, signerId: tx.signerId, receiverId: tx.receiverId),
                              symbol: symbol(for: tx.actions), network: network,
                              warnings: unique(depositWarnings + warnings), sections: sections, criticalRisks: risks,
                              notices: notices, recipients: recipients)
    }

    public static func render(delegateAction action: DelegateAction, digest: Data) -> RequestDisplay {
        let risks = CriticalRisk.find(in: action.actions, receiverId: action.receiverId)
        let notices = Recognizers.notices(for: action.actions, receiverId: action.receiverId)
        let recipients = Recognizers.recipients(of: action.actions, signerId: action.senderId, receiverId: action.receiverId)
        // That a relayer submits it is how meta-transactions work, not a risk: the expiry block is
        // in the details.
        var warnings: [String] = []
        if NearFormat.inferredNetwork(action.senderId) == nil && NearFormat.inferredNetwork(action.receiverId) == nil {
            warnings.append("The network can't be told from the account names, and a relayed transaction isn't tied to one: it is valid on any network where this account and key exist.")
        }
        var overview: [DisplayField] = [
            DisplayField("Sender", action.senderId, style: .monospace),
            DisplayField("Receiver", action.receiverId, style: .monospace),
        ]
        let network = NearFormat.inferredNetwork(action.senderId) ?? NearFormat.inferredNetwork(action.receiverId)
        if let network {
            overview.append(DisplayField("Network (from account names)", network))
        }
        let total = totalDeposit(action.actions)
        if !total.isZero {
            overview.append(totalField(total, actionCount: action.actions.count))
        }
        var sections = [DisplaySection(title: "Relayed transaction", fields: overview)]
        var depositWarnings = transferWarning(action.actions, receiverId: action.receiverId)
        for (index, inner) in action.actions.enumerated() {
            let rendered = render(action: inner, signerId: action.senderId, receiverId: action.receiverId,
                                  signingKey: action.publicKey)
            warnings.append(contentsOf: rendered.warnings)
            depositWarnings.append(contentsOf: rendered.depositWarning.map { [$0] } ?? [])
            sections.append(DisplaySection(
                title: action.actions.count > 1 ? "Action \(index + 1) of \(action.actions.count): \(rendered.name)" : rendered.name,
                fields: rendered.fields))
        }
        sections.append(DisplaySection(title: "Details", fields: [
            DisplayField("Signed digest", Base58.encode(digest), style: .monospace),
            DisplayField("Signer public key", action.publicKey.description, style: .monospace),
            DisplayField("Nonce", String(action.nonce)),
            DisplayField("Valid until block", String(action.maxBlockHeight)),
        ], isTechnical: true))
        if let recognized = Recognizers.recognize(actions: action.actions, signerId: action.senderId, receiverId: action.receiverId) {
            return RequestDisplay(title: recognized.title, symbol: recognized.symbol, network: network,
                                  warnings: unique(recognized.warnings + warnings),
                                  sections: recognizedSections(recognized, from: action.senderId, network: network,
                                                               total: totalDeposit(action.actions), generic: sections),
                                  highlight: recognized.highlight, extras: recognized.extras, isRelayed: true,
                                  criticalRisks: risks, notices: notices, recipients: recipients)
        }
        return RequestDisplay(
            title: title(for: action.actions, signerId: action.senderId, receiverId: action.receiverId),
            symbol: symbol(for: action.actions), network: network,
            warnings: unique(depositWarnings + warnings), sections: sections, isRelayed: true, criticalRisks: risks,
            notices: notices, recipients: recipients)
    }

    public static func render(message payload: NEP413Payload, digest: Data) -> RequestDisplay {
        if let recognized = Recognizers.intentsMessage(payload, digest: digest) {
            return RequestDisplay(title: recognized.title, symbol: recognized.symbol, warnings: unique(recognized.warnings),
                                  sections: recognized.sections, highlight: recognized.highlight,
                                  notices: recognized.notices, recipients: recognized.recipients)
        }
        var fields = [
            DisplayField("Recipient (app)", payload.recipient, style: .monospace),
            DisplayField("Message", NearFormat.message(payload.message), style: .code),
        ]
        if let callbackUrl = payload.callbackUrl {
            fields.append(DisplayField("Callback URL", callbackUrl, style: .monospace))
        }
        let details = [
            DisplayField("Nonce", payload.nonce.base64EncodedString(), style: .monospace),
            DisplayField("Signed digest", Base58.encode(digest), style: .monospace),
        ]
        return RequestDisplay(
            title: "Sign message for \(payload.recipient)",
            symbol: .message,
            warnings: ["A signed message can approve actions in some apps, such as trades. Sign only for websites you trust."],
            sections: [DisplaySection(title: "Message", fields: fields),
                       DisplaySection(title: "Details", fields: details, isTechnical: true)])
    }

    public static func render(publicKeyRequest path: BIP32Path, publicKey: String?) -> RequestDisplay {
        var fields = [DisplayField("Derivation path", path.description, style: .monospace)]
        if path.keyType == .mlDsa65 {
            fields.append(DisplayField("Account", AccountBook.defaultName(for: path)))
        }
        if let publicKey {
            // A quantum-safe key is long and stored by the chain as a hash: name its account and
            // handle, which is how it is met elsewhere.
            if let key = PublicKey(string: publicKey), key.keyType == .mlDsa65 {
                fields.append(DisplayField("Key type", KeyType.mlDsa65.displayName))
                fields.append(DisplayField("Account", UniversalAccount.id(forKey: key), style: .monospace))
                fields.append(DisplayField("On-chain handle", key.handle.description, style: .monospace))
            }
            fields.append(DisplayField("Public key", publicKey, style: .monospace))
        }
        return RequestDisplay(title: "Share public key", symbol: .publicKey,
                              sections: [DisplaySection(title: "Public key request", fields: fields, isTechnical: true)])
    }

    /// A recognized request shows its own sections; the signer overview (also shown by the app's
    /// account card) and the generic per-action rendering move to the technical details, so
    /// nothing is hidden.
    static func recognizedSections(_ recognized: Recognized, from signer: String, network: String?, total: U128,
                                   generic: [DisplaySection]) -> [DisplaySection] {
        var overview = [DisplayField("From", signer, style: .monospace)]
        if let network { overview.append(DisplayField("Network (from account names)", network)) }
        var sections = recognized.sections
        // Everything the request attaches stays in plain sight, whatever the summary says.
        if total > U128(1), !recognized.showsTotal, !sections.isEmpty {
            sections[0].fields.append(DisplayField(RequestDisplay.totalLabel, NearFormat.near(total), style: .amount))
        }
        var result = sections + [DisplaySection(title: "Account", fields: overview, isTechnical: true)]
        for var section in generic.dropFirst() where !(recognized.coversActions && !section.isTechnical) {
            section.isTechnical = true
            result.append(section)
        }
        return result
    }

    /// Large only when it is more than a 1 yoctoNEAR confirmation for each action.
    static func totalField(_ total: U128, actionCount: Int) -> DisplayField {
        DisplayField(RequestDisplay.totalLabel, NearFormat.near(total), style: total > U128(UInt64(actionCount)) ? .amount : .text)
    }

    /// What the plain transfers of a batch send, said once and before the calls' deposits: a host
    /// decides how many actions stand before them. A single transfer has a summary instead.
    static func transferWarning(_ actions: [Action], receiverId: String) -> [String] {
        let total = totalDeposit(actions.filter { if case .transfer = $0 { return true } else { return false } })
        return total > U128(1) ? ["Sends \(NearFormat.near(total)) to \(receiverId)."] : []
    }

    // MARK: Actions

    struct RenderedAction {
        var name: String
        var fields: [DisplayField]
        var warnings: [String] = []
        var nested: [DisplaySection] = []
        /// "Attaches N NEAR to method": shown by the generic rendering only, since a recognized
        /// summary shows the attached total itself.
        var depositWarning: String?
    }

    static func render(action: Action, signerId: String, receiverId: String, signingKey: PublicKey) -> RenderedAction {
        switch action {
        case .createAccount:
            return RenderedAction(name: "Create account", fields: [DisplayField("New account", receiverId, style: .monospace)])

        case let .deployContract(code):
            let summary = NearFormat.codeFields(code)
            return RenderedAction(
                name: "Deploy contract",
                fields: [DisplayField("Account", receiverId, style: .monospace)] + summary.fields,
                warnings: [CriticalRisk.newCode(receiverId, isGlobal: false).warning]
                    + summary.warnings)

        case let .functionCall(call):
            var fields = [
                DisplayField("Contract", receiverId, style: .monospace),
                DisplayField("Method", call.methodName, style: .monospace),
                NearFormat.depositField(call.deposit),
                DisplayField("Gas", NearFormat.gas(call.gas)),
                DisplayField("Arguments", NearFormat.arguments(call.args), style: .code),
            ]
            var warnings: [String] = []
            // The 1 yoctoNEAR confirmation is no payment worth a warning.
            let depositWarning = call.deposit > U128(1)
                ? "Attaches \(NearFormat.near(call.deposit)) to \(call.methodName) on \(receiverId)." : nil
            if let hint = tokenHint(call) { fields.insert(hint, at: 2) }
            if JSONInspector.hasDuplicateKeys(call.args),
               (try? JSONSerialization.jsonObject(with: call.args)) != nil {
                warnings.append("The arguments repeat a key. Contracts may read a different value than shown.")
            }
            if Recognizers.isTruncated(call.args) {
                // Only the start is shown: name every top-level field so none is hidden entirely.
                var message = "The arguments are \(NearFormat.byteSize(call.args.count)) long and only the start is shown."
                if let object = try? JSONSerialization.jsonObject(with: call.args) as? [String: Any] {
                    message += " Top-level fields: \(object.keys.sorted().joined(separator: ", "))."
                }
                warnings.append(message)
            }
            return RenderedAction(name: "Function call", fields: fields, warnings: warnings, depositWarning: depositWarning)

        case let .transfer(deposit):
            return RenderedAction(name: "Transfer", fields: [
                DisplayField("Amount", NearFormat.near(deposit), style: .amount),
                DisplayField("Recipient", receiverId, style: .monospace),
            ])

        case let .stake(stake, publicKey):
            return RenderedAction(
                name: "Stake",
                fields: [DisplayField("Amount", NearFormat.near(stake), style: .amount),
                         DisplayField("Validator key", publicKey.description, style: .monospace)],
                warnings: ["Stakes \(NearFormat.near(stake)) directly from \(signerId) as a validator."])

        case let .addKey(publicKey, accessKey):
            var fields = [
                DisplayField("Account", receiverId, style: .monospace),
                DisplayField("New key", publicKey.description, style: .monospace),
            ]
            var warnings: [String] = []
            switch accessKey.permission {
            case .fullAccess:
                fields.append(DisplayField("Permission", "FULL ACCESS", style: .warning))
                warnings.append(CriticalRisk.fullAccessKey(receiverId, isGasKey: false).warning)
            case let .functionCall(permission):
                fields.append(contentsOf: functionCallPermissionFields(permission))
            case let .gasKeyFullAccess(info):
                fields.append(DisplayField("Permission", "FULL ACCESS gas key", style: .warning))
                fields.append(contentsOf: gasKeyFields(info))
                warnings.append(CriticalRisk.fullAccessKey(receiverId, isGasKey: true).warning)
            case let .gasKeyFunctionCall(info, permission):
                fields.append(DisplayField("Key type", "Gas key"))
                fields.append(contentsOf: gasKeyFields(info))
                fields.append(contentsOf: functionCallPermissionFields(permission))
            }
            fields.append(DisplayField("Key nonce", String(accessKey.nonce)))
            return RenderedAction(name: "Add key", fields: fields, warnings: warnings)

        case let .deleteKey(publicKey):
            var warnings: [String] = []
            if publicKey == signingKey {
                warnings.append("Deletes the key that signs this transaction.")
            }
            return RenderedAction(name: "Delete key", fields: [
                DisplayField("Account", receiverId, style: .monospace),
                DisplayField("Key", publicKey.description, style: .monospace),
            ], warnings: warnings)

        case let .deleteAccount(beneficiaryId):
            return RenderedAction(
                name: "Delete account",
                fields: [DisplayField("Account", receiverId, style: .monospace),
                         DisplayField("Beneficiary", beneficiaryId, style: .monospace)],
                warnings: [CriticalRisk.deletedAccount(receiverId, beneficiaryId: beneficiaryId).warning])

        case let .delegate(signed):
            let inner = signed.delegateAction
            var nested: [DisplaySection] = []
            var warnings = ["Submits a meta-transaction signed by \(inner.senderId) (you pay its gas)."]
            for (index, action) in inner.actions.enumerated() {
                let rendered = render(action: action, signerId: inner.senderId, receiverId: inner.receiverId,
                                      signingKey: inner.publicKey)
                warnings.append(contentsOf: (rendered.depositWarning.map { [$0] } ?? []) + rendered.warnings)
                nested.append(DisplaySection(title: "  Inner action \(index + 1): \(rendered.name)", fields: rendered.fields))
            }
            return RenderedAction(name: "Relay meta-transaction", fields: [
                DisplayField("Sender", inner.senderId, style: .monospace),
                DisplayField("Receiver", inner.receiverId, style: .monospace),
                DisplayField("Sender key", inner.publicKey.description, style: .monospace),
                DisplayField("Valid until block", String(inner.maxBlockHeight)),
            ], warnings: warnings, nested: nested)

        case let .deployGlobalContract(code, mode):
            let summary = NearFormat.codeFields(code)
            return RenderedAction(
                name: "Deploy global contract",
                fields: summary.fields
                    + [DisplayField("Storage fee", "about \(NearFormat.near(globalContractFee(size: code.count))), burned"),
                       DisplayField("Referenced by", mode == .codeHash ? "code hash (immutable)" : "account id (\(receiverId), upgradable)")])

        case let .useGlobalContract(identifier):
            return RenderedAction(
                name: "Use global contract",
                fields: [DisplayField("Account", receiverId, style: .monospace),
                         DisplayField("Contract", identifier.description, style: .monospace)],
                warnings: [CriticalRisk.newCode(receiverId, isGlobal: true).warning])

        case let .deterministicStateInit(stateInit, deposit):
            return RenderedAction(name: "Deterministic state init", fields: [
                DisplayField("Account", receiverId, style: .monospace),
                DisplayField("Contract", stateInit.code.description, style: .monospace),
                DisplayField("Initial storage entries", String(stateInit.data.count)),
                DisplayField("Deposit", NearFormat.near(deposit), style: .amount),
            ])

        case let .transferToGasKey(publicKey, deposit):
            return RenderedAction(name: "Fund gas key", fields: [
                DisplayField("Gas key", publicKey.description, style: .monospace),
                DisplayField("Amount", NearFormat.near(deposit), style: .amount),
            ])

        case let .withdrawFromGasKey(publicKey, amount):
            return RenderedAction(name: "Withdraw from gas key", fields: [
                DisplayField("Gas key", publicKey.description, style: .monospace),
                DisplayField("Amount", NearFormat.near(amount), style: .amount),
            ])

        case let .delegateV2(signed):
            let inner = signed.delegateAction
            var nested: [DisplaySection] = []
            var warnings = ["Submits a v2 meta-transaction signed by \(inner.senderId) (you pay its gas)."]
            for (index, action) in inner.actions.enumerated() {
                let rendered = render(action: action, signerId: inner.senderId, receiverId: inner.receiverId,
                                      signingKey: inner.publicKey)
                warnings.append(contentsOf: (rendered.depositWarning.map { [$0] } ?? []) + rendered.warnings)
                nested.append(DisplaySection(title: "  Inner action \(index + 1): \(rendered.name)", fields: rendered.fields))
            }
            return RenderedAction(name: "Relay meta-transaction (v2)", fields: [
                DisplayField("Sender", inner.senderId, style: .monospace),
                DisplayField("Receiver", inner.receiverId, style: .monospace),
                DisplayField("Sender key", inner.publicKey.description, style: .monospace),
                DisplayField("Nonce", inner.nonce.description),
                DisplayField("Valid until block", String(inner.maxBlockHeight)),
            ], warnings: warnings, nested: nested)

        case let .universalStateInit(raw, deposit):
            return universalStateInit(raw, deposit: deposit, signerId: signerId, receiverId: receiverId,
                                      signingKey: signingKey)
        }
    }

    /// Global contract code costs 1 NEAR per 10 kB, burned.
    static func globalContractFee(size: Int) -> U128 {
        let step: UInt64 = 10_000_000_000
        return U128(UInt64(size)).multipliedAndAdded(multiplier: step, addend: 0)?
            .multipliedAndAdded(multiplier: step, addend: 0) ?? .zero
    }

    /// A universal state init decides which account the action creates: the id is the hash of
    /// its bytes, so the network rejects a receiver that doesn't match, and the keys it commits
    /// control the account from then on. Everything it commits to is shown; bytes that don't
    /// decode are said to be unreadable rather than summarized.
    static func universalStateInit(_ raw: Data, deposit: U128, signerId: String, receiverId: String,
                                   signingKey: PublicKey) -> RenderedAction {
        let derived = UniversalAccount.id(stateInit: raw)
        var fields = [DisplayField("Account", receiverId, style: .monospace)]
        var warnings: [String] = []
        if derived == receiverId {
            fields.append(DisplayField("Derived from the state init", "yes, the id matches"))
        } else {
            fields.append(DisplayField("Account the state init describes", derived, style: .monospace))
            fields.append(DisplayField("Matches the receiver", "NO", style: .warning))
            warnings.append("The state init describes account \(derived), not \(receiverId). The network rejects this transaction; it does not activate \(receiverId).")
        }
        if let stateInit = try? UniversalStateInit.decode(raw) {
            fields.append(DisplayField("Contract", stateInit.code?.description ?? "none",
                                       style: stateInit.code == nil ? .text : .monospace))
            if stateInit.accessKeys.isEmpty {
                fields.append(DisplayField("Keys", "none: no key controls the account", style: .warning))
            }
            for (index, handle) in stateInit.accessKeys.enumerated() {
                let label = stateInit.accessKeys.count == 1 ? "Key" : "Key \(index + 1) of \(stateInit.accessKeys.count)"
                fields.append(DisplayField(label, handle.description, style: .monospace))
            }
            fields.append(DisplayField("Initial storage entries", String(stateInit.data.count)))
            // The account activates itself only with a key it commits to.
            if signerId == receiverId, !stateInit.accessKeys.contains(signingKey.handle) {
                fields.append(DisplayField("Signed with a committed key", "NO", style: .warning))
                warnings.append("The key signing this transaction is not one of the keys the state init commits, so the network rejects it.")
            }
        } else {
            fields.append(DisplayField("State init", "\(NearFormat.byteSize(raw.count)), not in a format NEAR Signer can read",
                                       style: .warning))
            warnings.append("The state init can't be decoded, so the keys and contract it would give \(receiverId) are unknown.")
        }
        fields.append(NearFormat.depositField(deposit))
        return RenderedAction(name: "Universal state init", fields: fields, warnings: warnings)
    }

    /// The first transaction of a new universal account (NEP-655): the account itself signs it
    /// with the key its state init commits, and the network creates the account from that state
    /// init. Only the plain case gets the summary, a key-only state init whose id is both the
    /// signer and the receiver; a state init with a contract, storage or several keys is shown
    /// action by action. Actions that follow the state init stay next to the card.
    static func activation(_ tx: Transaction, rendered: [RenderedAction]) -> Recognized? {
        guard tx.signerId == tx.receiverId, UniversalAccount.isUniversalId(tx.receiverId),
              case let .universalStateInit(raw, deposit)? = tx.actions.first,
              let stateInit = try? UniversalStateInit.decode(raw),
              stateInit.code == nil, stateInit.data.isEmpty, stateInit.accessKeys.count == 1,
              let handle = stateInit.accessKeys.first,
              UniversalAccount.id(stateInit: raw) == tx.receiverId else { return nil }
        var fields = [
            DisplayField("Account", tx.receiverId, style: .monospace),
            DisplayField("Account type", "universal account"),
            DisplayField("Key", handle.description, style: .monospace),
            DisplayField("Key type", handle.keyType.displayName),
        ]
        var warnings: [String] = []
        if handle == tx.publicKey.handle {
            fields.append(DisplayField("What it does", "Creates \(NearFormat.shortAccountId(tx.receiverId)) on the network, controlled by the key that signs this request."))
        } else {
            fields.append(DisplayField("Signed with this key", "NO", style: .warning))
            warnings.append("The key signing this transaction is not the key the account is created with, so the network rejects it.")
        }
        if !deposit.isZero { fields.append(NearFormat.depositField(deposit)) }
        var sections = [DisplaySection(title: "Activate account", fields: fields)]
        for (index, action) in rendered.enumerated().dropFirst() {
            sections.append(DisplaySection(title: "Also, action \(index + 1) of \(rendered.count): \(action.name)", fields: action.fields))
            sections.append(contentsOf: action.nested)
        }
        // The card covers the state init; its field-by-field rendering stays on demand.
        sections.append(DisplaySection(title: rendered[0].name, fields: rendered[0].fields, isTechnical: true))
        return Recognized(title: "Activate account \(NearFormat.shortAccountId(tx.receiverId))", symbol: .createAccount,
                          sections: sections, warnings: warnings, coversActions: true)
    }

    static func title(for actions: [Action], signerId: String, receiverId: String) -> String {
        guard actions.count == 1, let action = actions.first else {
            return actions.isEmpty ? "Empty transaction to \(receiverId)" : "\(actions.count) actions on \(receiverId)"
        }
        switch action {
        case let .transfer(deposit): return "Send \(NearFormat.near(deposit)) to \(receiverId)"
        case let .functionCall(call): return "Call \(call.methodName) on \(receiverId)"
        case .createAccount: return "Create account \(receiverId)"
        case .deployContract: return "Deploy contract to \(receiverId)"
        case let .stake(stake, _): return "Stake \(NearFormat.near(stake))"
        case let .addKey(_, accessKey):
            return accessKey.permission.isFullAccess ? "Add FULL ACCESS key to \(receiverId)" : "Add limited key to \(receiverId)"
        case .deleteKey: return "Delete key from \(receiverId)"
        case let .deleteAccount(beneficiaryId): return "Delete account \(receiverId) → \(beneficiaryId)"
        case let .delegate(signed): return "Relay meta-tx from \(signed.delegateAction.senderId)"
        case .deployGlobalContract: return "Deploy global contract"
        case .useGlobalContract: return "Use global contract on \(receiverId)"
        case .deterministicStateInit: return "Initialize \(receiverId)"
        case let .transferToGasKey(_, deposit): return "Fund gas key with \(NearFormat.near(deposit))"
        case let .withdrawFromGasKey(_, amount): return "Withdraw \(NearFormat.near(amount)) from gas key"
        case let .delegateV2(signed): return "Relay meta-tx from \(signed.delegateAction.senderId)"
        case let .universalStateInit(raw, _):
            let receiver = NearFormat.shortAccountId(receiverId)
            return UniversalAccount.id(stateInit: raw) == receiverId ? "Initialize \(receiver)" : "State init doesn't match \(receiver)"
        }
    }

    static func symbol(for actions: [Action]) -> DisplaySymbol {
        guard actions.count == 1, let action = actions.first else {
            // The most consequential action names a batch.
            if actions.contains(where: { if case .deleteAccount = $0 { return true } else { return false } }) {
                return .deleteAccount
            }
            if actions.contains(where: { if case .createAccount = $0 { return true } else { return false } }) {
                return .createAccount
            }
            return .multiple
        }
        switch action {
        case .transfer: return .send
        case .functionCall: return .call
        case .createAccount: return .createAccount
        case .deployContract, .deployGlobalContract, .useGlobalContract: return .deploy
        case .stake: return .stake
        case .addKey: return .addKey
        case .deleteKey: return .deleteKey
        case .deleteAccount: return .deleteAccount
        case .delegate, .delegateV2: return .relay
        case .deterministicStateInit, .universalStateInit: return .initialize
        case .transferToGasKey, .withdrawFromGasKey: return .gasKey
        }
    }

    static func totalDeposit(_ actions: [Action]) -> U128 {
        var total = U128.zero
        for action in actions {
            let amount: U128
            switch action {
            case let .transfer(deposit): amount = deposit
            case let .functionCall(call): amount = call.deposit
            case let .deterministicStateInit(_, deposit): amount = deposit
            case let .transferToGasKey(_, deposit): amount = deposit
            case let .universalStateInit(_, deposit): amount = deposit
            default: continue
            }
            // Saturate instead of overflowing; the per-action amounts stay exact.
            total = total.adding(amount) ?? U128(high: .max, low: .max)
        }
        return total
    }

    static func functionCallPermissionFields(_ permission: FunctionCallPermission) -> [DisplayField] {
        [
            DisplayField("Permission", "Function calls only"),
            DisplayField("Allowed contract", permission.receiverId, style: .monospace),
            DisplayField("Allowed methods", permission.methodNames.isEmpty ? "any method" : permission.methodNames.joined(separator: ", ")),
            DisplayField("Gas allowance", permission.allowance.map(NearFormat.near) ?? "unlimited"),
        ]
    }

    static func gasKeyFields(_ info: GasKeyInfo) -> [DisplayField] {
        [DisplayField("Gas key balance", NearFormat.near(info.balance), style: .amount),
         DisplayField("Gas key nonces", String(info.numNonces))]
    }

    /// Highlights fungible / non-fungible token standard calls. Amounts stay in raw token units,
    /// because token decimals cannot be verified offline.
    static func tokenHint(_ call: FunctionCallAction) -> DisplayField? {
        guard let object = try? JSONSerialization.jsonObject(with: call.args) as? [String: Any] else { return nil }
        switch call.methodName {
        case "ft_transfer", "ft_transfer_call":
            guard let receiver = object["receiver_id"] as? String, let amount = object["amount"] as? String else { return nil }
            return DisplayField("Token transfer", "\(amount) raw token units → \(receiver)", style: .amount)
        case "nft_transfer", "nft_transfer_call":
            guard let receiver = object["receiver_id"] as? String, let token = object["token_id"] as? String else { return nil }
            return DisplayField("NFT transfer", "token \(token) → \(receiver)", style: .amount)
        default:
            return nil
        }
    }

    private static func unique(_ warnings: [String]) -> [String] {
        var seen = Set<String>()
        return warnings.filter { seen.insert($0).inserted }
    }
}

extension U128 {
    func adding(_ other: U128) -> U128? {
        let (low, carry) = self.low.addingReportingOverflow(other.low)
        let (high1, overflow1) = self.high.addingReportingOverflow(other.high)
        let (high2, overflow2) = high1.addingReportingOverflow(carry ? 1 : 0)
        return overflow1 || overflow2 ? nil : U128(high: high2, low: low)
    }
}
