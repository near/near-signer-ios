import Foundation
import XCTest
@testable import NearSignerCore

final class CriticalRiskTests: XCTestCase {
    private let key = PublicKey.ed25519(Data(repeating: 3, count: 32))
    private let usdc = "17208628f84f5d6ad33f0da3bbbeb27ffcb398eac501a31bd6ad2011e36133a1"

    private func transaction(_ receiver: String, _ actions: [Action]) -> Data {
        Transaction(signerId: "alice.near", publicKey: key, nonce: 1, receiverId: receiver,
                    blockHash: Data(repeating: 7, count: 32), actions: actions).borsh
    }

    private func display(_ receiver: String, _ actions: [Action]) throws -> RequestDisplay {
        try PreparedRequest(kind: .transaction, payload: transaction(receiver, actions)).display
    }

    private var fullAccess: Action { .addKey(publicKey: key, accessKey: AccessKey(nonce: 0, permission: .fullAccess)) }

    func testLosingControlIsCritical() throws {
        let wasm = Data([0x00, 0x61, 0x73, 0x6D])
        let cases: [(Action, String)] = [
            (fullAccess, "This gives someone full control of alice.near"),
            (.addKey(publicKey: key, accessKey: AccessKey(nonce: 0, permission: .gasKeyFullAccess(GasKeyInfo(balance: U128(1), numNonces: 1)))),
             "This gives someone full control of alice.near"),
            (.deleteAccount(beneficiaryId: "bob.near"), "This deletes alice.near"),
            (.deployContract(code: wasm), "This replaces the code of alice.near"),
            (.useGlobalContract(.accountId("code.near")), "This replaces the code of alice.near"),
        ]
        for (action, headline) in cases {
            let shown = try display("alice.near", [action])
            XCTAssertEqual(shown.criticalRisks.map(\.headline), [headline])
            // The risk restates a warning that is really there, so hiding the repeat hides nothing else.
            XCTAssertTrue(shown.warnings.contains(shown.criticalRisks[0].warning), headline)
            XCTAssertEqual(shown.otherWarnings.count, shown.warnings.count - 1, headline)
            XCTAssertTrue(shown.text.contains("!! \(headline)"))
        }
    }

    /// The risk is found wherever it is in the batch, and a repeated one is said once.
    func testRiskInABatch() throws {
        let shown = try display("alice.near", [.transfer(deposit: U128(1)), fullAccess, fullAccess, .deleteAccount(beneficiaryId: "bob.near")])
        XCTAssertEqual(shown.criticalRisks.map(\.headline), ["This gives someone full control of alice.near", "This deletes alice.near"])
        XCTAssertTrue(shown.otherWarnings.isEmpty)
    }

    func testRelayedRequestIsCritical() throws {
        let action = DelegateAction(senderId: "alice.near", receiverId: "alice.near", actions: [fullAccess], nonce: 1,
                                    maxBlockHeight: 100, publicKey: key)
        XCTAssertEqual(RequestRenderer.render(delegateAction: action, digest: Data()).criticalRisks.count, 1)
    }

    func testRoutineRequestsAreNot() throws {
        XCTAssertTrue(try display("bob.near", [.transfer(deposit: U128(1))]).criticalRisks.isEmpty)
        let limited = Action.addKey(publicKey: key, accessKey: AccessKey(nonce: 0, permission: .functionCall(
            FunctionCallPermission(allowance: nil, receiverId: "app.near", methodNames: []))))
        XCTAssertTrue(try display("alice.near", [limited]).criticalRisks.isEmpty)
        // The first key of an account the request creates: a warning, not a loss of control.
        let created = try display("sub.alice.near", [.createAccount, .transfer(deposit: U128(1)), fullAccess])
        XCTAssertTrue(created.criticalRisks.isEmpty)
        XCTAssertTrue(created.otherWarnings.contains { $0.contains("FULL ACCESS") })
        // Creating an account afterwards doesn't excuse a key added before.
        XCTAssertFalse(try display("alice.near", [fullAccess, .createAccount]).criticalRisks.isEmpty)
    }

    /// Signing in to near.com adds a key: a calm remark, no red card, no hold, no warning.
    func testIntentsKeyIsOnlyANotice() throws {
        let add = FunctionCallAction(methodName: "add_public_key", args: Data(#"{"public_key":"ed25519:abc"}"#.utf8), gas: 1, deposit: U128(1))
        let message = #"{"signer_id":"alice.near","deadline":"2030-01-01T00:00:00Z","intents":[{"intent":"add_public_key","public_key":"ed25519:abc"}]}"#
        let payload = NEP413Payload(message: message, nonce: Data(count: 32), recipient: "intents.near", callbackUrl: nil)
        for shown in try [display("intents.near", [.functionCall(add)]), RequestRenderer.render(message: payload, digest: Data())] {
            XCTAssertTrue(shown.criticalRisks.isEmpty)
            XCTAssertTrue(shown.warnings.isEmpty)
            XCTAssertEqual(shown.notices, ["The new key can use your NEAR Intents balance. Apps such as near.com add one when you sign in."])
            XCTAssertTrue(shown.text.contains("  i The new key"))
        }
        XCTAssertTrue(try display("app.near", [.functionCall(add)]).notices.isEmpty)
    }

    /// Publishing shared code risks nothing but its fee, which is a plain fact: 1 NEAR per 10 kB.
    func testGlobalContractHasNoWarning() throws {
        for mode in [GlobalContractDeployMode.codeHash, .accountId] {
            let shown = try display("alice.near", [.deployGlobalContract(code: Data(count: 25_000), mode: mode)])
            XCTAssertTrue(shown.criticalRisks.isEmpty && shown.warnings.isEmpty && shown.notices.isEmpty)
            XCTAssertTrue(shown.primarySections.flatMap(\.fields).contains(DisplayField("Storage fee", "about 2.5 NEAR, burned")))
        }
    }

    // MARK: Recipients in the history

    private func record(_ receiver: String, _ actions: [Action], outcome: HistoryRecord.Outcome = .approved) throws -> HistoryRecord {
        let payload = transaction(receiver, actions)
        return try PreparedRequest(kind: .transaction, payload: payload)
            .historyRecord(outcome: outcome, transport: "Camera", path: .ledgerDefault, payload: payload,
                           publicKey: nil, signature: nil, failureReason: nil)
    }

    private func tokens(to receiver: String) -> Action {
        .functionCall(FunctionCallAction(methodName: "ft_transfer", args: Data(#"{"receiver_id":"\#(receiver)","amount":"5"}"#.utf8),
                                         gas: 1, deposit: U128(1)))
    }

    func testKnownRecipients() throws {
        let sent = try record(usdc, [tokens(to: "bob.near")])
        XCTAssertEqual(sent.recipients, ["bob.near"], "the person, not the token's contract")
        XCTAssertTrue([sent].hasApprovedTransfer(to: "bob.near"))
        XCTAssertFalse([sent].hasApprovedTransfer(to: usdc))
        XCTAssertFalse([sent].hasApprovedTransfer(to: "b0b.near"))
        // A computer can send requests that are turned down: they don't make a recipient known.
        XCTAssertFalse(try [record(usdc, [tokens(to: "eve.near")], outcome: .rejected)].hasApprovedTransfer(to: "eve.near"))
        // Records from before the field are read from their bytes.
        var old = sent
        old.recipients = nil
        let decoded = try JSONDecoder().decode(HistoryRecord.self, from: JSONEncoder().encode(old))
        XCTAssertNil(decoded.recipients)
        XCTAssertTrue([decoded].hasApprovedTransfer(to: "bob.near"))
    }

    // MARK: Order and headlines

    func testActionsComeBeforeTheOverview() throws {
        let shown = try display("alice.near", [fullAccess])
        XCTAssertEqual(shown.actionsFirst.last?.title, "Transaction")
        XCTAssertEqual(Set(shown.actionsFirst.map(\.title)), Set(shown.primarySections.map(\.title)))
        XCTAssertEqual(shown.actionsFirst.count, shown.primarySections.count, "nothing is dropped")
        XCTAssertEqual(NearFormat.headline("Add key to alice.near"), "Add key to\nalice.near")
        XCTAssertEqual(NearFormat.headline("Sign a message"), "Sign a message")
        XCTAssertEqual(NearFormat.headline("alice.near"), "alice.near")
    }

    // MARK: DAO actions

    func testFinalizingIsNotAVote() throws {
        func action(_ name: String) throws -> DAOAction? {
            let call = FunctionCallAction(methodName: "act_proposal", args: Data(#"{"id":12,"action":"\#(name)"}"#.utf8), gas: 1, deposit: .zero)
            guard case let .dao(action)? = try display("design.sputnik-dao.near", [.functionCall(call)]).highlight else { return nil }
            return action
        }
        XCTAssertEqual(try action("VoteApprove")?.isVote, true)
        XCTAssertEqual(try action("Finalize")?.isVote, false)
    }

    // MARK: Swap rate

    func testSwapRate() {
        func amount(_ raw: String, _ id: String) -> TokenAmount { TokenAmount(raw: raw, tokenId: id)! }
        let near = amount("10000000000000000000000000", "nep141:wrap.near")
        let dollars = amount("29800000", "nep141:\(usdc)")
        XCTAssertEqual(Swap(give: [near], receive: [dollars], deadline: nil).rate, "1 wNEAR = 2.98 USDC")
        XCTAssertEqual(Swap(give: [dollars], receive: [near], deadline: nil).rate, "1 wNEAR = 2.98 USDC")
        let third = amount("30000000000000000000000000", "nep141:wrap.near")
        XCTAssertEqual(Swap(give: [third], receive: [amount("100000000", "nep141:\(usdc)")], deadline: nil).rate, "1 wNEAR ≈ 3.3333 USDC")
        XCTAssertNil(Swap(give: [near], receive: [amount("5", "nep141:unknown.near")], deadline: nil).rate)
        XCTAssertNil(Swap(give: [near, near], receive: [dollars], deadline: nil).rate)
        // One symbol on two chains: always what one paid token gets, so a loss never reads as a gain.
        let paid = amount("100000000", "nep141:\(usdc)")
        func onEthereum(_ raw: String) -> TokenAmount { amount(raw, "nep141:eth-0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48.omft.near") }
        XCTAssertEqual(Swap(give: [paid], receive: [onEthereum("50000000")], deadline: nil).rate, "1 USDC = 0.5 USDC")
        XCTAssertEqual(Swap(give: [paid], receive: [onEthereum("99900000")], deadline: nil).rate, "1 USDC = 0.999 USDC")
        XCTAssertEqual(Swap(give: [onEthereum("50000000")], receive: [paid], deadline: nil).rate, "1 USDC = 2 USDC")
    }

    func testDeadlinesAreReadStrictlyAndCountedDown() throws {
        let date = try XCTUnwrap(NearFormat.utcDate("2026-12-23T00:14:02Z"))
        XCTAssertEqual(date.timeIntervalSince1970, 1_797_984_842)
        XCTAssertEqual(NearFormat.utcDate("2026-12-23T00:14:02.123456Z"), date)
        // Anything else is shown as sent.
        for text in ["", "x", "2026-12-23", "2026-02-30T00:00:00Z", "2026-12-23T25:00:00Z", "2026-12-23T00:14:02",
                     "2026-12-23T00:14:02+02:00", " 2026-12-23T00:14:02Z", "2026-12-23T00:14:02Z soon"] {
            XCTAssertNil(NearFormat.utcDate(text), text)
        }
        for (seconds, text) in [(-1.0, "expired"), (0, "expired"), (59, "less than a minute left"), (60, "1 min left"),
                                (3599, "59 min left"), (3600, "1 h left"), (86_400, "1 day left"), (200_000, "2 days left")] {
            XCTAssertEqual(NearFormat.timeLeft(until: date, now: date.addingTimeInterval(-seconds)), text)
        }
    }
}
