import XCTest
import Guidance
@testable import Logbook

final class ExportSpeedTests: XCTestCase {
    /// A three-hour ride, one point a second.
    func testLongTripIsReadAndExportedQuickly() throws {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let track = (0..<10_800).map { TrackPoint(time: t0.addingTimeInterval(Double($0)), point: GeoPoint(18.94 + Double($0) * 1e-4, 72.8), altitude: 900.123, speed: 15) }
        let data = try JSONEncoder().encode(track)
        let start = Date()
        XCTAssertEqual(try JSONDecoder().decode([TrackPoint].self, from: data).count, 10_800)
        let read = Date()
        _ = GPX.document(name: "Long", track: track, events: [])
        print("SPEED read \(read.timeIntervalSince(start)) s, export \(Date().timeIntervalSince(read)) s, \(data.count / 1000) kB")
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }
}
