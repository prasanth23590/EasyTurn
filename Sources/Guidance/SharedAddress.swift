import Foundation

/// The one line Google puts into a shared link: usually "Name, address", but in India often "No:12/3, Name, Area, Road, City, State PIN".
public struct SharedAddress: Equatable, Sendable {
    /// Most likely name of the place, for searching and showing.
    public var name: String
    /// A building or complex named in the address: not the place, but close to it.
    public var landmarks: [String]
    /// The address without door number and name, for finding the area.
    public var address: String
    /// From a plus code in the address, which Google uses where there are no house numbers. Exact to about 15 metres.
    public var point: GeoPoint?

    /// `near` is needed for shortened plus codes ("2Q9R+5X Mumbai") and may be some kilometres off.
    public init(_ line: String, near: GeoPoint? = nil) {
        let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        point = parts.lazy.compactMap { PlusCode.point(in: $0, near: near) }.first
        func words(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count >= 4 }) }
        var names: [String] = []
        for (i, part) in parts.enumerated().prefix(5) where !Self.isNumber(part) && PlusCode.point(in: part, near: near) == nil {
            // An area is named again further on; a road says so. The very first part may still be a place called "MG Road Metro".
            let rest = parts.enumerated().filter { $0.offset != i }.reduce(into: Set<String>()) { $0.formUnion(words($1.element)) }
            if i > 0, !words(part).isDisjoint(with: rest) || Self.isRoad(part) { continue }
            names.append(part)
        }
        let name = names.first ?? parts.first ?? line
        self.name = name
        // The last parts are city and state.
        landmarks = Array(names.dropFirst().filter { n in parts.dropLast(2).contains(n) }.prefix(2))
        let left = parts.filter { $0 != name && !Self.isNumber($0) }
        address = (left.isEmpty ? parts : left).joined(separator: ", ")
    }

    /// "No:12/3", "#42", "Shop No. 7", "Plot 12 B", "1st Floor", "400001".
    static func isNumber(_ part: String) -> Bool {
        let plain = part.lowercased().replacingOccurrences(
            of: #"\b(no|nos|number|door|plot|flat|shop|site|unit|house|building|bldg|khata|survey|sy|h|d|floor|ground|first|second|third|st|nd|rd|th)\b|(?<=\d)(st|nd|rd|th)\b"#,
            with: " ", options: .regularExpression)
        let letters = plain.filter(\.isLetter).count
        return letters <= 2 && (part.contains(where: \.isNumber) || letters == 0)
    }

    static func isRoad(_ part: String) -> Bool {
        part.range(of: #"\b(road|rd|street|st|main|cross|highway|hwy|nh|sh|lane|avenue|ave|marg|layout|nagar|phase|stage|block|sector|extension|extn|colony|post|taluk|district|floor)\b\.?"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The first line of what the share sheet gave, if it is more than the link: maps apps put the name there.
    public static func title(in text: String) -> String? {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count > 1 || !(lines.first ?? "").contains("://"), let first = lines.first, !first.contains("://"), first.count <= 80,
              !first.contains(where: \.isNumber) || first.contains(where: \.isLetter), !isNumber(first) else { return nil }
        return first
    }
}

/// Open Location Codes, as published by Google under the Apache licence: a grid of 20 x 20, then 5 columns by 4 rows for each further digit.
enum PlusCode {
    private static let digits = Array("23456789CFGHJMPQRVWX")

    static func point(in text: String, near: GeoPoint?) -> GeoPoint? {
        guard let r = text.range(of: #"(?<![A-Za-z0-9])[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{2,3}(?![A-Za-z0-9])"#, options: .regularExpression)
        else { return nil }
        let halves = text[r].split(separator: "+")
        let head = Array(halves[0]), tail = Array(halves[1])
        guard head.count % 2 == 0 else { return nil }
        if head.count == 8 { return decode(head + tail) }
        guard let near else { return nil }
        // Complete it with the first digits of a place nearby, then take the copy of the cell that is closest to it.
        let missing = 8 - head.count, size = pow(20, 2 - Double(missing) / 2)
        guard let p = decode(Array(encode(near).prefix(missing)) + head + tail) else { return nil }
        func closest(_ value: Double, _ target: Double) -> Double { value + ((target - value) / size).rounded() * size }
        return GeoPoint(closest(p.latitude, near.latitude), closest(p.longitude, near.longitude))
    }

    /// The middle of the cell.
    private static func decode(_ code: [Character]) -> GeoPoint? {
        let v = code.compactMap { digits.firstIndex(of: $0) }.map(Double.init)
        guard v.count == code.count, v.count >= 10 else { return nil }
        var lat = -90.0, lng = -180.0, size = 20.0
        for i in stride(from: 0, to: 10, by: 2) {
            lat += v[i] * size; lng += v[i + 1] * size
            if i < 8 { size /= 20 }
        }
        var height = size, width = size
        for d in v.dropFirst(10) {
            height /= 5; width /= 4
            lat += (d / 4).rounded(.down) * height; lng += d.truncatingRemainder(dividingBy: 4) * width
        }
        return GeoPoint(lat + height / 2, lng + width / 2)
    }

    private static func encode(_ p: GeoPoint) -> [Character] {
        var lat = p.latitude + 90, lng = p.longitude + 180, size = 20.0, out: [Character] = []
        for _ in 0..<4 {
            let a = Int(lat / size), b = Int(lng / size)
            out += [digits[min(a, 19)], digits[min(b, 19)]]
            lat -= Double(a) * size; lng -= Double(b) * size; size /= 20
        }
        return out
    }
}
