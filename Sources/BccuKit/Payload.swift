/// Plaintext payload builders (before frame + encrypt). Byte-exact port of `BccuProtocol.kt`.
///
/// All text handling uses UTF-16 code-unit semantics like Kotlin `String.length` / `substring`, and the UTF-8
/// encoding mirrors Kotlin `String.toByteArray(UTF_8)`: an unpaired surrogate (which can appear when a cut
/// splits a surrogate pair) is encoded as `?` (0x3F).
public enum BccuPayload {
    public static let turnDistanceMax = 8
    public static let turnInfoMax = 16
    public static let turnRoadMax = 32
    public static let etaMax = 8
    public static let remainingDistanceMax = 8
    public static let notificationMax = 16
    public static let waypointPhraseMax = 32
    public static let waypointTitleMax = 32

    // MARK: Text primitives

    /// Kotlin `elipse` on UTF-16 code units: unchanged if it fits; hard cut if `max <= 3`; else cut to `max-3` + "...".
    public static func elipseUnits(_ text: [UInt16], max: Int) -> [UInt16] {
        let max = Swift.max(max, 0)
        if text.count <= max { return text }
        if max <= 3 { return Array(text[0..<max]) }
        return Array(text[0..<(max - 3)]) + [0x2E, 0x2E, 0x2E]
    }

    /// `String` convenience for `elipseUnits`. A cut through a surrogate pair cannot be represented in a Swift
    /// `String`; such a lone surrogate comes back as U+FFFD. The payload builders do not go through this.
    public static func elipse(_ text: String, max: Int) -> String {
        String(decoding: elipseUnits(Array(text.utf16), max: max), as: UTF16.self)
    }

    /// UTF-8 encoding of UTF-16 units as the JVM does it: valid pairs -> 4 bytes, unpaired surrogates -> '?'.
    public static func utf8(units: [UInt16]) -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(units.count)
        var i = 0
        while i < units.count {
            let u = UInt32(units[i])
            i += 1
            var scalar = u
            if u >= 0xD800 && u <= 0xDBFF {
                if i < units.count, units[i] >= 0xDC00, units[i] <= 0xDFFF {
                    scalar = 0x10000 + ((u - 0xD800) << 10) + (UInt32(units[i]) - 0xDC00)
                    i += 1
                } else {
                    out.append(0x3F); continue
                }
            } else if u >= 0xDC00 && u <= 0xDFFF {
                out.append(0x3F); continue
            }
            switch scalar {
            case 0..<0x80:
                out.append(UInt8(scalar))
            case 0x80..<0x800:
                out.append(UInt8(0xC0 | (scalar >> 6)))
                out.append(UInt8(0x80 | (scalar & 0x3F)))
            case 0x800..<0x10000:
                out.append(UInt8(0xE0 | (scalar >> 12)))
                out.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
                out.append(UInt8(0x80 | (scalar & 0x3F)))
            default:
                out.append(UInt8(0xF0 | (scalar >> 18)))
                out.append(UInt8(0x80 | ((scalar >> 12) & 0x3F)))
                out.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
                out.append(UInt8(0x80 | (scalar & 0x3F)))
            }
        }
        return out
    }

    // MARK: Icons / state

    public static func turnIcon(_ icon: TurnIcon, visibility: Visibility = .full) -> [UInt8] {
        [visibility.rawValue, icon.rawValue]
    }

    /// `[flags][volume]`: flags bit0 = guidanceOn, bit1 = gpsIconOn; volume 0-100 or 255 (unset), masked to a byte.
    public static func navigationState(guidanceOn: Bool, gpsIconOn: Bool, volume: Int = 255) -> [UInt8] {
        let flags: UInt8 = (guidanceOn ? 1 : 0) | ((gpsIconOn ? 1 : 0) << 1)
        return [flags, UInt8(truncatingIfNeeded: volume)]
    }

    // MARK: Labels

    /// `[visibility] ‖ UTF-8(elipse(text, max))`, from raw UTF-16 units.
    public static func label(units: [UInt16], max: Int, visibility: Visibility = .full) -> [UInt8] {
        [visibility.rawValue] + utf8(units: elipseUnits(units, max: max))
    }

    public static func label(_ text: String, max: Int, visibility: Visibility = .full) -> [UInt8] {
        label(units: Array(text.utf16), max: max, visibility: visibility)
    }

    public static func turnDistance(_ text: String, visibility: Visibility = .full) -> [UInt8] {
        label(text, max: turnDistanceMax, visibility: visibility)
    }
    public static func turnInfo(_ text: String, visibility: Visibility = .full) -> [UInt8] {
        label(text, max: turnInfoMax, visibility: visibility)
    }
    public static func turnRoad(_ text: String, visibility: Visibility = .full) -> [UInt8] {
        label(text, max: turnRoadMax, visibility: visibility)
    }
    public static func eta(_ text: String, visibility: Visibility = .full) -> [UInt8] {
        label(text, max: etaMax, visibility: visibility)
    }
    public static func remainingDistance(_ text: String, visibility: Visibility = .full) -> [UInt8] {
        label(text, max: remainingDistanceMax, visibility: visibility)
    }

    // MARK: Notification

    /// `[visibility][icon] ‖ UTF-8(text cut to 16 UTF-16 units)`. Plain cut, no ellipsis.
    public static func notification(icon: NotificationIcon, units: [UInt16], visibility: Visibility = .full) -> [UInt8] {
        let cut = units.count > notificationMax ? Array(units[0..<notificationMax]) : units
        return [visibility.rawValue, icon.rawValue] + utf8(units: cut)
    }

    public static func notification(icon: NotificationIcon, text: String, visibility: Visibility = .full) -> [UInt8] {
        notification(icon: icon, units: Array(text.utf16), visibility: visibility)
    }

    // MARK: Dash lists

    /// `0xFF` for nil, else `[byteCount & 0xFF] ‖ UTF-8(elipse(s, max))` (byte count, not characters).
    static func lengthString(_ text: String?, max: Int) -> [UInt8] {
        guard let text = text else { return [0xFF] }
        let bytes = utf8(units: elipseUnits(Array(text.utf16), max: max))
        return [UInt8(truncatingIfNeeded: bytes.count)] + bytes
    }

    /// `u16be responseCode ‖ LStr(phrase,32) ‖ u8 nrItems ‖ u8 itemId ‖ LStr(title,32) ‖ LStr(desc,32)`.
    public static func waypointItem(responseCode: Int, phrase: String?, nrListItems: Int, itemId: Int,
                                    title: String?, description: String?) -> [UInt8] {
        [UInt8(truncatingIfNeeded: responseCode >> 8), UInt8(truncatingIfNeeded: responseCode)]
            + lengthString(phrase, max: waypointPhraseMax)
            + [UInt8(truncatingIfNeeded: nrListItems), UInt8(truncatingIfNeeded: itemId)]
            + lengthString(title, max: waypointTitleMax)
            + lengthString(description, max: waypointTitleMax)
    }

    public static func emptyList(responseCode: Int = 200, phrase: String? = "OK") -> [UInt8] {
        waypointItem(responseCode: responseCode, phrase: phrase, nrListItems: 0, itemId: 0, title: nil, description: nil)
    }

    // MARK: asciiClean

    /// Port of `BccuConnectionService.asciiClean`: every UTF-16 unit outside 32...126 becomes a space, whitespace
    /// runs collapse to one space, result trimmed.
    public static func asciiClean(_ s: String) -> String {
        var out = [UInt8]()
        out.reserveCapacity(s.utf16.count)
        for u in s.utf16 {
            let ch: UInt8 = (u >= 32 && u <= 126) ? UInt8(u) : 0x20
            if ch == 0x20 && out.last == 0x20 { continue }
            out.append(ch)
        }
        while out.first == 0x20 { out.removeFirst() }
        while out.last == 0x20 { out.removeLast() }
        return String(decoding: out, as: UTF8.self)
    }
}
