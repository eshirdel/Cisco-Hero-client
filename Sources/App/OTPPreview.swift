import CryptoKit
import Foundation

struct OTPPreview: Sendable {
    private let key: Data
    let period = 30

    init?(secret: String) {
        var base32 = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if base32.lowercased().hasPrefix("base32:") {
            base32.removeFirst("base32:".count)
        }
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        let input = base32.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        let significant = input.prefix { $0 != "=" }
        guard input.dropFirst(significant.count).allSatisfy({ $0 == "=" }) else { return nil }

        var current = 0
        var bitCount = 0
        var bytes = Data()
        for character in significant.utf8 {
            guard let index = alphabet.firstIndex(of: character) else { return nil }
            current = (current << 5) | index
            bitCount += 5
            if bitCount >= 8 {
                bitCount -= 8
                bytes.append(UInt8(current >> bitCount))
                current &= (1 << bitCount) - 1
            }
        }
        guard bytes.count >= 5, bitCount < 5, current == 0 else { return nil }
        key = bytes
    }

    func value(at date: Date, digits: Int = 6) -> String {
        let seconds = UInt64(max(0, date.timeIntervalSince1970))
        var counter = (seconds / UInt64(period)).bigEndian
        let message = withUnsafeBytes(of: &counter) { Data($0) }
        let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: key)))
        let start = Int(mac[19] & 0x0f)
        let number = (UInt32(mac[start] & 0x7f) << 24) |
                     (UInt32(mac[start + 1]) << 16) |
                     (UInt32(mac[start + 2]) << 8) |
                      UInt32(mac[start + 3])
        let modulus: UInt32 = digits == 8 ? 100_000_000 : 1_000_000
        return String(format: "%0*u", digits, number % modulus)
    }

    func maskedCode(at date: Date) -> String {
        String(value(at: date).prefix(3)) + "•••"
    }

    func remaining(at date: Date) -> Int {
        period - (Int(max(0, date.timeIntervalSince1970)) % period)
    }
}
