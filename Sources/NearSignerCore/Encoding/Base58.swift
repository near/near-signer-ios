import Foundation

/// Bitcoin-alphabet Base58, as used by NEAR for keys, signatures and hashes.
public enum Base58 {
    private static let alphabet = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".utf8)
    private static let decodeTable: [Int8] = {
        var table = [Int8](repeating: -1, count: 128)
        for (index, character) in alphabet.enumerated() {
            table[Int(character)] = Int8(index)
        }
        return table
    }()

    /// Works on four bytes and five digits at a time: a quantum-safe key or signature is thousands
    /// of bytes, and the time grows with the square of the length.
    public static func encode(_ data: Data) -> String {
        let bytes = [UInt8](data)
        let zeros = bytes.prefix(while: { $0 == 0 }).count
        let limbBase: UInt64 = 656_356_768 // 58^5
        /// Base 58^5, the least significant first.
        var limbs: [UInt32] = []
        limbs.reserveCapacity((bytes.count - zeros) * 138 / 500 + 2)
        var index = zeros
        while index < bytes.count {
            // The first group takes the odd bytes, so every later one is whole.
            let size = (bytes.count - index) % 4 == 0 ? 4 : (bytes.count - index) % 4
            var carry: UInt64 = 0
            for byte in bytes[index..<(index + size)] { carry = carry << 8 | UInt64(byte) }
            for position in limbs.indices {
                carry += UInt64(limbs[position]) << UInt64(8 * size)
                limbs[position] = UInt32(carry % limbBase)
                carry /= limbBase
            }
            while carry > 0 {
                limbs.append(UInt32(carry % limbBase))
                carry /= limbBase
            }
            index += size
        }
        var digits: [UInt8] = []
        digits.reserveCapacity(limbs.count * 5)
        for limb in limbs {
            var rest = limb
            for _ in 0..<5 {
                digits.append(alphabet[Int(rest % 58)])
                rest /= 58
            }
        }
        // The most significant limb may not need all of its five digits.
        while digits.last == alphabet[0] { digits.removeLast() }
        return String(repeating: "1", count: zeros) + String(decoding: digits.reversed(), as: UTF8.self)
    }

    /// Longest accepted input: decoding is quadratic, and the largest value this signer reads (an
    /// expanded ML-DSA-65 secret key, 4,032 bytes, which it recognizes to refuse it) is about
    /// 5,510 characters.
    public static let maxDecodeLength = 5600

    public static func decode(_ string: String) -> Data? {
        guard string.utf8.count <= maxDecodeLength else { return nil }
        let characters = Array(string.utf8)
        let zeros = characters.prefix(while: { $0 == UInt8(ascii: "1") }).count
        var bytes = [UInt8](repeating: 0, count: characters.count * 733 / 1000 + 1)
        var length = 0
        for character in characters[zeros...] {
            guard character < 128 else { return nil }
            let value = decodeTable[Int(character)]
            guard value >= 0 else { return nil }
            var carry = Int(value)
            var index = 0
            var position = bytes.count - 1
            while carry != 0 || index < length {
                carry += 58 * Int(bytes[position])
                bytes[position] = UInt8(carry % 256)
                carry /= 256
                index += 1
                position -= 1
            }
            length = index
        }
        return Data(repeating: 0, count: zeros) + Data(bytes.suffix(length))
    }
}

public extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }

    init?(hexString: String) {
        var string = hexString
        if string.hasPrefix("0x") { string.removeFirst(2) }
        guard string.count % 2 == 0 else { return nil }
        var data = Data(capacity: string.count / 2)
        var index = string.startIndex
        while index < string.endIndex {
            let next = string.index(index, offsetBy: 2)
            guard let byte = UInt8(string[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        self = data
    }

    var base58: String { Base58.encode(self) }
}
