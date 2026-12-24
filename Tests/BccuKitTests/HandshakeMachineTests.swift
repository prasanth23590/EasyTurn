import XCTest
@testable import BccuKit

/// Simulated dash built from the same primitives.
private final class SimDash {
    let m1: [UInt8]
    var tempIv: [UInt8] = []
    var tempSecret: [UInt8] = []
    var pool: [[UInt8]] = []
    var salt: UInt8 = 0

    init(m1: [UInt8] = SystemRandomSource().nextBytes(16)) { self.m1 = m1 }

    func learn(m2: [UInt8]) {
        let r = BccuCrypto.computeTempIvAndSecret(m1: m1, m2: m2)
        tempIv = r.iv
        tempSecret = r.secret
    }

    /// Dash -> phone control indication: byte [2] = command.
    func control(_ cmd: UInt8) -> [UInt8] {
        salt &+= 1
        var plain = (0..<16).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ Int(salt) &* 13 &+ 0x21) }
        plain[2] = cmd
        return try! BccuCrypto.encryptControl(plain, key: tempSecret, iv: tempIv)
    }

    /// Decrypt a phone reply and return its command (byte [4]) after checking the 0xFF / 0x01 markers.
    func command(of reply: [UInt8], file: StaticString = #filePath, line: UInt = #line) -> UInt8 {
        let plain = try! BccuCrypto.decryptControl(reply, key: tempSecret, iv: tempIv)
        XCTAssertEqual(plain.count, 16, file: file, line: line)
        XCTAssertEqual(plain[2], 0xFF, file: file, line: line)
        XCTAssertEqual(plain[6], 0x01, file: file, line: line)
        return plain[4]
    }
}

private func writes(_ actions: [HandshakeMachine.Action]) -> [[UInt8]] {
    actions.compactMap { if case .writeAuthReply(let b) = $0 { return b } else { return nil } }
}
private func persisted(_ actions: [HandshakeMachine.Action]) -> [[[UInt8]]] {
    actions.compactMap { if case .persistKeyPool(let k) = $0 { return k } else { return nil } }
}
private func authenticated(_ actions: [HandshakeMachine.Action]) -> [Int] {
    actions.compactMap { if case .authenticated(let i) = $0 { return i } else { return nil } }
}

final class HandshakeMachineTests: XCTestCase {

    // MARK: Golden transcript replay

    func testGoldenTranscriptsReplayByteExact() {
        for scenario in Fixtures.list("handshakes") {
            let name = scenario["name"] as! String
            let pool: [[UInt8]]? = scenario["storedKeyPool"] is NSNull ? nil : hexList(scenario["storedKeyPool"])
            let rng = CountingRandomSource(start: UInt8(intOf(scenario["rngStart"])))
            var machine = HandshakeMachine(storedKeyPool: pool, isKnownBike: boolOf(scenario["isKnownBike"]),
                                           allowSilentReconnect: boolOf(scenario["allowSilentReconnect"]), rng: rng)
            for (i, step) in (scenario["steps"] as! [JSON]).enumerated() {
                let ctx = "\(name) step \(i) (\(step["label"] as! String))"
                XCTAssertEqual(Int(rng.counter), intOf(step["counterBefore"]), ctx)
                let actions = machine.handleAuthIndication(hexBytes(step["indication"]))
                XCTAssertEqual(Int(rng.counter), intOf(step["counterAfter"]), ctx)

                let w = writes(actions)
                if step["reply"] is NSNull {
                    XCTAssertTrue(w.isEmpty, ctx)
                } else {
                    XCTAssertEqual(w, [hexBytes(step["reply"])], ctx)
                }
                let p = persisted(actions)
                if step["persistedKeys"] is NSNull {
                    XCTAssertTrue(p.isEmpty, ctx)
                } else {
                    XCTAssertEqual(p, [hexList(step["persistedKeys"])], ctx)
                }
                XCTAssertEqual(!authenticated(actions).isEmpty, boolOf(step["authenticated"]), ctx)
                if step["activeKey"] is NSNull {
                    XCTAssertNil(machine.session, ctx)
                } else {
                    XCTAssertEqual(machine.session?.key, hexBytes(step["activeKey"]), ctx)
                    XCTAssertEqual(machine.session?.iv, hexBytes(step["tempIv"]), ctx)
                }
            }
        }
    }

    // MARK: Behaviour

    func testFreshPairing() throws {
        let dash = SimDash()
        let rng = SystemRandomSource()
        var m = HandshakeMachine(storedKeyPool: nil, isKnownBike: false, allowSilentReconnect: true, rng: rng)
        XCTAssertEqual(m.phase, .awaitingM1)
        XCTAssertNil(m.session)

        // m1 -> m2 (raw)
        var a = m.handleAuthIndication(dash.m1)
        XCTAssertEqual(m.phase, .awaitingControl)
        let m2 = try XCTUnwrap(writes(a).first)
        XCTAssertEqual(m2.count, 16)
        dash.learn(m2: m2)

        // HELLO -> HELLO
        a = m.handleAuthIndication(dash.control(0))
        XCTAssertEqual(dash.command(of: writes(a)[0]), 0)

        // GENERATE_KEYS -> persist + cmd 2
        let challenge = dash.control(1)
        a = m.handleAuthIndication(challenge)
        XCTAssertEqual(dash.command(of: writes(a)[0]), 2)
        let plainChallenge = try BccuCrypto.decryptControl(challenge, key: dash.tempSecret, iv: dash.tempIv)
        let expectedKeys = BccuCrypto.deriveSessionKeys(decryptedChallenge: plainChallenge,
                                                        mirrored: BccuCrypto.buildMirrored(plainChallenge),
                                                        tempIv: dash.tempIv, tempSecret: dash.tempSecret)
        XCTAssertEqual(persisted(a), [expectedKeys])
        XCTAssertNil(m.session)
        XCTAssertEqual(m.phase, .awaitingControl)

        // key select 16|5
        a = m.handleAuthIndication(dash.control(16 | 5))
        XCTAssertEqual(dash.command(of: writes(a)[0]), 21)
        XCTAssertEqual(authenticated(a), [5])
        XCTAssertEqual(m.phase, .authenticated(keyIndex: 5))
        let session = try XCTUnwrap(m.session)
        XCTAssertEqual(session.key, expectedKeys[5])
        XCTAssertEqual(session.iv, dash.tempIv)

        // Data plane round trip with the dash's view of the key
        let ct = try session.encrypt([3, 2], rng: rng)
        XCTAssertEqual(try BccuCrypto.decryptData(ct, key: expectedKeys[5], iv: dash.tempIv), [3, 2])
        XCTAssertEqual(try session.decrypt(ct), [3, 2])
    }

    func testKeyReselectAfterAuthSwitchesKeyWithoutSecondAuthenticated() throws {
        let dash = SimDash()
        var m = HandshakeMachine(storedKeyPool: nil, isKnownBike: false, allowSilentReconnect: true, rng: SystemRandomSource())
        dash.learn(m2: writes(m.handleAuthIndication(dash.m1))[0])
        _ = m.handleAuthIndication(dash.control(0))
        let a1 = m.handleAuthIndication(dash.control(1))
        let keys = persisted(a1)[0]
        XCTAssertEqual(authenticated(m.handleAuthIndication(dash.control(16 | 2))), [2])
        let a = m.handleAuthIndication(dash.control(16 | 11))
        XCTAssertEqual(dash.command(of: writes(a)[0]), 16 | 11)
        XCTAssertTrue(authenticated(a).isEmpty)
        XCTAssertEqual(m.phase, .authenticated(keyIndex: 11))
        XCTAssertEqual(m.session?.key, keys[11])
        // HELLO after auth is still answered (like the Kotlin service) and does not de-authenticate.
        XCTAssertEqual(dash.command(of: writes(m.handleAuthIndication(dash.control(0)))[0]), 0)
        XCTAssertEqual(m.phase, .authenticated(keyIndex: 11))
    }

    func testSilentReconnectWithStoredPool() throws {
        let pool = (0..<16).map { i in [UInt8](repeating: UInt8(i + 1), count: 16) }
        let dash = SimDash()
        var m = HandshakeMachine(storedKeyPool: pool, isKnownBike: true, allowSilentReconnect: true, rng: SystemRandomSource())
        dash.learn(m2: writes(m.handleAuthIndication(dash.m1))[0])
        var a = m.handleAuthIndication(dash.control(0))
        XCTAssertEqual(dash.command(of: writes(a)[0]), 1)   // GENERATE_KEYS
        XCTAssertTrue(persisted(a).isEmpty)
        a = m.handleAuthIndication(dash.control(16 | 9))
        XCTAssertEqual(dash.command(of: writes(a)[0]), 16 | 9)
        XCTAssertEqual(authenticated(a), [9])
        XCTAssertEqual(m.session?.key, pool[9])
    }

    func testStallFallbackEchoesHello() {
        let pool = (0..<16).map { i in [UInt8](repeating: UInt8(i + 1), count: 16) }
        let dash = SimDash()
        var m = HandshakeMachine(storedKeyPool: pool, isKnownBike: true, allowSilentReconnect: false, rng: SystemRandomSource())
        dash.learn(m2: writes(m.handleAuthIndication(dash.m1))[0])
        let a = m.handleAuthIndication(dash.control(0))
        XCTAssertEqual(dash.command(of: writes(a)[0]), 0)
        // Key select must not use the stored pool in this mode (it was never preloaded).
        let b = m.handleAuthIndication(dash.control(16 | 1))
        XCTAssertTrue(writes(b).isEmpty)
        XCTAssertNil(m.session)
    }

    func testKnownBikeWithoutPoolAndUnknownBikeWithPoolEchoHello() {
        let pool = (0..<16).map { i in [UInt8](repeating: UInt8(i + 1), count: 16) }
        for (p, known) in [(nil as [[UInt8]]?, true), (pool, false)] {
            let dash = SimDash()
            var m = HandshakeMachine(storedKeyPool: p, isKnownBike: known, allowSilentReconnect: true, rng: SystemRandomSource())
            dash.learn(m2: writes(m.handleAuthIndication(dash.m1))[0])
            XCTAssertEqual(dash.command(of: writes(m.handleAuthIndication(dash.control(0)))[0]), 0)
        }
    }

    func testKeySelectWithoutPoolOrOutOfRangeIsIgnored() {
        let dash = SimDash()
        var m = HandshakeMachine(storedKeyPool: nil, isKnownBike: false, allowSilentReconnect: true, rng: SystemRandomSource())
        dash.learn(m2: writes(m.handleAuthIndication(dash.m1))[0])
        XCTAssertTrue(writes(m.handleAuthIndication(dash.control(16 | 3))).isEmpty)
        XCTAssertEqual(m.phase, .awaitingControl)
        XCTAssertNil(m.session)
        // A short pool (< 16 keys) with an out-of-range index.
        let short = [[UInt8]](repeating: [UInt8](repeating: 9, count: 16), count: 4)
        var m2 = HandshakeMachine(storedKeyPool: short, isKnownBike: true, allowSilentReconnect: true, rng: SystemRandomSource())
        let d2 = SimDash()
        d2.learn(m2: writes(m2.handleAuthIndication(d2.m1))[0])
        _ = m2.handleAuthIndication(d2.control(0))
        XCTAssertTrue(writes(m2.handleAuthIndication(d2.control(16 | 7))).isEmpty)
        XCTAssertEqual(writes(m2.handleAuthIndication(d2.control(16 | 3))).count, 1)
    }

    func testM1LongerThan16UsesFirst16() {
        let dash = SimDash()
        var m = HandshakeMachine(storedKeyPool: nil, isKnownBike: false, allowSilentReconnect: true, rng: CountingRandomSource())
        let a = m.handleAuthIndication(dash.m1 + [1, 2, 3, 4])
        XCTAssertEqual(writes(a), [Array(0..<16)])
        dash.learn(m2: Array(0..<16))
        XCTAssertEqual(dash.command(of: writes(m.handleAuthIndication(dash.control(0)))[0]), 0)
    }

    // MARK: Robustness

    func testGarbageAndShortInputIsIgnored() {
        var m = HandshakeMachine(storedKeyPool: nil, isKnownBike: false, allowSilentReconnect: true, rng: SystemRandomSource())
        for len in [0, 1, 5, 15] {
            XCTAssertTrue(m.handleAuthIndication([UInt8](repeating: 0xAB, count: len)).isEmpty)
            XCTAssertEqual(m.phase, .awaitingM1)
        }
        let dash = SimDash()
        dash.learn(m2: writes(m.handleAuthIndication(dash.m1))[0])
        // Not a multiple of 16: AES refuses, machine logs and stays put.
        for len in [0, 1, 2, 3, 15, 17, 31] {
            let a = m.handleAuthIndication([UInt8](repeating: 0x5A, count: len))
            XCTAssertTrue(writes(a).isEmpty)
            XCTAssertEqual(m.phase, .awaitingControl)
        }
        // Unknown commands are ignored.
        for cmd: UInt8 in [3, 7, 15, 32, 200, 255] {
            XCTAssertTrue(m.handleAuthIndication(dash.control(cmd)).isEmpty)
        }
        XCTAssertEqual(m.phase, .awaitingControl)
    }

    func testGenerateKeysWithMultiBlockValueUsesFirstBlock() throws {
        let dash = SimDash()
        var m = HandshakeMachine(storedKeyPool: nil, isKnownBike: false, allowSilentReconnect: true, rng: SystemRandomSource())
        dash.learn(m2: writes(m.handleAuthIndication(dash.m1))[0])
        var plain = [UInt8](repeating: 0x33, count: 32)
        plain[2] = 1
        let a = m.handleAuthIndication(try BccuCrypto.encryptControl(plain, key: dash.tempSecret, iv: dash.tempIv))
        let first = Array(plain[0..<16])
        let expected = BccuCrypto.deriveSessionKeys(decryptedChallenge: first, mirrored: BccuCrypto.buildMirrored(first),
                                                    tempIv: dash.tempIv, tempSecret: dash.tempSecret)
        // CBC: block 0 decrypts independently of block 1, so the first 16 bytes equal `first`.
        XCTAssertEqual(persisted(a), [expected])
    }

    func testFuzzNeverCrashes() {
        let rng = SystemRandomSource()
        for round in 0..<20 {
            var m = HandshakeMachine(storedKeyPool: round % 2 == 0 ? nil : (0..<16).map { _ in rng.nextBytes(16) },
                                     isKnownBike: round % 3 != 0, allowSilentReconnect: round % 4 != 0, rng: rng)
            for _ in 0..<150 {
                let len = Int(rng.nextBytes(1)[0]) % 70
                _ = m.handleAuthIndication(rng.nextBytes(len))
            }
        }
        // Valid-shaped control messages with random commands after a real m1.
        let dash = SimDash()
        var m = HandshakeMachine(storedKeyPool: nil, isKnownBike: false, allowSilentReconnect: true, rng: rng)
        dash.learn(m2: writes(m.handleAuthIndication(dash.m1))[0])
        _ = m.handleAuthIndication(dash.control(1))
        for _ in 0..<500 {
            _ = m.handleAuthIndication(dash.control(rng.nextBytes(1)[0]))
        }
        XCTAssertNotNil(m.session)   // a key select (1 in 16 commands) succeeded after GENERATE_KEYS
    }
}
