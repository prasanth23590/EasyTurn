import XCTest
@testable import BccuKit

final class GoldenVectorTests: XCTestCase {
    private var key: [UInt8] { hexBytes(Fixtures.root["meta"].flatMap { ($0 as! JSON)["key"] }) }
    private var iv: [UInt8] { hexBytes(Fixtures.root["meta"].flatMap { ($0 as! JSON)["iv"] }) }

    func testFixtureIsPopulated() {
        XCTAssertGreaterThan(Fixtures.list("payloads").count, 200)
        XCTAssertEqual(Fixtures.list("handshakes").count, 5)
    }

    func testComputeTempIvAndSecret() {
        for v in Fixtures.list("computeTempIvAndSecret") {
            let r = BccuCrypto.computeTempIvAndSecret(m1: hexBytes(v["m1"]), m2: hexBytes(v["m2"]))
            XCTAssertEqual(r.iv, hexBytes(v["tempIv"]))
            XCTAssertEqual(r.secret, hexBytes(v["tempSecret"]))
        }
    }

    func testBuildMirrored() {
        for v in Fixtures.list("buildMirrored") {
            XCTAssertEqual(BccuCrypto.buildMirrored(hexBytes(v["input"])), hexBytes(v["output"]))
        }
    }

    func testDeriveSessionKeys() {
        for v in Fixtures.list("deriveSessionKeys") {
            let keys = BccuCrypto.deriveSessionKeys(decryptedChallenge: hexBytes(v["decrypted"]), mirrored: hexBytes(v["mirrored"]),
                                                    tempIv: hexBytes(v["tempIv"]), tempSecret: hexBytes(v["tempSecret"]))
            XCTAssertEqual(keys.count, 16)
            XCTAssertEqual(keys, hexList(v["keys"]))
        }
    }

    func testSHA512() {
        for v in Fixtures.list("sha512") {
            XCTAssertEqual(BccuCrypto.sha512(hexBytes(v["input"])), hexBytes(v["digest"]))
        }
    }

    func testAESCBC() throws {
        for v in Fixtures.list("aesCbc") {
            let k = hexBytes(v["key"]), i = hexBytes(v["iv"]), p = hexBytes(v["plain"]), c = hexBytes(v["cipher"])
            XCTAssertEqual(try BccuCrypto.aesCBC(p, key: k, iv: i, encrypt: true), c)
            XCTAssertEqual(try BccuCrypto.aesCBC(c, key: k, iv: i, encrypt: false), p)
        }
    }

    func testControlMessages() throws {
        for v in Fixtures.list("controlMessage") {
            let rng = CountingRandomSource(start: UInt8(intOf(v["counterStart"])))
            let msg = BccuCrypto.buildControlMessage(command: UInt8(truncatingIfNeeded: intOf(v["command"])), rng: rng)
            XCTAssertEqual(msg, hexBytes(v["message"]))
            let enc = try BccuCrypto.encryptControl(msg, key: hexBytes(v["key"]), iv: hexBytes(v["iv"]))
            XCTAssertEqual(enc, hexBytes(v["encrypted"]))
            XCTAssertEqual(try BccuCrypto.decryptControl(enc, key: hexBytes(v["key"]), iv: hexBytes(v["iv"])), hexBytes(v["decrypted"]))
            XCTAssertEqual(hexBytes(v["decrypted"]), msg)
        }
    }

    func testFrameAndUnframe() {
        for v in Fixtures.list("frame") {
            let rng = CountingRandomSource(start: UInt8(intOf(v["counterStart"])))
            let f = BccuCrypto.frame(hexBytes(v["input"]), rng: rng)
            XCTAssertEqual(f, hexBytes(v["output"]))
            XCTAssertEqual(f.count % 16, 0)
            XCTAssertEqual(Int(rng.counter), intOf(v["counterAfter"]))
            XCTAssertEqual(BccuCrypto.unframe(f), hexBytes(v["unframed"]))
        }
        for v in Fixtures.list("unframe") {
            XCTAssertEqual(BccuCrypto.unframe(hexBytes(v["input"])), hexBytes(v["output"]))
        }
        XCTAssertEqual(BccuCrypto.unframe([1, 2, 3]), [])   // Kotlin would throw; we never crash
    }

    func testEncryptData() throws {
        for v in Fixtures.list("encryptData") {
            let rng = CountingRandomSource(start: UInt8(intOf(v["counterStart"])))
            let enc = try BccuCrypto.encryptData(hexBytes(v["payload"]), key: key, iv: iv, rng: rng)
            XCTAssertEqual(enc, hexBytes(v["encrypted"]))
            XCTAssertEqual(try BccuCrypto.decryptData(enc, key: key, iv: iv), hexBytes(v["decrypted"]))
            XCTAssertEqual(hexBytes(v["decrypted"]), hexBytes(v["payload"]))
        }
    }

    func testElipse() {
        let vectors = Fixtures.list("elipse")
        XCTAssertGreaterThan(vectors.count, 100)
        for v in vectors {
            let text = unitsOf(v["text"]), max = intOf(v["max"]), expected = unitsOf(v["output"])
            XCTAssertEqual(BccuPayload.elipseUnits(text, max: max), expected, "text \(text) max \(max)")
            if isValidUTF16(text) && isValidUTF16(expected) {
                XCTAssertEqual(BccuPayload.elipse(String(decoding: text, as: UTF16.self), max: max),
                               String(decoding: expected, as: UTF16.self))
            }
        }
        // Kotlin cuts through a surrogate pair; a lone high surrogate must exist in the golden data.
        XCTAssertTrue(vectors.contains { v in
            unitsOf(v["output"]).contains { $0 >= 0xD800 && $0 <= 0xDBFF && !isValidUTF16(unitsOf(v["output"])) }
        })
    }

    func testAsciiClean() {
        for v in Fixtures.list("asciiClean") {
            let input = unitsOf(v["input"])
            let expected = String(decoding: unitsOf(v["output"]), as: UTF16.self)
            // Lone surrogates cannot live in a Swift String; the UTF-16 view of the repaired string is still non-ASCII.
            XCTAssertEqual(BccuPayload.asciiClean(String(decoding: input, as: UTF16.self)), expected)
        }
    }

    // MARK: Payloads

    private func plaintext(for v: JSON) -> [UInt8] {
        let p = v["params"] as! JSON
        let kind = v["kind"] as! String
        func vis() -> Visibility { Visibility(rawValue: UInt8(intOf(p["visibility"])))! }
        func optString(_ key: String) -> String? {
            p[key] is NSNull || p[key] == nil ? nil : String(decoding: unitsOf(p[key]), as: UTF16.self)
        }
        switch kind {
        case "turnIcon":
            let icon = TurnIcon(rawValue: UInt8(intOf(p["icon"])))!
            XCTAssertEqual(icon.wireName, p["name"] as? String)
            return BccuPayload.turnIcon(icon, visibility: vis())
        case "turnDistance", "turnInfo", "turnRoad", "eta", "remainingDistance":
            let units = unitsOf(p["text"])
            let max = ["turnDistance": 8, "turnInfo": 16, "turnRoad": 32, "eta": 8, "remainingDistance": 8][kind]!
            let viaUnits = BccuPayload.label(units: units, max: max, visibility: vis())
            if isValidUTF16(units) {
                let s = String(decoding: units, as: UTF16.self)
                let viaString: [UInt8]
                switch kind {
                case "turnDistance": viaString = BccuPayload.turnDistance(s, visibility: vis())
                case "turnInfo": viaString = BccuPayload.turnInfo(s, visibility: vis())
                case "turnRoad": viaString = BccuPayload.turnRoad(s, visibility: vis())
                case "eta": viaString = BccuPayload.eta(s, visibility: vis())
                default: viaString = BccuPayload.remainingDistance(s, visibility: vis())
                }
                XCTAssertEqual(viaString, viaUnits)
            }
            return viaUnits
        case "notification":
            let icon = NotificationIcon(rawValue: UInt8(intOf(p["icon"])))!
            let units = unitsOf(p["text"])
            let viaUnits = BccuPayload.notification(icon: icon, units: units, visibility: vis())
            if isValidUTF16(units) {
                XCTAssertEqual(BccuPayload.notification(icon: icon, text: String(decoding: units, as: UTF16.self), visibility: vis()), viaUnits)
            }
            return viaUnits
        case "navigationState":
            return BccuPayload.navigationState(guidanceOn: boolOf(p["guidanceOn"]), gpsIconOn: boolOf(p["gpsIconOn"]), volume: intOf(p["volume"]))
        case "waypointItem":
            return BccuPayload.waypointItem(responseCode: intOf(p["responseCode"]), phrase: optString("phrase"),
                                            nrListItems: intOf(p["nrListItems"]), itemId: intOf(p["itemId"]),
                                            title: optString("title"), description: optString("description"))
        case "emptyList":
            if boolOf(p["default"]) { return BccuPayload.emptyList() }
            return BccuPayload.emptyList(responseCode: intOf(p["responseCode"]), phrase: optString("phrase"))
        default:
            XCTFail("unknown kind \(kind)")
            return []
        }
    }

    func testAllPayloads() throws {
        let vectors = Fixtures.list("payloads")
        var kinds = Set<String>()
        for v in vectors {
            let kind = v["kind"] as! String
            kinds.insert(kind)
            let plain = plaintext(for: v)
            XCTAssertEqual(plain, hexBytes(v["plaintext"]), "\(kind) \(v["params"]!)")
            let rng = CountingRandomSource(start: UInt8(intOf(v["counterStart"])))
            let enc = try BccuCrypto.encryptData(plain, key: key, iv: iv, rng: rng)
            XCTAssertEqual(enc, hexBytes(v["encrypted"]), "\(kind) \(v["params"]!)")
        }
        XCTAssertEqual(kinds, ["turnIcon", "turnDistance", "turnInfo", "turnRoad", "eta", "remainingDistance",
                               "notification", "navigationState", "waypointItem", "emptyList"])
        XCTAssertEqual(vectors.filter { ($0["kind"] as! String) == "turnIcon" && intOf(($0["params"] as! JSON)["visibility"]) == 3 }.count, 58 + 2)
    }

    /// The JVM encodes an unpaired surrogate as '?'.
    func testLoneSurrogateEncodesAsQuestionMark() {
        // 3 + 2 units: "abc" + high + low = 5 units > max 4 -> cut to 1 unit... use max 8: "abcd" + emoji + "xyz"
        let units: [UInt16] = [0x61, 0x62, 0x63, 0x64, 0xD83D, 0xDE00, 0x78, 0x79, 0x7A]
        XCTAssertEqual(BccuPayload.label(units: units, max: 8), [3, 0x61, 0x62, 0x63, 0x64, 0x3F, 0x2E, 0x2E, 0x2E])
        XCTAssertEqual(BccuPayload.notification(icon: .information, units: [0xDC00, 0x61]), [3, 6, 0x3F, 0x61])
    }

    func testEnumsAndUUIDs() {
        XCTAssertEqual(TurnIcon.allCases.count, 58)
        XCTAssertEqual(TurnIcon.rabSect16LH.rawValue, 57)
        XCTAssertEqual(TurnIcon.rabSect3LH.wireName, "RAB_SECT_3_LH")
        XCTAssertEqual(TurnIcon.quiteLeft.wireName, "QUITE_LEFT")
        XCTAssertEqual(TurnIcon.goStraight.rawValue, 2)
        XCTAssertEqual(BccuUUIDs.authRequest, "71CED1AC-0701-44F5-9454-806FF70B3E02")
        XCTAssertEqual(BccuUUIDs.notification, "71CED1AC-070A-44F5-9454-806FF70B3E02")
        XCTAssertEqual(BccuUUIDs.make("070b"), BccuUUIDs.tbtNavRequest)
        XCTAssertEqual(Hex.string([0, 0x1B, 0xFF]), "00 1b ff")
        XCTAssertEqual(Hex.bytes("00 1B ff"), [0, 0x1B, 0xFF])
        XCTAssertNil(Hex.bytes("0"))
        XCTAssertNil(Hex.bytes("zz"))
    }
}
