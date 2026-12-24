import Foundation

public struct GeoPoint: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(_ latitude: Double, _ longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

extension GeoPoint {
    /// Metres, accurate over the distances between GPS fixes.
    public func distance(to other: GeoPoint) -> Double { Geo.distance(self, other) }

    /// `heading` in degrees from north.
    public func moved(_ metres: Double, heading: Double) -> GeoPoint {
        let a = heading * .pi / 180
        return GeoPoint(latitude + metres * cos(a) / Geo.metresPerDegree,
                        longitude + metres * sin(a) / (Geo.metresPerDegree * cos(latitude * .pi / 180)))
    }
}

/// Small-distance geometry on a local flat projection: well under 1% error at street scale.
enum Geo {
    static let metresPerDegree = 111_320.0

    /// `p` in metres east/north of `origin`.
    static func offset(_ p: GeoPoint, from origin: GeoPoint) -> (x: Double, y: Double) {
        ((p.longitude - origin.longitude) * metresPerDegree * cos(origin.latitude * .pi / 180),
         (p.latitude - origin.latitude) * metresPerDegree)
    }

    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let d = offset(b, from: a)
        return (d.x * d.x + d.y * d.y).squareRoot()
    }

    /// Degrees clockwise from north, 0..<360.
    static func bearing(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let d = offset(b, from: a)
        let deg = atan2(d.x, d.y) * 180 / .pi
        return deg < 0 ? deg + 360 : deg
    }

    /// Signed turn from `a` to `b` in -180...180, positive = right.
    static func turn(_ a: Double, _ b: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }
}

/// A path addressed by distance travelled along it.
public struct Polyline: Sendable {
    public let points: [GeoPoint]
    /// Distance from the start to each point.
    let offsets: [Double]

    public init(_ points: [GeoPoint]) {
        self.points = points
        var sum = 0.0
        offsets = points.indices.map { i in
            if i > 0 { sum += Geo.distance(points[i - 1], points[i]) }
            return sum
        }
    }

    public var length: Double { offsets.last ?? 0 }

    /// Index of the segment (i, i + 1) containing `s`. Needs at least two points.
    private func segment(at s: Double) -> Int {
        var lo = 0, hi = points.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if offsets[mid] <= s { lo = mid } else { hi = mid }
        }
        return lo
    }

    public func point(at s: Double) -> GeoPoint {
        guard points.count > 1 else { return points.first ?? GeoPoint(0, 0) }
        let s = min(max(s, 0), length), i = segment(at: s)
        let span = offsets[i + 1] - offsets[i]
        let t = span > 0 ? (s - offsets[i]) / span : 0
        let a = points[i], b = points[i + 1]
        return GeoPoint(a.latitude + t * (b.latitude - a.latitude), a.longitude + t * (b.longitude - a.longitude))
    }

    /// Direction of travel between two distances along the path.
    func heading(from s0: Double, to s1: Double) -> Double { Geo.bearing(point(at: s0), point(at: s1)) }

    struct Match { var along: Double; var distance: Double; var heading: Double }

    /// The best position for a fix within `range`. Direction of travel and the expected position count as well as
    /// distance, so the two sides of a divided road, or the legs before and after a U-turn, are told apart.
    func match(_ p: GeoPoint, in range: ClosedRange<Double>, course: Double?, expected: Double?, reach: Double = .infinity) -> Match? {
        guard points.count > 1 else { return nil }
        var best: Match?, bestCost = Double.infinity
        var i = segment(at: min(max(range.lowerBound, 0), length))
        while i < points.count - 1, offsets[i] <= range.upperBound {
            defer { i += 1 }
            let span = offsets[i + 1] - offsets[i]
            guard span > 0 else { continue }
            let b = Geo.offset(points[i + 1], from: points[i]), q = Geo.offset(p, from: points[i])
            var t = min(max((q.x * b.x + q.y * b.y) / (b.x * b.x + b.y * b.y), 0), 1)
            let along = min(max(offsets[i] + t * span, range.lowerBound), range.upperBound)
            t = (along - offsets[i]) / span
            let dx = q.x - t * b.x, dy = q.y - t * b.y
            let m = Match(along: along, distance: (dx * dx + dy * dy).squareRoot(),
                          heading: Geo.bearing(points[i], points[i + 1]))
            var cost = m.distance
            if let course { cost += 0.35 * abs(Geo.turn(course, m.heading)) }
            if let expected {
                let off = abs(along - expected)
                // Further than could have been ridden: only a much better fit may skip part of the route.
                cost += 0.05 * off + 0.25 * max(0, off - reach)
            }
            if cost < bestCost { best = m; bestCost = cost }
        }
        return best
    }
}
