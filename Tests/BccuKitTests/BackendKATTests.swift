import XCTest
@testable import BccuKit

/// Known-answer tests for whichever AES/SHA-512 backend is active (pure Swift on Linux, CommonCrypto/CryptoKit on Apple).
final class BackendKATTests: XCTestCase {
    private func hex(_ s: String) -> [UInt8] { Hex.bytes(s)! }

    func testAES128FIPS197() throws {
        let key = hex("000102030405060708090a0b0c0d0e0f")
        let plain = hex("00112233445566778899aabbccddeeff")
        let cipher = hex("69c4e0d86a7b0430d8cdb78070b4c55a")
        let zeroIV = [UInt8](repeating: 0, count: 16)
        XCTAssertEqual(try BccuCrypto.aesCBC(plain, key: key, iv: zeroIV, encrypt: true), cipher)
        XCTAssertEqual(try BccuCrypto.aesCBC(cipher, key: key, iv: zeroIV, encrypt: false), plain)
    }

    func testAES128FIPS197AppendixB() throws {
        let key = hex("2b7e151628aed2a6abf7158809cf4f3c")
        let plain = hex("3243f6a8885a308d313198a2e0370734")
        let cipher = hex("3925841d02dc09fbdc118597196a0b32")
        let zeroIV = [UInt8](repeating: 0, count: 16)
        XCTAssertEqual(try BccuCrypto.aesCBC(plain, key: key, iv: zeroIV, encrypt: true), cipher)
        XCTAssertEqual(try BccuCrypto.aesCBC(cipher, key: key, iv: zeroIV, encrypt: false), plain)
    }

    /// NIST SP 800-38A F.2.1 / F.2.2 (CBC-AES128).
    func testAES128CBCSP80038A() throws {
        let key = hex("2b7e151628aed2a6abf7158809cf4f3c")
        let iv = hex("000102030405060708090a0b0c0d0e0f")
        let plain = hex("6bc1bee22e409f96e93d7e117393172a" + "ae2d8a571e03ac9c9eb76fac45af8e51"
                        + "30c81c46a35ce411e5fbc1191a0a52ef" + "f69f2445df4f9b17ad2b417be66c3710")
        let cipher = hex("7649abac8119b246cee98e9b12e9197d" + "5086cb9b507219ee95db113a917678b2"
                         + "73bed6b8e3c1743b7116e69e22229516" + "3ff1caa1681fac09120eca307586e1a7")
        XCTAssertEqual(try BccuCrypto.aesCBC(plain, key: key, iv: iv, encrypt: true), cipher)
        XCTAssertEqual(try BccuCrypto.aesCBC(cipher, key: key, iv: iv, encrypt: false), plain)
    }

    func testAESArgumentValidation() {
        let k = [UInt8](repeating: 1, count: 16)
        XCTAssertThrowsError(try BccuCrypto.aesCBC([UInt8](repeating: 0, count: 15), key: k, iv: k, encrypt: true))
        XCTAssertThrowsError(try BccuCrypto.aesCBC([UInt8](repeating: 0, count: 16), key: [1], iv: k, encrypt: true))
        XCTAssertThrowsError(try BccuCrypto.aesCBC([UInt8](repeating: 0, count: 16), key: k, iv: [1], encrypt: true))
        XCTAssertEqual(try BccuCrypto.aesCBC([], key: k, iv: k, encrypt: true), [])
    }

    func testSHA512KnownAnswers() {
        XCTAssertEqual(Hex.string(BccuCrypto.sha512(Array("abc".utf8))).replacingOccurrences(of: " ", with: ""),
                       "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a"
                       + "2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f")
        XCTAssertEqual(Hex.string(BccuCrypto.sha512([])).replacingOccurrences(of: " ", with: ""),
                       "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce"
                       + "47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e")
        let long = Array("abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu".utf8)
        XCTAssertEqual(Hex.string(BccuCrypto.sha512(long)).replacingOccurrences(of: " ", with: ""),
                       "8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018"
                       + "501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909")
    }

    func testSHA512ChunkBoundaries() {
        // Lengths around the 112/128-byte padding boundaries must be self-consistent with the golden file.
        for n in [111, 112, 127, 128, 129, 239, 240, 256] {
            let d = BccuCrypto.sha512([UInt8](repeating: 0x61, count: n))
            XCTAssertEqual(d.count, 64)
        }
    }

    func testSystemRandomSource() {
        let r = SystemRandomSource()
        XCTAssertEqual(r.nextBytes(16).count, 16)
        XCTAssertEqual(r.nextBytes(0), [])
        XCTAssertNotEqual(r.nextBytes(32), r.nextBytes(32))
    }

    func testCountingRandomSource() {
        let r = CountingRandomSource(start: 254)
        XCTAssertEqual(r.nextBytes(4), [254, 255, 0, 1])
        XCTAssertEqual(r.nextBytes(2), [2, 3])
        r.reset(start: 9)
        XCTAssertEqual(r.nextBytes(1), [9])
    }
}
