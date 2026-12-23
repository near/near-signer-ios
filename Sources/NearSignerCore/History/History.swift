import Foundation

/// One entry in the signing history. Every request that reached the user (or was refused
/// automatically) is recorded, whether it was approved, rejected or failed.
public struct HistoryRecord: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case transaction
        case delegateAction
        case message
        case publicKey
    }

    public enum Outcome: String, Codable, Sendable {
        case approved
        case rejected
        case failed
    }

    public var id: UUID
    public var date: Date
    public var kind: Kind
    public var outcome: Outcome
    /// Transport the request arrived on, for example "Bluetooth".
    public var transport: String
    public var path: String
    /// One-line summary, for example "Transfer 1.5 NEAR to bob.near".
    public var title: String
    public var signerId: String?
    public var receiverId: String?
    /// Every account the request moved tokens to (`RequestDisplay.recipients`): with tokens,
    /// `receiverId` is the token's contract. Absent in records written by older versions.
    public var recipients: [String]?
    public var network: String?
    /// NEAR transaction hash (base58) for transactions, or the signed digest otherwise.
    public var hash: String?
    /// `ed25519:<base58>` public key that signed (or would have signed).
    public var publicKey: String?
    /// `ed25519:<base58>` signature, present only for approved requests.
    public var signature: String?
    /// Raw request payload (Borsh), kept so the details screen can decode it again. Empty for
    /// requests refused without being shown, and for old ones beyond the storage budget.
    public var payload: Data
    /// Size of the original payload, also when it is not kept.
    public var payloadSize: Int?
    public var failureReason: String?
    /// Icon category of the request. Absent in records written by older versions.
    public var symbol: DisplaySymbol?
    /// The session of the camera transfer that was approved, so its answer can be shown again.
    /// Absent for other transports and in records written by older versions.
    public var cameraSession: UInt32?

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        kind: Kind,
        outcome: Outcome,
        transport: String,
        path: String,
        title: String,
        signerId: String? = nil,
        receiverId: String? = nil,
        network: String? = nil,
        hash: String? = nil,
        publicKey: String? = nil,
        signature: String? = nil,
        payload: Data = Data(),
        failureReason: String? = nil,
        symbol: DisplaySymbol? = nil,
        payloadSize: Int? = nil,
        recipients: [String]? = nil,
        cameraSession: UInt32? = nil
    ) {
        self.id = id
        self.date = date
        self.kind = kind
        self.outcome = outcome
        self.transport = transport
        self.path = path
        self.title = title
        self.signerId = signerId
        self.receiverId = receiverId
        self.network = network
        self.hash = hash
        self.publicKey = publicKey
        self.signature = signature
        self.payload = payload
        self.failureReason = failureReason
        self.symbol = symbol
        self.payloadSize = payloadSize ?? payload.count
        self.recipients = recipients
        self.cameraSession = cameraSession
    }

    /// The answer the phone showed the computer's camera, byte for byte, for a code closed too
    /// early. It holds only what was already approved: the signature, or the shared public key.
    public var cameraAnswer: OpticalResponse? {
        guard outcome == .approved, let cameraSession else { return nil }
        let result = kind == .publicKey
            ? publicKey.flatMap(PublicKey.init(string:))?.raw
            : signature.flatMap(Signature.init(string:))?.raw
        return result.map { OpticalResponse(sessionId: cameraSession, status: .ok, result: $0) }
    }

    /// `recipients`, read from the payload when the record is too old to name them.
    var transferRecipients: [String] {
        if let recipients { return recipients }
        guard [.send, .withdraw, .deposit, .multiple].contains(symbol), !payload.isEmpty else { return [] }
        return PreparedRequest(record: self)?.display.recipients ?? []
    }
}

extension Sequence where Element == HistoryRecord {
    /// Whether an approved transfer to `recipient` is among these. Rejected and failed requests
    /// don't count: a computer can send those at will, and must not make a stranger look familiar.
    public func hasApprovedTransfer(to recipient: String) -> Bool {
        contains { $0.outcome == .approved && $0.transferRecipients.contains(recipient) }
    }
}

/// Signing history persisted as a JSON file. The iOS app passes `.completeFileProtection`
/// so the file is encrypted with a key that is unavailable while the device is locked.
public actor HistoryStore {
    public nonisolated let fileURL: URL?
    private let writeOptions: Data.WritingOptions
    private let excludedFromBackup: Bool
    private let maxRecords: Int
    private var records: [HistoryRecord]

    private let maxPayloadBytes: Int
    private var pendingWrite: Task<Void, Never>?
    /// How long a deferred write waits, so a burst of automatic refusals costs one write.
    private let writeDelay: UInt64 = 2_000_000_000

    /// - Parameters:
    ///   - fileURL: nil keeps the history in memory only.
    ///   - maxPayloadBytes: raw payloads are kept for the newest records up to this total; older
    ///     records keep their hash, title and fields but not the bytes (contract code is large).
    ///   - excludedFromBackup: keeps the file out of iCloud and computer backups (Apple platforms).
    ///     The history holds signed requests, NEP-413 sign-in messages included.
    public init(fileURL: URL?, writeOptions: Data.WritingOptions = [.atomic], excludedFromBackup: Bool = false,
                maxRecords: Int = 2000, maxPayloadBytes: Int = 16 * 1024 * 1024) {
        self.fileURL = fileURL
        self.writeOptions = writeOptions
        self.excludedFromBackup = excludedFromBackup
        self.maxRecords = maxRecords
        self.maxPayloadBytes = maxPayloadBytes
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let decoded = try? HistoryStore.decoder.decode([HistoryRecord].self, from: data) {
            self.records = decoded
        } else {
            self.records = []
        }
        // A file written before the flag existed.
        if excludedFromBackup, let fileURL { HistoryStore.excludeFromBackup(fileURL) }
    }

    /// Reads the file again. The iOS app calls it once protected data is available: a launch while
    /// the phone is locked cannot read a file with complete protection.
    public func reload() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let decoded = try? HistoryStore.decoder.decode([HistoryRecord].self, from: data) else { return }
        records = decoded
    }

    /// Newest first.
    public func all() -> [HistoryRecord] { records }

    public func record(id: UUID) -> HistoryRecord? { records.first { $0.id == id } }

    /// - Parameter deferWrite: writes the file a moment later, together with whatever else
    ///   arrives meanwhile (for automatic refusals, which a host can send in bulk).
    public func append(_ record: HistoryRecord, deferWrite: Bool = false) throws {
        records.insert(record, at: 0)
        trim()
        if deferWrite {
            schedulePersist()
        } else {
            try persist()
        }
    }

    /// Puts back an entry that was just deleted, where it was: by its date, newest first. Does
    /// nothing if it is there.
    public func restore(_ record: HistoryRecord) throws {
        guard !records.contains(where: { $0.id == record.id }) else { return }
        records.insert(record, at: records.firstIndex { $0.date <= record.date } ?? records.endIndex)
        trim()
        try persist()
    }

    private func trim() {
        // Over the limit, the oldest refused or failed requests go first: a host sending junk must
        // not be able to push approved signatures out of the history.
        while records.count > maxRecords {
            if let index = records.lastIndex(where: { $0.outcome != .approved }) {
                records.remove(at: index)
            } else {
                records.removeLast()
            }
        }
        // Over the payload budget, refused and failed requests lose their bytes first, oldest
        // first, then approved ones.
        var total = records.reduce(0) { $0 + $1.payload.count }
        for approved in [false, true] where total > maxPayloadBytes {
            for index in records.indices.reversed() where total > maxPayloadBytes
                && !records[index].payload.isEmpty && (records[index].outcome == .approved) == approved {
                total -= records[index].payload.count
                records[index].payload = Data()
            }
        }
    }

    /// Writes a deferred change now (when the app goes to the background).
    public func flush() throws {
        guard pendingWrite != nil else { return }
        try persist()
    }

    private func schedulePersist() {
        guard fileURL != nil, pendingWrite == nil else { return }
        let delay = writeDelay
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            await self?.writePending()
        }
    }

    private func writePending() {
        guard pendingWrite != nil else { return }
        try? persist()
    }

    public func delete(id: UUID) throws {
        records.removeAll { $0.id == id }
        try persist()
    }

    public func clear() throws {
        records.removeAll()
        try persist()
    }

    private func persist() throws {
        pendingWrite?.cancel()
        pendingWrite = nil
        guard let fileURL else { return }
        let data = try HistoryStore.encoder.encode(records)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: writeOptions)
        // An atomic write replaces the file, and the new one starts without the flag.
        if excludedFromBackup { HistoryStore.excludeFromBackup(fileURL) }
    }

    private static func excludeFromBackup(_ fileURL: URL) {
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = fileURL
        try? url.setResourceValues(values)
        #endif
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
