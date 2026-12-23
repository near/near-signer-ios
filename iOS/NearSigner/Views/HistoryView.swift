import NearSignerCore
import SwiftUI
import UIKit

/// Deleting all history, as History's menu and Settings both ask it.
enum HistoryDeletion {
    static let title = "Delete all history?"
    static let action = "Delete all history"
    static let message = "This removes the record of past requests from this phone. It doesn't affect your accounts."
}

/// Opens a history entry. Account rows navigate by plain UUID.
struct RecordLink: Hashable {
    let id: UUID
}

/// Pushed from Home, which knows how to open its entries.
struct HistoryView: View {
    let model: AppModel
    @State private var search = ""
    @State private var confirmClear = false

    private struct Day: Identifiable {
        let date: Date
        var records: [HistoryRecord]
        var id: Date { date }
    }

    private var filtered: [HistoryRecord] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return model.history }
        return model.history.filter { record in
            [record.title, record.signerId, record.receiverId, record.hash, model.accountLabel(for: record)]
                .compactMap { $0?.lowercased() }
                .contains { $0.contains(query) }
        }
    }

    /// Records grouped by calendar day, newest first.
    private var days: [Day] {
        let calendar = Calendar.current
        var result: [Day] = []
        for record in filtered {
            let date = calendar.startOfDay(for: record.date)
            if result.last?.date == date {
                result[result.count - 1].records.append(record)
            } else {
                result.append(Day(date: date, records: [record]))
            }
        }
        return result
    }

    var body: some View {
        List {
            ForEach(days) { day in
                Section(HistoryView.title(for: day.date)) {
                    ForEach(day.records) { record in
                        NavigationLink(value: RecordLink(id: record.id)) {
                            HistoryRow(record: record, accountName: model.accountLabel(for: record))
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { model.deleteHistory(day.records[index]) }
                    }
                }
            }
        }
        .overlay {
            if model.history.isEmpty {
                ContentUnavailableView("No activity yet", systemImage: "clock",
                                       description: Text("Requests from your computer appear here, whether you approve them or not."))
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { UndoBar(model: model) }
        .searchable(text: $search, prompt: "Search activity")
        .navigationTitle("History")
        .toolbar {
            if !model.history.isEmpty {
                Menu {
                    Button(HistoryDeletion.action, systemImage: "trash", role: .destructive) { confirmClear = true }
                } label: {
                    // On iOS 26 and later, the toolbar's glass draws the circle.
                    if #available(iOS 26, *) {
                        Image(systemName: "ellipsis")
                    } else {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog(HistoryDeletion.title, isPresented: $confirmClear, titleVisibility: .visible) {
            Button(HistoryDeletion.action, role: .destructive) { model.clearHistory() }
        } message: {
            Text(HistoryDeletion.message)
        }
    }

    private static func title(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .complete, time: .omitted)
    }
}

/// "Entry deleted", with Undo, above the bottom edge for a few seconds. Deleting one entry is a
/// slip to take back, not a question to answer first. Nothing while there is nothing to undo.
struct UndoBar: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ZStack {
            if model.deletedRecord != nil {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Text("Entry deleted")
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        withSignerAnimation(reduceMotion) { model.undoDelete() }
                    } label: {
                        Text("Undo")
                            .fontWeight(.bold)
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .underline()
                            .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 0 : 12)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .font(.body)
                .padding(.leading, 20)
                .padding(.trailing, 8)
                .padding(.vertical, 6)
                // The label color turned around: dark on a light page, light on a dark one.
                .background(Color(uiColor: .label), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .signer, value: model.deletedRecord?.id)
    }
}

/// One history entry: also in Home's "Recent requests".
struct HistoryRow: View {
    let record: HistoryRecord
    let accountName: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var account: String? { accountName ?? record.signerId }

    var body: some View {
        // The title gets the row's whole width; the outcome sits under it, before the account and
        // the time. At the largest text sizes the symbol goes above the text.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            SymbolBadge(symbol: record.displaySymbol,
                        tint: record.outcome == .approved ? .accentColor : .secondary,
                        size: 38)
            VStack(alignment: .leading, spacing: 4) {
                DataText(record.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                let line = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 6))
                line {
                    OutcomeBadge(record: record)
                        .fixedSize()
                    subtitle
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// The account and the time. A long account name is shortened in the middle; the time is
    /// always shown whole. At the largest text sizes, one goes under the other and the name wraps.
    @ViewBuilder
    private var subtitle: some View {
        let time = Text(record.date.formatted(date: .omitted, time: .shortened))
        if let account {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 4))
            layout {
                Text(account)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .truncationMode(.middle)
                if !dynamicTypeSize.isAccessibilitySize {
                    Text("·")
                        .accessibilityHidden(true)
                }
                time
                    .fixedSize()
            }
        } else {
            time
        }
    }
}

struct HistoryDetailView: View {
    let model: AppModel
    let record: HistoryRecord
    @Environment(\.dismiss) private var dismiss
    @State private var answer: OpticalResponse?

    private var explorerLink: String? {
        guard record.kind == .transaction, record.outcome == .approved, let hash = record.hash else { return nil }
        return (record.network == "testnet" ? "https://testnet.nearblocks.io/txns/" : "https://nearblocks.io/txns/") + hash
    }

    private func isInSentence(_ accountId: String, _ display: RequestDisplay?) -> Bool {
        if case let .dao(action)? = display?.highlight { return accountId == action.dao }
        return accountId == display?.recipientId
    }

    private var technicalFields: [DisplayField] {
        var fields: [DisplayField] = []
        if let hash = record.hash {
            fields.append(DisplayField(record.kind == .transaction ? "Transaction hash" : "Signed digest", hash, style: .monospace))
        }
        if let signature = record.signature { fields.append(DisplayField("Signature", signature, style: .monospace)) }
        if let publicKey = record.publicKey { fields.append(DisplayField("Public key", publicKey, style: .monospace)) }
        fields.append(DisplayField("Derivation path", record.path, style: .monospace))
        return fields
    }

    var body: some View {
        let display = PreparedRequest(record: record)?.display
        // Cards in a scroll view, as on the approval screen, not a List: a List row gives one
        // touch-and-hold menu to everything in it, so every field would copy the first one.
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 8) {
                    OutcomeBadge(record: record)
                    Text(record.date.formatted(date: .long, time: .shortened))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                RequestSentence(display: display ?? RequestDisplay(title: record.title), title: record.title,
                                ownAccount: model.ownAccountLabel(for:))
                if display?.isRelayed == true {
                    RelayedBadge()
                }
                if record.outcome == .approved, record.kind != .publicKey {
                    Text("This phone is offline, so it can't tell what happened after you signed. Check on your computer.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if record.cameraSession != nil, record.outcome == .approved {
                    VStack(alignment: .leading, spacing: 8) {
                        Button { answer = record.cameraAnswer } label: {
                            Label("Show the code again", systemImage: "qrcode")
                                .frame(maxWidth: .infinity)
                        }
                        .sideActionButton()
                        Text("For when the computer is still waiting for this answer.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(spacing: 12) {
                    if let account = model.accountLabel(for: record) {
                        DetailRow(label: "Account", value: account)
                        Divider()
                    }
                    if let signer = record.signerId {
                        DetailRow(label: "From", value: signer)
                        Divider()
                    }
                    // A transfer's recipient and a DAO are in the sentence; this is the contract, if
                    // there is one.
                    if let receiver = record.receiverId, !isInSentence(receiver, display) {
                        DetailRow(label: record.kind == .message ? "App" : display?.recipientId == nil ? "To" : "Contract",
                                  value: receiver)
                        Divider()
                    }
                    // With a summary, the network is in "What You Saw".
                    if display?.highlight == nil, let network = record.network {
                        DetailRow(label: "Network", value: network.capitalized)
                        Divider()
                    }
                    DetailRow(label: "Received by", value: record.transport)
                }
                .card()

                if let reason = record.failureReason {
                    DetailGroup("What Happened") {
                        DataText(reason)
                            .foregroundStyle(record.outcome == .failed ? Palette.criticalText : Color.secondary)
                            .card()
                    }
                }

                if let display, !display.primarySections.isEmpty {
                    // In the approval screen's order, so it reads as it did then.
                    DetailGroup("What You Saw") {
                        if !display.criticalRisks.isEmpty {
                            CriticalRiskCard(risks: display.criticalRisks)
                        }
                        ForEach(display.otherWarnings, id: \.self) { warning in
                            WarningCard(text: warning)
                        }
                        if display.highlight != nil {
                            // The sentence above says the rest.
                            RequestFacts(display: display) {
                                DetailRow(label: "Request", value: record.kind.label)
                            }
                        }
                        if case let .dao(action)? = display.highlight {
                            DAOCard(action: action)
                        }
                        if !display.extras.isEmpty {
                            SectionCard(section: DisplaySection(title: "Also in this request", fields: display.extras))
                        }
                        if display.highlight == nil {
                            RequestSectionsView(sections: display.actionsFirst)
                        }
                        // That's a summary; every field is one tap away.
                        if display.highlight != nil {
                            ExpandableCard(title: "Details") {
                                RequestSectionsView(sections: display.primarySections)
                            }
                        }
                    }
                }

                ExpandableCard(title: "Technical details") {
                    // The hash is shown first, from the record.
                    let fields = technicalFields + (display?.technicalSections.flatMap(\.fields) ?? [])
                        .filter { $0.label != "Transaction hash" && $0.label != "Signed digest" }
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(fields.enumerated()), id: \.offset) { index, field in
                            if index > 0 { Divider() }
                            DisplayFieldView(field: field)
                        }
                        if !record.payload.isEmpty {
                            Divider()
                            RawPayloadRow(payload: record.payload)
                        } else if let size = record.payloadSize, size > 0 {
                            Divider()
                            Text("The request's bytes (\(NearFormat.byteSize(size))) aren't kept for requests refused without being shown, or for older ones.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .card()
                    Text(ValueMenuHint.text)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }

                // This phone is meant to stay offline, so the link goes to another device as a QR code.
                if let explorerLink {
                    DetailGroup("Check on an Explorer") {
                        VStack(spacing: 12) {
                            QRCodeView(value: explorerLink)
                                .frame(maxWidth: 200)
                            Text("Scan with another phone's camera to see this transaction on nearblocks.io.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .card()
                        Text(record.network == nil
                            ? "It appears once your computer has sent the transaction. The network can't be told from the account names; this link is for mainnet."
                            : "It appears once your computer has sent the transaction.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                }

                // The whole card takes the tap, not only the words. It doesn't ask first: the screen
                // it goes back to offers Undo.
                Button(role: .destructive) {
                    model.deleteHistory(record)
                    dismiss()
                } label: {
                    Text("Delete from history")
                        .frame(maxWidth: .infinity)
                        .card()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.criticalText)
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(record.kind.label)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { answer != nil }, set: { if !$0 { answer = nil } })) {
            if let answer { AnswerAgainView(response: answer) }
        }
    }
}

/// A label and its value on one line; touch and hold to copy the value.
private struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
            Spacer(minLength: 12)
            DataText(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .valueMenu(value, title: label)
        }
    }
}

/// Cards under a heading, like a grouped list's section.
private struct DetailGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            content
        }
    }
}

/// The signed bytes. A contract deployment can be megabytes, so only the start is shown; the
/// menu copies everything (and offers a QR code when it fits in one).
private struct RawPayloadRow: View {
    let payload: Data

    private static let previewBytes = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Raw request (Borsh, base64), \(NearFormat.byteSize(payload.count))")
                .font(.caption)
                .foregroundStyle(.secondary)
            DataText(payload.prefix(RawPayloadRow.previewBytes).base64EncodedString()
                + (payload.count > RawPayloadRow.previewBytes ? "…" : ""))
                .font(.footnote.monospaced())
                .lineLimit(6)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .modifier(ValueMenu(value: { payload.base64EncodedString() }, isLong: true,
                            fitsQRCode: (payload.count + 2) / 3 * 4 <= QRCode.capacity, title: "Raw request"))
    }
}
