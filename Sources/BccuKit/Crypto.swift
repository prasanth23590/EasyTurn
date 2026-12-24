public enum BccuError: Error, Equatable, Sendable {
    case invalidKeyLength
    case invalidIVLength
    /// AES-CBC without padding needs a multiple of 16 bytes.
    case invalidInputLength
    case backendFailure
}

/// Byte-exact port of `BccuCrypto.kt`.
public enum BccuCrypto {
    // MARK: AES / SHA

    /// AES-128-CBC, no padding (`AES/CBC/NoPadding`). Empty input yields empty output.
    public static func aesCBC(_ input: [UInt8], key: [UInt8], iv: [UInt8], encrypt: Bool) throws -> [UInt8] {
        guard key.count == 16 else { throw BccuError.invalidKeyLength }
        guard iv.count == 16 else { throw BccuError.invalidIVLength }
        guard input.count % 16 == 0 else { throw BccuError.invalidInputLength }
        if input.isEmpty { return [] }
        return try AESBackend.cbc(input, key: key, iv: iv, encrypt: encrypt)
    }

    public static func sha512(_ input: [UInt8]) -> [UInt8] { SHA512Backend.digest(input) }

    // MARK: Framing (data plane)

    /// `16 random ‖ data ‖ random fill ‖ padLen`. RNG use: `nextBytes(16)`, then `nextBytes(fillLen)` iff fillLen > 0.
    public static func frame(_ data: [UInt8], rng: RandomSource) -> [UInt8] {
        let padLen = 16 - (data.count % 16)
        let total = data.count + 16 + padLen
        var out = [UInt8](repeating: 0, count: total)
        let prefix = fixed(rng.nextBytes(16), 16)
        out.replaceSubrange(0..<16, with: prefix)
        out.replaceSubrange(16..<(16 + data.count), with: data)
        let fillStart = 16 + data.count
        let fillLen = total - 1 - fillStart
        if fillLen > 0 {
            out.replaceSubrange(fillStart..<(fillStart + fillLen), with: fixed(rng.nextBytes(fillLen), fillLen))
        }
        out[total - 1] = UInt8(padLen)
        return out
    }

    /// Inverse of `frame`. Empty stays empty. Input shorter than 16 bytes makes the Kotlin original throw;
    /// here it yields an empty array instead (never crashes).
    public static func unframe(_ data: [UInt8]) -> [UInt8] {
        if data.isEmpty { return data }
        guard data.count >= 16 else { return [] }
        let padLen = Int(data[data.count - 1])
        let body = Array(data[16...])
        let end = max(body.count - padLen, 0)
        return Array(body[0..<end])
    }

    public static func encryptData(_ payload: [UInt8], key: [UInt8], iv: [UInt8], rng: RandomSource) throws -> [UInt8] {
        try aesCBC(frame(payload, rng: rng), key: key, iv: iv, encrypt: true)
    }

    public static func decryptData(_ message: [UInt8], key: [UInt8], iv: [UInt8]) throws -> [UInt8] {
        unframe(try aesCBC(message, key: key, iv: iv, encrypt: false))
    }

    // MARK: Control plane (raw AES, no framing)

    public static func encryptControl(_ block: [UInt8], key: [UInt8], iv: [UInt8]) throws -> [UInt8] {
        try aesCBC(block, key: key, iv: iv, encrypt: true)
    }

    public static func decryptControl(_ message: [UInt8], key: [UInt8], iv: [UInt8]) throws -> [UInt8] {
        try aesCBC(message, key: key, iv: iv, encrypt: false)
    }

    /// 16 random bytes with `[2] = 0xFF`, `[4] = command`, `[6] = 0x01`.
    public static func buildControlMessage(command: UInt8, rng: RandomSource) -> [UInt8] {
        var msg = fixed(rng.nextBytes(16), 16)
        msg[2] = 0xFF
        msg[4] = command
        msg[6] = 0x01
        return msg
    }

    // MARK: Handshake key schedule

    /// `tempIv = m1[8..<16] ‖ m2[0..<8]`, `tempSecret = m2[8..<16] ‖ m1[0..<8]`.
    /// Inputs shorter than 16 bytes are zero-padded (the Kotlin original would throw).
    public static func computeTempIvAndSecret(m1: [UInt8], m2: [UInt8]) -> (iv: [UInt8], secret: [UInt8]) {
        let a = fixed(m1, 16), b = fixed(m2, 16)
        return (Array(a[8..<16]) + Array(b[0..<8]), Array(b[8..<16]) + Array(a[0..<8]))
    }

    /// Bytes [8, 16) of the challenge mirrored into a 16-byte palindrome.
    public static func buildMirrored(_ decryptedChallenge: [UInt8]) -> [UInt8] {
        let d = fixed(decryptedChallenge, 16)
        var out = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            out[i] = d[8 + i]
            out[15 - i] = d[8 + i]
        }
        return out
    }

    /// 4 rotations of [challenge, mirrored, tempIv, tempSecret]; SHA-512 of each 64-byte concatenation, split into 4 keys.
    public static func deriveSessionKeys(decryptedChallenge: [UInt8], mirrored: [UInt8],
                                         tempIv: [UInt8], tempSecret: [UInt8]) -> [[UInt8]] {
        let base = [fixed(decryptedChallenge, 16), fixed(mirrored, 16), fixed(tempIv, 16), fixed(tempSecret, 16)]
        var keys = [[UInt8]]()
        for rot in 0..<4 {
            var buf = [UInt8]()
            buf.reserveCapacity(64)
            for slot in 0..<4 { buf += base[(slot + rot) % 4] }
            let digest = sha512(buf)
            for chunk in 0..<4 { keys.append(Array(digest[(chunk * 16)..<(chunk * 16 + 16)])) }
        }
        return keys
    }

    /// First `n` bytes of `a`, zero-padded if shorter.
    static func fixed(_ a: [UInt8], _ n: Int) -> [UInt8] {
        if a.count == n { return a }
        if a.count > n { return Array(a[0..<n]) }
        return a + [UInt8](repeating: 0, count: n - a.count)
    }
}
