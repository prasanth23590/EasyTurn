import Foundation

public struct RouteStep: Sendable {
    public var instruction: String
    /// Distance along the route where the instruction is carried out.
    public var at: Double
    public init(instruction: String, at: Double) {
        self.instruction = instruction
        self.at = at
    }
}

public struct Route: Sendable {
    public var name: String
    public var path: Polyline
    public var steps: [RouteStep]
    /// Seconds, including traffic when the provider knows it.
    public var expectedTime: Double

    public init(name: String, path: Polyline, steps: [RouteStep], expectedTime: Double) {
        self.name = name
        self.path = path
        self.steps = steps
        self.expectedTime = expectedTime
    }

    /// For providers that return one polyline per step, like MapKit. There, an instruction belongs to the END of
    /// its step: measured on real routes with tools/mapkit-probe, 51 of 53 turns (at the start: 17 of 53).
    public init(name: String, legs: [(instruction: String, points: [GeoPoint])], expectedTime: Double) {
        var points: [GeoPoint] = [], steps: [RouteStep] = [], sum = 0.0
        for leg in legs {
            for p in leg.points where p != points.last {
                if let last = points.last { sum += Geo.distance(last, p) }
                points.append(p)
            }
            steps.append(RouteStep(instruction: leg.instruction, at: sum))
        }
        self.init(name: name, path: Polyline(points), steps: steps, expectedTime: expectedTime)
    }
}

extension Route {
    /// Whether setting off on this route means turning around first.
    func startsBehind(course: Double) -> Bool {
        path.length > 1 && abs(Geo.turn(course, path.heading(from: 0, to: 40))) > 120
    }

    /// Route services do not know which way the rider faces, so their best route often starts behind the rider.
    /// Prefers one that continues ahead, unless turning around saves more than four minutes.
    public static func best(of routes: [Route], course: Double?) -> Route? {
        guard let first = routes.first, let course, first.startsBehind(course: course) else { return routes.first }
        return routes.first { !$0.startsBehind(course: course) && $0.expectedTime < first.expectedTime + 240 } ?? first
    }
}

/// Where routes come from. MapKit today; Google Routes or Mapbox can be added behind the same call.
public protocol RouteProvider: Sendable {
    /// Best route first.
    func routes(from: GeoPoint, to: GeoPoint) async throws -> [Route]
}

/// Countries and territories that drive on the left (ISO 3166-1 alpha-2).
public enum TrafficSide {
    private static let left: Set<String> = [
        "AG", "AI", "AU", "BB", "BD", "BM", "BN", "BS", "BT", "BW", "CC", "CK", "CX", "CY", "DM", "FJ", "FK", "GB", "GD",
        "GG", "GY", "HK", "ID", "IE", "IM", "IN", "JE", "JM", "JP", "KE", "KI", "KN", "KY", "LC", "LK", "LS", "MO", "MS",
        "MT", "MU", "MV", "MW", "MY", "MZ", "NA", "NF", "NP", "NR", "NU", "NZ", "PG", "PK", "PN", "SB", "SC", "SG", "SH",
        "SR", "SZ", "TC", "TH", "TK", "TL", "TO", "TT", "TV", "TZ", "UG", "VC", "VG", "VI", "WS", "ZA", "ZM", "ZW",
    ]
    public static func drivesOnLeft(country: String?) -> Bool { left.contains(country?.uppercased() ?? "IN") }
}
