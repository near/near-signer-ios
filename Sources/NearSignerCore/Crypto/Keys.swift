import Foundation

/// BIP-32 derivation path, in one of the phrase's two SLIP-10 trees. NEAR uses hardened
/// components only. The ed25519 tree is SLIP-10's (`ed25519 seed`); the ML-DSA-65 tree is
/// NEP-649's (`ML-DSA-65 seed`), at the same paths: `m/44'/397'/0'/0'/1'` is Account 1 in either.
/// The path alone doesn't say which tree; `keyType` does, and the transports carry it as a flag.
public struct BIP32Path: Hashable, Codable, Sendable, CustomStringConvertible {
    public static let hardenedOffset: UInt32 = 0x8000_0000
    /// Default path of the NEAR Ledger app and of `near-cli-rs ... sign-with-ledger`.
    public static let ledgerDefault = BIP32Path(hardened: [44, 397, 0, 0, 1])
    /// Default path of `near-cli-rs` seed-phrase import (`m/44'/397'/0'`).
    public static let nearCliSeedPhraseDefault = BIP32Path(hardened: [44, 397, 0])

    public var components: [UInt32]
    /// The tree the path is in: ed25519 (SLIP-10) or ML-DSA-65 (NEP-649).
    public var keyType: KeyType

    public init(components: [UInt32], keyType: KeyType = .ed25519) {
        self.components = components
        self.keyType = keyType
    }

    public init(hardened indexes: [UInt32], keyType: KeyType = .ed25519) {
        self.components = indexes.map { $0 | BIP32Path.hardenedOffset }
        self.keyType = keyType
    }

    /// The same path in another tree.
    public func inTree(_ keyType: KeyType) -> BIP32Path {
        BIP32Path(components: components, keyType: keyType)
    }

    private enum CodingKeys: String, CodingKey {
        case components, keyType
    }

    /// Lists written before the ML-DSA-65 tree existed carry no key type: ed25519.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        components = try container.decode([UInt32].self, forKey: .components)
        keyType = try container.decodeIfPresent(KeyType.self, forKey: .keyType) ?? .ed25519
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(components, forKey: .components)
        if keyType != .ed25519 { try container.encode(keyType, forKey: .keyType) }
    }

    static let mlDsaSuffix = " (ML-DSA-65)"

    /// Parses `m/44'/397'/0'/0'/1'` (the `m/` prefix is optional; `h` or `'` marks hardened), in
    /// the `keyType` tree; a trailing ` (ML-DSA-65)`, as `description` writes it, selects that tree.
    public init?(_ string: String, keyType: KeyType = .ed25519) {
        var text = string.trimmingCharacters(in: .whitespaces)
        self.keyType = keyType
        if text.hasSuffix(BIP32Path.mlDsaSuffix) {
            text.removeLast(BIP32Path.mlDsaSuffix.count)
            self.keyType = .mlDsa65
        }
        var parts = text.split(separator: "/").map(String.init)
        if parts.first == "m" { parts.removeFirst() }
        guard !parts.isEmpty, parts.count <= 10 else { return nil }
        var components: [UInt32] = []
        for part in parts {
            var text = part
            var hardened = false
            if text.hasSuffix("'") || text.hasSuffix("h") || text.hasSuffix("H") {
                hardened = true
                text.removeLast()
            }
            guard let value = UInt32(text), value < BIP32Path.hardenedOffset else { return nil }
            components.append(hardened ? value | BIP32Path.hardenedOffset : value)
        }
        self.components = components
    }

    /// Big-endian u32 per component, no count prefix (NEAR Ledger app wire format).
    public var serialized: Data {
        var data = Data()
        for component in components {
            withUnsafeBytes(of: component.bigEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// The wire form carries no tree: the transport's flag gives `keyType`.
    public init?(serialized data: Data, keyType: KeyType = .ed25519) {
        guard !data.isEmpty, data.count % 4 == 0 else { return nil }
        let bytes = [UInt8](data)
        components = stride(from: 0, to: bytes.count, by: 4).map { offset in
            bytes[offset..<(offset + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        }
        self.keyType = keyType
    }

    public var isFullyHardened: Bool { components.allSatisfy { $0 >= BIP32Path.hardenedOffset } }

    /// The path alone, as wallets write it.
    public var pathText: String {
        "m/" + components.map { component in
            component >= BIP32Path.hardenedOffset ? "\(component - BIP32Path.hardenedOffset)'" : "\(component)"
        }.joined(separator: "/")
    }

    /// The path, marked ` (ML-DSA-65)` in that tree.
    public var description: String {
        keyType == .mlDsa65 ? pathText + BIP32Path.mlDsaSuffix : pathText
    }
}

public enum KeyError: Error, Equatable, CustomStringConvertible {
    case nonHardenedPath(String)
    case invalidSecretKey(String)
    case noKey
    case locked
    /// The user cancelled the Face ID / passcode prompt. Treated as a rejection.
    case authenticationCancelled
    /// The operating system has no ML-DSA-65 (it arrived with iOS 26 and macOS 26).
    case mlDsaUnavailable
    /// A single-key wallet asked for the other key type's tree.
    case wrongKeyType(has: KeyType, asked: KeyType)

    public var description: String {
        switch self {
        case let .nonHardenedPath(path): return "ed25519 supports hardened derivation only (\(path))"
        case let .invalidSecretKey(reason): return "invalid secret key: \(reason)"
        case .noKey: return "no signing key is configured"
        case .locked: return "the key is locked"
        case .authenticationCancelled: return "authentication was cancelled"
        case .mlDsaUnavailable: return "ML-DSA-65 keys need iOS 26 or macOS 26"
        case let .wrongKeyType(has, asked):
            return "this wallet holds one \(has.displayName) key and has no \(asked.displayName) key"
        }
    }
}

/// SLIP-0010 hardened-only derivation. The master key string picks the tree: `ed25519 seed` for
/// ed25519 keys (SLIP-10, as a Ledger derives them), `ML-DSA-65 seed` for ML-DSA-65 seeds (NEP-649,
/// the 32-byte ξ that `ML-DSA.KeyGen_internal` expands). Same algorithm, same paths, unrelated keys.
public enum SLIP10 {
    public static let ed25519Label = "ed25519 seed"
    public static let mlDsa65Label = "ML-DSA-65 seed"

    /// The master key string of `keyType`'s tree.
    public static func label(for keyType: KeyType) -> String {
        keyType == .mlDsa65 ? mlDsa65Label : ed25519Label
    }

    /// The 32-byte node secret at `path`, in the tree `path.keyType` names.
    public static func derive(seed: Data, path: BIP32Path) throws -> Data {
        try derive(secret: seed, path: path).data
    }

    /// Derives into wiped-on-release memory and overwrites the intermediate keys. The seed is
    /// read in place, never copied.
    static func derive<Seed: ContiguousBytes>(secret seed: Seed, path: BIP32Path) throws -> SecretBytes {
        guard path.isFullyHardened else { throw KeyError.nonHardenedPath(path.description) }
        var digest = seed.withUnsafeBytes { hmac(key: Data(label(for: path.keyType).utf8), message: $0) }
        defer { digest.resetBytes(in: 0..<digest.count) }
        // 0x00 || parent key || index: allocated once at full size, so it is never moved.
        var data = Data(count: 37)
        defer { data.resetBytes(in: 0..<data.count) }
        for component in path.components {
            data.replaceSubrange(1..<33, with: digest.prefix(32))
            withUnsafeBytes(of: component.bigEndian) { data.replaceSubrange(33..<37, with: $0) }
            var chainCode = Data(digest.suffix(32))
            digest.resetBytes(in: 0..<digest.count)
            digest = hmac(key: chainCode, message: data)
            chainCode.resetBytes(in: 0..<chainCode.count)
        }
        return SecretBytes(digest.prefix(32))
    }

    private static func hmac<Message: DataProtocol>(key: Data, message: Message) -> Data {
        Data(HMAC<SHA512>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }
}

/// Secret material stored on the device, held in memory that is wiped when released.
///
/// A recovery phrase yields keys in two trees at the same paths: ed25519 (SLIP-10, as a Ledger
/// derives them) and ML-DSA-65 (NEP-649: a 32-byte seed from which FIPS 204's
/// `ML-DSA.KeyGen_internal` expands the key pair). An imported key is one key of one type. The
/// iPhone app can also keep an ML-DSA-65 key in the Secure Enclave, where no seed ever exists
/// outside the chip; see the app's key vault.
public enum KeyMaterial: Equatable, Sendable {
    /// 64-byte BIP-39 seed. Any hardened path can be derived from it, in either tree.
    case bip39Seed(SecretBytes)
    /// A single 32-byte ed25519 private key (seed). It answers every ed25519 path.
    case ed25519(SecretBytes)
    /// A single ML-DSA-65 key as its 32-byte seed. It answers every ML-DSA-65 path.
    case mlDsa65(SecretBytes)

    /// The key type of a single key; nil for a phrase, which has both.
    public var singleKeyType: KeyType? {
        switch self {
        case .bip39Seed: return nil
        case .ed25519: return .ed25519
        case .mlDsa65: return .mlDsa65
        }
    }

    /// The ed25519 key at `path` (which must be in the ed25519 tree).
    public func privateKey(for path: BIP32Path) throws -> Curve25519.Signing.PrivateKey {
        guard path.keyType == .ed25519 else { throw KeyError.wrongKeyType(has: .ed25519, asked: path.keyType) }
        switch self {
        case let .bip39Seed(seed):
            return try Curve25519.Signing.PrivateKey(rawRepresentation: SLIP10.derive(secret: seed, path: path))
        case let .ed25519(secret):
            return try Curve25519.Signing.PrivateKey(rawRepresentation: secret)
        case .mlDsa65:
            throw KeyError.wrongKeyType(has: .mlDsa65, asked: .ed25519)
        }
    }

    /// The raw public key at `path`, in its tree: 32 bytes for ed25519, 1952 for ML-DSA-65.
    public func publicKey(for path: BIP32Path) throws -> Data {
        switch path.keyType {
        case .ed25519, .secp256k1:
            return try privateKey(for: path).publicKey.rawRepresentation
        case .mlDsa65:
            guard #available(iOS 26, macOS 26, watchOS 26, tvOS 26, visionOS 26, *) else { throw KeyError.mlDsaUnavailable }
            return try withMLDSA65(path: path) { $0.publicKey.rawRepresentation }
        }
    }

    /// Signs the 32-byte digest NEAR hashes a request to with the key at `path`: ed25519, or pure
    /// ML-DSA-65 (empty context) in that tree. The result carries the key type and public key.
    public func sign(_ digest: Data, path: BIP32Path) throws -> SignResult {
        switch path.keyType {
        case .ed25519, .secp256k1:
            let key = try privateKey(for: path)
            return SignResult(signature: try key.signature(for: digest), publicKey: key.publicKey.rawRepresentation,
                              keyType: .ed25519)
        case .mlDsa65:
            guard #available(iOS 26, macOS 26, watchOS 26, tvOS 26, visionOS 26, *) else { throw KeyError.mlDsaUnavailable }
            return try withMLDSA65(path: path) {
                SignResult(signature: try $0.signature(for: digest), publicKey: $0.publicKey.rawRepresentation,
                           keyType: .mlDsa65)
            }
        }
    }

    /// The ML-DSA-65 key at `path`: derived from a phrase in the NEP-649 tree, or the single
    /// imported seed.
    @available(iOS 26, macOS 26, watchOS 26, tvOS 26, visionOS 26, *)
    private func withMLDSA65<T>(path: BIP32Path, _ body: (MLDSA65.PrivateKey) throws -> T) throws -> T {
        switch self {
        case let .bip39Seed(seed):
            return try KeyMaterial.withMLDSA65(seed: try SLIP10.derive(secret: seed, path: path), body)
        case let .mlDsa65(seed):
            return try KeyMaterial.withMLDSA65(seed: seed, body)
        case .ed25519:
            throw KeyError.wrongKeyType(has: .ed25519, asked: .mlDsa65)
        }
    }

    /// Expands the seed into a key for the duration of `body`. CryptoKit has ML-DSA-65 from iOS 26
    /// and macOS 26 (swift-crypto on Linux always has it); callers on older systems throw
    /// `mlDsaUnavailable` instead, so the app still runs there with ed25519 keys.
    @available(iOS 26, macOS 26, watchOS 26, tvOS 26, visionOS 26, *)
    private static func withMLDSA65<T>(seed: SecretBytes, _ body: (MLDSA65.PrivateKey) throws -> T) throws -> T {
        let key = try seed.withUnsafeBytes { try MLDSA65.PrivateKey(seedRepresentation: $0, publicKey: nil) }
        return try body(key)
    }

    /// Checks an ML-DSA-65 signature over `digest`: tests and the simulator; a host verifies with
    /// its own library, the network with nearcore.
    public static func verifyMLDSA65(signature: Data, digest: Data, publicKey: Data) throws -> Bool {
        if #available(iOS 26, macOS 26, watchOS 26, tvOS 26, visionOS 26, *) {
            return try MLDSA65.PublicKey(rawRepresentation: publicKey).isValidSignature(signature, for: digest)
        }
        throw KeyError.mlDsaUnavailable
    }

    public var derivesFromPath: Bool {
        if case .bip39Seed = self { return true }
        return false
    }

    /// Compact storage format: 1 tag byte + secret bytes. The caller should wipe the result
    /// (`resetBytes`) once stored.
    public var serialized: Data {
        let (tag, secret): (UInt8, SecretBytes)
        switch self {
        case let .bip39Seed(seed): (tag, secret) = (1, seed)
        case let .ed25519(key): (tag, secret) = (2, key)
        case let .mlDsa65(seed): (tag, secret) = (3, seed)
        }
        // Built in place, so no other copy of the secret is left behind.
        var result = Data(capacity: 1 + secret.count)
        result.append(tag)
        secret.withUnsafeBytes { result.append(contentsOf: $0) }
        return result
    }

    public init(serialized data: Data) throws {
        guard let tag = data.first else { throw KeyError.invalidSecretKey("empty") }
        let body = data.dropFirst()
        switch (tag, body.count) {
        case (1, 64): self = .bip39Seed(SecretBytes(body))
        case (2, 32): self = .ed25519(SecretBytes(body))
        case (3, 32): self = .mlDsa65(SecretBytes(body))
        default: throw KeyError.invalidSecretKey("unknown stored format")
        }
    }

    /// The secret of a recovery phrase: the BIP-39 seed, from which both trees derive. Any valid
    /// phrase recovers its keys (NEP-649); a new phrase has 24 words, since fewer than 18 cap an
    /// ML-DSA-65 key below its own strength.
    public static func fromMnemonic(_ phrase: String, passphrase: String = "") throws -> KeyMaterial {
        let words = BIP39.normalize(phrase)
        var entropy = try BIP39.validate(words)
        entropy.resetBytes(in: 0..<entropy.count)
        var seed = BIP39.seed(from: words, passphrase: passphrase)
        defer { seed.resetBytes(in: 0..<seed.count) }
        return .bip39Seed(SecretBytes(seed))
    }

    /// Parses NEAR's `ed25519:<base58>` secret key (64 bytes: seed + public key, or a bare 32-byte
    /// seed), or an ML-DSA-65 secret key as NEP-645 writes it: `ml-dsa-65:<base58>` of the 32-byte
    /// seed ξ (the canonical form). The 4032-byte expanded form (legacy) is recognized by its length
    /// and refused with its own message: the phone can neither turn it back into a seed nor sign
    /// with it. Any other length is rejected.
    public static func fromNearSecretKey(_ string: String) throws -> KeyMaterial {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ml-dsa-65:") {
            guard var bytes = Base58.decode(String(trimmed.dropFirst("ml-dsa-65:".count))) else {
                throw KeyError.invalidSecretKey("not valid base58")
            }
            defer { bytes.resetBytes(in: 0..<bytes.count) }
            switch bytes.count {
            case 32:
                return .mlDsa65(SecretBytes(bytes))
            case 4032:
                throw KeyError.invalidSecretKey(
                    "this is an expanded ML-DSA-65 secret key (4032 bytes); NEAR Signer needs the 32-byte seed form")
            default:
                throw KeyError.invalidSecretKey("an ML-DSA-65 secret key is a 32-byte seed, not \(bytes.count) bytes")
            }
        }
        guard trimmed.hasPrefix("ed25519:") else {
            throw KeyError.invalidSecretKey("expected the ed25519: or ml-dsa-65: prefix")
        }
        guard var bytes = Base58.decode(String(trimmed.dropFirst("ed25519:".count))) else {
            throw KeyError.invalidSecretKey("not valid base58")
        }
        defer { bytes.resetBytes(in: 0..<bytes.count) }
        switch bytes.count {
        case 32:
            return .ed25519(SecretBytes(bytes))
        case 64:
            let seed = SecretBytes(bytes.prefix(32))
            let key = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
            guard key.publicKey.rawRepresentation == bytes.suffix(32) else {
                throw KeyError.invalidSecretKey("public key half does not match the private key")
            }
            return .ed25519(seed)
        default:
            throw KeyError.invalidSecretKey("expected 32 or 64 bytes, got \(bytes.count)")
        }
    }
}

public extension Curve25519.Signing.PublicKey {
    /// `ed25519:<base58>`
    var nearString: String { "ed25519:" + Base58.encode(rawRepresentation) }
}
