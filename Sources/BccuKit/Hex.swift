public enum Hex {
    /// "0a 1b 2c" (lowercase, space separated), like `BccuCrypto.hex` in the reference.
    public static func string(_ b: [UInt8]) -> String {
        let digits = Array("0123456789abcdef")
        var out = ""
        out.reserveCapacity(b.count * 3)
        for (i, byte) in b.enumerated() {
            if i > 0 { out.append(" ") }
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0x0F)])
        }
        return out
    }

    /// Parses hex, ignoring whitespace. Returns nil for odd length or non-hex characters.
    public static func bytes(_ s: String) -> [UInt8]? {
        var out = [UInt8]()
        var high: UInt8?
        for ch in s.utf8 {
            let v: UInt8
            switch ch {
            case 0x30...0x39: v = ch - 0x30
            case 0x61...0x66: v = ch - 0x61 + 10
            case 0x41...0x46: v = ch - 0x41 + 10
            case 0x20, 0x09, 0x0A, 0x0D: continue
            default: return nil
            }
            if let h = high { out.append(h << 4 | v); high = nil } else { high = v }
        }
        return high == nil ? out : nil
    }
}
