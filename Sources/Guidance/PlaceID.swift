import Foundation

/// The first half of the place ID in Google's links (`ftid=0x...:0x...`) reads as an S2 cell, a number that stands for a spot on Earth.
/// Google does not document this. Checked against ten landmarks: usually within a few hundred metres, once 2.5 km away. So it tells
/// the neighbourhood, for judging search results or opening a map there, and is never a destination by itself.
enum PlaceID {
    static func area(in link: String) -> GeoPoint? {
        let s = link.removingPercentEncoding ?? link
        // The last one: a directions link names its start first.
        let ids = s.components(separatedBy: "0x").dropFirst().map { $0.prefix(while: \.isHexDigit) }
        guard s.range(of: #"(ftid=|!1s)0x[0-9a-fA-F]{14,16}:0x"#, options: .regularExpression) != nil,
              ids.count >= 2, let id = UInt64(ids[ids.count - 2], radix: 16), ids[ids.count - 2].count >= 14 else { return nil }
        return point(cell: id)
    }

    /// S2's own scheme: three bits for the face of a cube, then 30 steps along a Hilbert curve.
    static func point(cell id: UInt64) -> GeoPoint? {
        let face = Int(id >> 61)
        guard face < 6 else { return nil }
        let quadrant = [[0, 1, 3, 2], [0, 2, 3, 1], [3, 2, 0, 1], [3, 1, 0, 2]], turn = [1, 0, 0, 3]
        var orientation = face & 1, i = 0, j = 0
        for k in stride(from: 29, through: 0, by: -1) {
            let step = Int(id >> UInt64(2 * k + 1)) & 3, q = quadrant[orientation][step]
            i = i << 1 | q >> 1
            j = j << 1 | q & 1
            orientation ^= turn[step]
        }
        func flat(_ n: Int) -> Double {
            let s = (Double(n) + 0.5) / Double(1 << 30)
            return s >= 0.5 ? (4 * s * s - 1) / 3 : (1 - 4 * (1 - s) * (1 - s)) / 3
        }
        let u = flat(i), v = flat(j)
        let (x, y, z) = [(1, u, v), (-u, 1, v), (-u, -v, 1), (-1, -v, -u), (v, -1, -u), (v, u, -1)][face]
        return GeoPoint(atan2(z, (x * x + y * y).squareRoot()) * 180 / .pi, atan2(y, x) * 180 / .pi)
    }
}

/// Whether a search result is the place that was asked for, and not just the nearest thing the search could offer.
public enum PlaceName {
    public static func matches(_ asked: String, _ found: String) -> Bool {
        func words(_ s: String) -> Set<String> {
            Set(s.prefix { $0 != "," }.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 && !["the", "and", "of"].contains($0) })
        }
        let a = words(asked), b = words(found)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a.isSubset(of: b) || Double(a.intersection(b).count) >= 0.6 * Double(max(a.count, b.count))
    }
}
