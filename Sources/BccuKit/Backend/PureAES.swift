#if !canImport(CommonCrypto)
// Pure-Swift AES-128 (FIPS-197), single-block encrypt/decrypt. Linux-CI fallback only.

struct PureAES128 {
    private static let sbox: [UInt8] = {
        // Generate the S-box: multiplicative inverse in GF(2^8) followed by the affine transform.
        var sbox = [UInt8](repeating: 0, count: 256)
        var p: UInt8 = 1, q: UInt8 = 1
        repeat {
            // p *= 3
            p = p ^ (p << 1) ^ ((p & 0x80) != 0 ? 0x1B : 0)
            // q /= 3
            q ^= q << 1
            q ^= q << 2
            q ^= q << 4
            if q & 0x80 != 0 { q ^= 0x09 }
            let x = q ^ rotl(q, 1) ^ rotl(q, 2) ^ rotl(q, 3) ^ rotl(q, 4)
            sbox[Int(p)] = x ^ 0x63
        } while p != 1
        sbox[0] = 0x63
        return sbox
    }()

    private static let invSbox: [UInt8] = {
        var inv = [UInt8](repeating: 0, count: 256)
        for i in 0..<256 { inv[Int(sbox[i])] = UInt8(i) }
        return inv
    }()

    private static func rotl(_ x: UInt8, _ n: UInt8) -> UInt8 { (x << n) | (x >> (8 - n)) }

    private static func xtime(_ x: UInt8) -> UInt8 { (x << 1) ^ ((x & 0x80) != 0 ? 0x1B : 0) }

    private static func mul(_ a: UInt8, _ b: UInt8) -> UInt8 {
        var a = a, b = b, r: UInt8 = 0
        while b != 0 {
            if b & 1 != 0 { r ^= a }
            a = xtime(a)
            b >>= 1
        }
        return r
    }

    private var roundKeys: [[UInt8]] = []   // 11 round keys of 16 bytes

    init(key: [UInt8]) {
        precondition(key.count == 16)
        var w = [[UInt8]](repeating: [0, 0, 0, 0], count: 44)
        for i in 0..<4 { w[i] = Array(key[(4 * i)..<(4 * i + 4)]) }
        var rcon: UInt8 = 1
        for i in 4..<44 {
            var t = w[i - 1]
            if i % 4 == 0 {
                t = [t[1], t[2], t[3], t[0]].map { PureAES128.sbox[Int($0)] }
                t[0] ^= rcon
                rcon = PureAES128.xtime(rcon)
            }
            w[i] = (0..<4).map { w[i - 4][$0] ^ t[$0] }
        }
        var rks = [[UInt8]]()
        for r in 0..<11 {
            var rk = [UInt8]()
            for j in 0..<4 { rk.append(contentsOf: w[4 * r + j]) }
            rks.append(rk)
        }
        roundKeys = rks
    }

    private func addRoundKey(_ s: inout [UInt8], _ round: Int) {
        for i in 0..<16 { s[i] ^= roundKeys[round][i] }
    }

    // State is column-major: s[4*c + r].
    func encryptBlock(_ block: [UInt8]) -> [UInt8] {
        var s = block
        addRoundKey(&s, 0)
        for round in 1...10 {
            for i in 0..<16 { s[i] = PureAES128.sbox[Int(s[i])] }
            // ShiftRows
            var t = s
            for c in 0..<4 { for r in 0..<4 { t[4 * c + r] = s[4 * ((c + r) % 4) + r] } }
            s = t
            if round != 10 {
                for c in 0..<4 {
                    let a0 = s[4 * c], a1 = s[4 * c + 1], a2 = s[4 * c + 2], a3 = s[4 * c + 3]
                    s[4 * c] = PureAES128.mul(a0, 2) ^ PureAES128.mul(a1, 3) ^ a2 ^ a3
                    s[4 * c + 1] = a0 ^ PureAES128.mul(a1, 2) ^ PureAES128.mul(a2, 3) ^ a3
                    s[4 * c + 2] = a0 ^ a1 ^ PureAES128.mul(a2, 2) ^ PureAES128.mul(a3, 3)
                    s[4 * c + 3] = PureAES128.mul(a0, 3) ^ a1 ^ a2 ^ PureAES128.mul(a3, 2)
                }
            }
            addRoundKey(&s, round)
        }
        return s
    }

    func decryptBlock(_ block: [UInt8]) -> [UInt8] {
        var s = block
        addRoundKey(&s, 10)
        for round in stride(from: 9, through: 0, by: -1) {
            // InvShiftRows
            var t = s
            for c in 0..<4 { for r in 0..<4 { t[4 * ((c + r) % 4) + r] = s[4 * c + r] } }
            s = t
            for i in 0..<16 { s[i] = PureAES128.invSbox[Int(s[i])] }
            addRoundKey(&s, round)
            if round != 0 {
                for c in 0..<4 {
                    let a0 = s[4 * c], a1 = s[4 * c + 1], a2 = s[4 * c + 2], a3 = s[4 * c + 3]
                    s[4 * c] = PureAES128.mul(a0, 14) ^ PureAES128.mul(a1, 11) ^ PureAES128.mul(a2, 13) ^ PureAES128.mul(a3, 9)
                    s[4 * c + 1] = PureAES128.mul(a0, 9) ^ PureAES128.mul(a1, 14) ^ PureAES128.mul(a2, 11) ^ PureAES128.mul(a3, 13)
                    s[4 * c + 2] = PureAES128.mul(a0, 13) ^ PureAES128.mul(a1, 9) ^ PureAES128.mul(a2, 14) ^ PureAES128.mul(a3, 11)
                    s[4 * c + 3] = PureAES128.mul(a0, 11) ^ PureAES128.mul(a1, 13) ^ PureAES128.mul(a2, 9) ^ PureAES128.mul(a3, 14)
                }
            }
        }
        return s
    }
}
#endif
