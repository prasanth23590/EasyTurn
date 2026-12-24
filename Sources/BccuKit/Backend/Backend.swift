// Backend selection:
//   AES-128-CBC: CommonCrypto (CCCrypt) on Apple, pure Swift elsewhere (Linux CI only).
//   SHA-512:     CryptoKit on Apple, pure Swift elsewhere (Linux CI only).
// The pure-Swift fallbacks are NOT hardened (not constant time); they exist so `swift test` runs on Linux.

#if canImport(CommonCrypto)
import CommonCrypto

enum AESBackend {
    static func cbc(_ input: [UInt8], key: [UInt8], iv: [UInt8], encrypt: Bool) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: input.count)
        var moved = 0
        let status = out.withUnsafeMutableBytes { outPtr in
            CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(0), // no padding, CBC (ECB flag not set)
                    key, key.count, iv,
                    input, input.count,
                    outPtr.baseAddress, outPtr.count, &moved)
        }
        guard status == Int32(kCCSuccess), moved == input.count else { throw BccuError.backendFailure }
        return out
    }
}
#else
enum AESBackend {
    static func cbc(_ input: [UInt8], key: [UInt8], iv: [UInt8], encrypt: Bool) throws -> [UInt8] {
        let aes = PureAES128(key: key)
        var out = [UInt8]()
        out.reserveCapacity(input.count)
        var chain = iv
        var offset = 0
        while offset < input.count {
            let block = Array(input[offset..<(offset + 16)])
            if encrypt {
                var x = [UInt8](repeating: 0, count: 16)
                for i in 0..<16 { x[i] = block[i] ^ chain[i] }
                let c = aes.encryptBlock(x)
                out += c
                chain = c
            } else {
                let p = aes.decryptBlock(block)
                for i in 0..<16 { out.append(p[i] ^ chain[i]) }
                chain = block
            }
            offset += 16
        }
        return out
    }
}
#endif

#if canImport(CryptoKit)
import CryptoKit

enum SHA512Backend {
    static func digest(_ input: [UInt8]) -> [UInt8] { Array(SHA512.hash(data: input)) }
}
#else
enum SHA512Backend {
    static func digest(_ input: [UInt8]) -> [UInt8] { PureSHA512.digest(input) }
}
#endif
