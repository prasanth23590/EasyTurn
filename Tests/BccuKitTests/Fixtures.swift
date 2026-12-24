import Foundation
@testable import BccuKit

typealias JSON = [String: Any]

enum Fixtures {
    static let root: JSON = {
        guard let url = Bundle.module.url(forResource: "golden_vectors", withExtension: "json", subdirectory: "Fixtures")
                ?? Bundle.module.url(forResource: "golden_vectors", withExtension: "json") else {
            fatalError("golden_vectors.json not found in test bundle")
        }
        let data = try! Data(contentsOf: url)
        return try! JSONSerialization.jsonObject(with: data) as! JSON
    }()

    static func list(_ key: String) -> [JSON] { root[key] as! [JSON] }
}

func hexBytes(_ any: Any?) -> [UInt8] {
    guard let s = any as? String, let b = Hex.bytes(s) else { fatalError("bad hex: \(String(describing: any))") }
    return b
}

func hexList(_ any: Any?) -> [[UInt8]] { (any as! [Any]).map { hexBytes($0) } }

func unitsOf(_ any: Any?) -> [UInt16] { (any as! [Any]).map { UInt16(($0 as! NSNumber).intValue) } }

func intOf(_ any: Any?) -> Int { (any as! NSNumber).intValue }

func boolOf(_ any: Any?) -> Bool { (any as! NSNumber).boolValue }

extension Array where Element == UInt8 {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}

func isValidUTF16(_ u: [UInt16]) -> Bool {
    String(decoding: u, as: UTF16.self).utf16.elementsEqual(u)
}
