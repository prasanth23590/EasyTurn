import XCTest
import BccuKit
@testable import Guidance

/// Rides real routes saved by tools/mapkit-probe, with GPS noise. Set ROUTES_JSON to run; Apple's route data is
/// not kept in this repository.
final class ReplayTests: XCTestCase {
    struct Saved: Decodable {
        struct Step: Decodable { var text: String; var coords: [[Double]] }
        var name: String; var time: Double; var steps: [Step]
    }
    func testRideRealRoutes() throws {
        guard let file = ProcessInfo.processInfo.environment["ROUTES_JSON"] else { throw XCTSkip("ROUTES_JSON not set") }
        let saved = try JSONDecoder().decode([Saved].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
        XCTAssertFalse(saved.isEmpty)
        for r in saved {
            let left = !r.name.hasPrefix("us")
            let route = Route(name: r.name, legs: r.steps.map { ($0.text, $0.coords.map { GeoPoint($0[0], $0[1]) }) }, expectedTime: r.time)
            var e = GuidanceEngine(route: route, drivesOnLeft: left, destination: "Destination")
            print("== \(r.name) \(Int(route.path.length)) m")
            for m in e.maneuvers { print("   \(Int(m.at))..\(m.doneAt.isFinite ? String(Int(m.doneAt)) : "end") \(m.icon.wireName) | \(m.road)") }
            var seed: UInt64 = 7
            func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 40) / Double(1 << 24) - 0.5 }
            var s = 0.0, t = 0.0, shown: [String] = [], status = GuidanceEngine.Status.following(nil), worst = 0.0
            while s < route.path.length, status != .arrived {
                let p = route.path.point(at: s), k = 24.0 / 111_320 // up to 12 m off in each axis
                status = e.update(Fix(point: GeoPoint(p.latitude + noise() * k, p.longitude + noise() * k), accuracy: 10, speed: 14,
                                      course: (route.path.heading(from: s - 7, to: s + 7) + noise() * 30 + 360).truncatingRemainder(dividingBy: 360), time: t))
                XCTAssertNotEqual(status, .offRoute, "\(r.name) at \(Int(s)) m")
                worst = max(worst, abs(e.progress - s))
                if case .following(let g?) = status { let k = "\(g.icon.wireName) \(g.road)"; if shown.last != k { shown.append(k) } }
                s += 14; t += 1
            }
            XCTAssertEqual(status, .arrived, r.name)
            XCTAssertLessThan(worst, 60, "\(r.name): position along the route drifted")
            print("   shown \(shown.count) of \(e.maneuvers.count), worst position error \(Int(worst)) m")
        }
    }
}
