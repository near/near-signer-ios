import Foundation

/// The message carried by the request frames: what the Ledger APDU would carry, with the
/// instruction in front. The instruction's bit 0x80 marks a payload sent compressed (its length,
/// then raw DEFLATE), which `init(message:)` inflates: from there the request is the same. Bit
/// 0x40 selects the ML-DSA-65 tree, as P1's bit 0x40 does over Bluetooth.
public struct OpticalRequest: Equatable, Sendable {
    public enum Kind: UInt8, Sendable {
        case transaction = 0x02
        case publicKey = 0x04
        case nep413 = 0x07
        case nep366 = 0x08
    }

    /// Set on the instruction byte when the payload is compressed.
    public static let compressedFlag: UInt8 = 0x80
    /// Set on the instruction byte for the ML-DSA-65 tree (NEP-649); clear for ed25519.
    public static let mlDsa65Flag: UInt8 = 0x40

    public var kind: Kind
    public var path: BIP32Path
    public var payload: Data

    public init(kind: Kind, path: BIP32Path, payload: Data) {
        self.kind = kind
        self.path = path
        self.payload = payload
    }

    /// Nil if `parse` refuses the message.
    public init?(message: Data) {
        guard case let .success(request) = OpticalRequest.parse(message) else { return nil }
        self = request
    }

    /// The request, or the status word the phone answers instead, as over Bluetooth: `6D00` for an
    /// unknown instruction, `B00B` for a path that isn't a NEAR account path (5 hardened levels
    /// under 44'/397', as the APDUs require), and `6A80` for a message too short, a public key
    /// request with a payload, or a compressed payload that doesn't inflate to exactly the length
    /// it declares (1 to `NearAPDU.maxPayload` bytes).
    public static func parse(_ message: Data) -> Result<OpticalRequest, StatusWord> {
        let bytes = Data(message)
        let headerLength = 1 + NearAPDU.pathLength
        guard bytes.count >= headerLength else { return .failure(.invalidData) }
        guard let kind = Kind(rawValue: bytes[0] & ~(OpticalRequest.compressedFlag | OpticalRequest.mlDsa65Flag)) else {
            return .failure(.insNotSupported)
        }
        let keyType: KeyType = bytes[0] & OpticalRequest.mlDsa65Flag != 0 ? .mlDsa65 : .ed25519
        guard let path = BIP32Path(serialized: bytes.subdata(in: 1..<headerLength), keyType: keyType),
              AccountBook.isValidAccountPath(path) else { return .failure(.badPath) }
        var payload = bytes.subdata(in: headerLength..<bytes.count)
        if bytes[0] & OpticalRequest.compressedFlag != 0 {
            guard kind != .publicKey, payload.count >= 4 else { return .failure(.invalidData) }
            let length = Int(payload.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            guard length >= 1, length <= NearAPDU.maxPayload,
                  let inflated = try? Inflate.inflate(payload.dropFirst(4), expectedLength: length) else { return .failure(.invalidData) }
            payload = inflated
        }
        if kind == .publicKey, !payload.isEmpty { return .failure(.invalidData) }
        return .success(OpticalRequest(kind: kind, path: path, payload: payload))
    }

    /// The instruction byte: the kind, with the tree's flag.
    var instruction: UInt8 {
        kind.rawValue | (path.keyType == .mlDsa65 ? OpticalRequest.mlDsa65Flag : 0)
    }

    public var message: Data {
        Data([instruction]) + path.serialized + payload
    }

    /// The compressed form of the message, from the payload's raw DEFLATE bytes (the core has no
    /// encoder; computers compress, the phone inflates). The payload's own length goes in front.
    public func message(deflatedPayload: Data) -> Data {
        var bytes = Data([instruction | OpticalRequest.compressedFlag]) + path.serialized
        bytes.append(bigEndian: UInt32(payload.count))
        bytes.append(deflatedPayload)
        return bytes
    }

    /// Nil for a public key request.
    public var signKind: SignerService.SignKind? {
        switch kind {
        case .transaction: return .transaction
        case .nep413: return .nep413
        case .nep366: return .nep366
        case .publicKey: return nil
        }
    }
}

/// The phone's answer: `02 | session id | status | result | CRC-32`, shown as one QR code and as
/// typed text in Crockford base32, or, when that is too long for one code (an ML-DSA-65 key or
/// signature), as a loop of `NSR1:` frames carrying the same bytes.
public struct OpticalResponse: Equatable, Sendable {
    static let type: UInt8 = 0x02
    /// The most characters one QR code holds (byte mode, error correction M, version 40): longer
    /// answers go as frames. The text still works pasted.
    public static let singleCodeLimit = 2331
    /// Answer frames hold less than request frames: a webcam reads a phone's screen poorly, and a
    /// code with larger squares that reads the first time beats a denser one that takes several.
    /// Not smaller than this, though: every further code makes the loop longer. 300 bytes make a QR
    /// code 65 squares across at error correction L.
    public static let frameFragmentSize = 300

    public var sessionId: UInt32
    public var status: StatusWord
    /// The signature (64 bytes ed25519, 3309 ML-DSA-65) or public key (32 or 1952 bytes); empty
    /// on an error. The length says which.
    public var result: Data

    public init(sessionId: UInt32, status: StatusWord, result: Data) {
        self.sessionId = sessionId
        self.status = status
        self.result = result
    }

    /// Reads typed or scanned text: forgiving about case, spaces and look-alike letters, strict
    /// about the checksum.
    public init?(text: String) {
        guard let bytes = Base32Crockford.decode(text) else { return nil }
        self.init(bytes: bytes)
    }

    /// Reads the bytes a loop of answer frames carried.
    public init?(bytes: Data) {
        let bytes = Data(bytes)
        guard bytes.count >= 11, bytes[0] == OpticalResponse.type else { return nil }
        let body = bytes.prefix(bytes.count - 4)
        let crc = bytes.suffix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard CRC32.checksum(body) == crc,
              let status = StatusWord(rawValue: UInt16(bytes[5]) << 8 | UInt16(bytes[6])) else { return nil }
        sessionId = bytes[1..<5].reduce(0) { $0 << 8 | UInt32($1) }
        self.status = status
        result = Data(body.dropFirst(7))
    }

    /// The answer's bytes, checksum included: what the text encodes and the frames carry.
    public var bytes: Data {
        var bytes = Data(capacity: 11 + result.count)
        bytes.append(OpticalResponse.type)
        bytes.append(bigEndian: sessionId)
        bytes.append(UInt8(status.rawValue >> 8))
        bytes.append(UInt8(status.rawValue & 0xFF))
        bytes.append(result)
        bytes.append(bigEndian: CRC32.checksum(bytes))
        return bytes
    }

    public var text: String { Base32Crockford.encode(bytes) }

    /// Whether the text fits one QR code; otherwise the phone shows `frames`.
    public var fitsOneCode: Bool { text.count <= OpticalResponse.singleCodeLimit }

    /// The answer as a loop of `NSR1:` frames, under the request's session id so the reader can
    /// tell which request it answers.
    public func frames() throws -> OpticalSender {
        try OpticalSender(message: bytes, sessionId: sessionId, fragmentSize: OpticalResponse.frameFragmentSize,
                          prefix: OpticalFrame.answerPrefix)
    }

    /// The text in groups of five, for reading out or typing.
    public var groupedText: String {
        let characters = Array(text)
        return stride(from: 0, to: characters.count, by: 5)
            .map { String(characters[$0..<min($0 + 5, characters.count)]) }
            .joined(separator: " ")
    }
}
