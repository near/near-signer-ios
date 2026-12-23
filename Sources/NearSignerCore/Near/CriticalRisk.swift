import Foundation

/// A request that can cost the whole account: it hands over control, or ends the account. The UI
/// puts these above everything else and asks for more than one tap. Every other warning stays a
/// line of text (`RequestDisplay.warnings`).
public struct CriticalRisk: Equatable, Sendable {
    /// "This gives someone full control of alice.near"
    public var headline: String
    /// What could happen, in a sentence or two.
    public var explanation: String
    /// The entry of `RequestDisplay.warnings` this restates, so a screen that shows the risk need
    /// not say it twice.
    public var warning: String

    /// The risks of `actions` on `receiverId`, in the request's order, each one once. An account
    /// the request itself creates has nothing to lose yet, so its first key and code are not
    /// among them. Nor are the actions inside a meta-transaction this account only relays: they
    /// act for the account that signed them, and keep their warnings.
    static func find(in actions: [Action], receiverId: String) -> [CriticalRisk] {
        var risks: [CriticalRisk] = []
        var isNew = false
        for action in actions {
            var risk: CriticalRisk?
            switch action {
            case .createAccount:
                isNew = true
            case let .addKey(_, accessKey):
                switch accessKey.permission {
                case .fullAccess: risk = fullAccessKey(receiverId, isGasKey: false)
                case .gasKeyFullAccess: risk = fullAccessKey(receiverId, isGasKey: true)
                case .functionCall, .gasKeyFunctionCall: break
                }
            case .deployContract: risk = newCode(receiverId, isGlobal: false)
            case .useGlobalContract: risk = newCode(receiverId, isGlobal: true)
            case let .deleteAccount(beneficiaryId):
                // Even for a new account: whatever the request puts in it goes to someone else.
                risks.append(deletedAccount(receiverId, beneficiaryId: beneficiaryId))
            default: break
            }
            if !isNew, let risk { risks.append(risk) }
        }
        var seen: [CriticalRisk] = []
        for risk in risks where !seen.contains(risk) { seen.append(risk) }
        return seen
    }

    static func fullAccessKey(_ account: String, isGasKey: Bool) -> CriticalRisk {
        CriticalRisk(
            headline: "This gives someone full control of \(account)",
            explanation: "Whoever holds the new key could move everything in the account and remove your own key.",
            warning: "Adds a FULL ACCESS \(isGasKey ? "gas key" : "key"): its holder gets complete control of \(account).")
    }

    static func deletedAccount(_ account: String, beneficiaryId: String) -> CriticalRisk {
        CriticalRisk(
            headline: "This deletes \(account)",
            explanation: "The NEAR left in it goes to \(beneficiaryId). Tokens it holds in other contracts could be lost.",
            warning: "Deletes account \(account). Its remaining balance goes to \(beneficiaryId).")
    }

    static func newCode(_ account: String, isGlobal: Bool) -> CriticalRisk {
        CriticalRisk(
            headline: "This replaces the code of \(account)",
            explanation: "New code can move everything in the account. Compare the code hash with the one you expect.",
            warning: isGlobal ? "Replaces the contract code of \(account) with a global contract."
                : "Replaces the contract code of \(account). Compare the code hash with the one you expect.")
    }

    static func intentsKey(venue: String) -> CriticalRisk {
        CriticalRisk(
            headline: "This gives someone full control of your \(venue) balances",
            explanation: "Whoever holds the new key could withdraw everything you have there.",
            warning: "The new key gets full control of your \(venue) balances.")
    }

    func sanitized() -> CriticalRisk {
        CriticalRisk(headline: NearFormat.visible(headline), explanation: NearFormat.visible(explanation),
                     warning: NearFormat.visible(warning))
    }
}
