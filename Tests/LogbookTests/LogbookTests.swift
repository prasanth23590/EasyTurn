import XCTest
import Guidance
@testable import Logbook

final class TripRecorderTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func sample(_ t: Double, _ y: Double, speed: Double?, accuracy: Double = 5, altitude: Double = 900, x: Double = 0) -> TripRecorder.Sample {
        .init(time: t0.addingTimeInterval(t), point: GeoPoint(18.94 + y / 111_320, 72.8 + x / 108_480), accuracy: accuracy, altitude: altitude, speed: speed)
    }

    func testSteadyRide() {
        var r = TripRecorder(start: t0)
        for t in 0...100 { r.add(sample(Double(t), Double(t) * 15, speed: 15)) }
        XCTAssertEqual(r.summary.distance, 1500, accuracy: 5)
        XCTAssertEqual(r.summary.movingTime, 100, accuracy: 1)
        XCTAssertEqual(r.summary.averageSpeed, 15, accuracy: 0.2)
        XCTAssertEqual(r.summary.topSpeed, 15, accuracy: 0.01)
        XCTAssertEqual(r.summary.hardBraking + r.summary.hardAcceleration + r.summary.stops, 0)
    }

    func testStandingStillAddsNoDistanceAndCountsOneStop() {
        var r = TripRecorder(start: t0)
        for t in 0...10 { r.add(sample(Double(t), Double(t) * 10, speed: 10)) }
        let before = r.summary.distance
        for t in 11...300 { r.add(sample(Double(t), 100 + (t % 2 == 0 ? 6 : -6), speed: 0.2, x: t % 3 == 0 ? 5 : -5)) }
        XCTAssertEqual(r.summary.distance, before, accuracy: 20)
        XCTAssertEqual(r.summary.stops, 1)
        XCTAssertLessThan(r.track[11].speed, 1, "the stop itself is on the track")
        XCTAssertEqual(r.standing(at: t0.addingTimeInterval(300)), 289, accuracy: 1)
    }

    func testBadDataIsIgnored() {
        var r = TripRecorder(start: t0)
        for t in 0...20 { r.add(sample(Double(t), Double(t) * 10, speed: 10)) }
        r.add(sample(21, 5_000, speed: 10))                    // jump
        r.add(sample(22, 220, speed: 70, accuracy: 80))        // poor fix
        r.add(sample(23, 5_020, speed: 60))                    // single speed spike
        r.add(sample(24, 5_030, speed: 10))
        r.add(sample(10, 0, speed: 10))                        // out of order
        XCTAssertLessThan(r.summary.distance, 300)
        XCTAssertLessThanOrEqual(r.summary.topSpeed, 10)
    }

    func testHardBrakingIsCountedOnce() {
        var r = TripRecorder(start: t0)
        var y = 0.0
        for (t, v) in [20.0, 20, 20, 15, 10, 5, 0, 0].enumerated() { y += v; r.add(sample(Double(t), y, speed: v)) }
        XCTAssertEqual(r.summary.hardBraking, 1)
        XCTAssertEqual(r.events.map(\.kind), [.hardBraking])
        var gentle = TripRecorder(start: t0)
        for t in 0...10 { gentle.add(sample(Double(t), Double(t) * 10, speed: 20 - 2 * Double(t))) }
        XCTAssertEqual(gentle.summary.hardBraking, 0)
    }

    func testClimbIgnoresNoise() {
        var flat = TripRecorder(start: t0), hill = TripRecorder(start: t0)
        for t in 0...600 {
            flat.add(sample(Double(t), Double(t) * 10, speed: 10, altitude: 900 + (t % 2 == 0 ? 3 : -3)))
            hill.add(sample(Double(t), Double(t) * 10, speed: 10, altitude: 900 + Double(t) * 0.5))
        }
        XCTAssertEqual(flat.summary.climb, 0)
        XCTAssertEqual(hill.summary.climb, 300, accuracy: 10)
    }

    func testRoughRoadNeedsMovement() {
        var r = TripRecorder(start: t0)
        r.add(sample(0, 0, speed: 0)); r.addShake(rms: 9, seconds: 2)
        XCTAssertNil(r.summary.roughTime)
        r.add(sample(1, 10, speed: 10)); r.addShake(rms: 3, seconds: 2); r.addShake(rms: 1, seconds: 2)
        XCTAssertEqual(r.summary.roughTime, 2)
    }

    func testSurvivesSavingAndExports() throws {
        var r = TripRecorder(start: t0)
        for t in 0...20 { r.add(sample(Double(t), Double(t) * 10, speed: 10)) }
        r.mark(at: t0.addingTimeInterval(20))
        var back = try JSONDecoder().decode(TripRecorder.self, from: JSONEncoder().encode(r))
        back.add(sample(21, 210, speed: 10))
        XCTAssertEqual(back.summary.distance, 210, accuracy: 2)
        let gpx = GPX.document(name: "Hill & back", track: r.track, events: r.events)
        XCTAssertTrue(gpx.contains("Hill &amp; back")); XCTAssertTrue(gpx.contains("<wpt "))
        XCTAssertEqual(gpx.components(separatedBy: "<trkpt").count - 1, r.track.count)
    }
}

final class RecordFileTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testDamagedFileIsNeverLost() throws {
        let file = RecordFile<[Int]>(folder: folder, name: "a.json")
        XCTAssertEqual(file.load().outcome, .missing)
        file.save([1, 2])
        XCTAssertEqual(file.load().value, [1, 2])
        file.save([1, 2, 3])
        try Data("[1, 2, 3, ".utf8).write(to: file.url)
        let r = file.load()
        XCTAssertEqual(r.outcome, .restored); XCTAssertEqual(r.value, [1, 2])
        XCTAssertEqual(try String(contentsOf: file.url.appendingPathExtension("damaged"), encoding: .utf8), "[1, 2, 3, ")
        XCTAssertEqual(file.load().outcome, .loaded, "the copy is now the file")

        file.forgetCopies()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["a.json"])
        try Data("no".utf8).write(to: file.url)
        XCTAssertEqual(file.load().outcome, .damaged)
    }

    func testUnreadableIsNotEmpty() throws {
        // A folder in its place exists but cannot be opened as a file, like a locked one.
        let file = RecordFile<[Int]>(folder: folder, name: "b.json")
        try FileManager.default.createDirectory(at: file.url, withIntermediateDirectories: true)
        XCTAssertEqual(file.load().outcome, .locked)
    }
}

final class GarageTests: XCTestCase {
    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + Double(n) * 86_400) }

    func testConsumptionBetweenFullTanks() {
        var g = Garage()
        g.add(FuelFill(date: day(0), odometer: 6000, litres: 10, cost: 1000, full: true))
        XCTAssertNil(g.kmPerLitre)
        g.add(FuelFill(date: day(3), odometer: 6150, litres: 4, cost: 420, full: false))
        XCTAssertNil(g.kmPerLitre, "a partial fill measures nothing")
        g.add(FuelFill(date: day(6), odometer: 6300, litres: 6, cost: 630, full: true))
        XCTAssertEqual(g.kmPerLitre ?? 0, 30, accuracy: 0.001)
        XCTAssertEqual(g.costPerKm ?? 0, 3.5, accuracy: 0.001)
        XCTAssertEqual(g.stretches.count, 1)
        XCTAssertNil(g.kmToReserve, "the tank is known only for the bike in the manual")
        g.model = .duke390
        XCTAssertNil(g.kmToReserve)
        g.model = .adventureX390
        XCTAssertEqual(g.kmToReserve ?? 0, 360, accuracy: 0.001)
        XCTAssertEqual(g.odometer, 6300)
    }

    /// A file written by 0.7.0, which knew nothing about models. If it did not open, the rider would lose the records.
    func testOldFileOpens() throws {
        let old = #"{"riddenSince":12.3,"reading":6964,"fills":[{"id":"6F1C2C2E-0B0B-4C39-9B6B-0D7A4B0F5A11","date":700000000,"odometer":6900,"litres":10,"cost":1000,"full":true}],"reminders":[]}"#
        var g = try JSONDecoder().decode(Garage.self, from: Data(old.utf8))
        XCTAssertEqual(g.odometer ?? 0, 6976.3, accuracy: 0.001)
        XCTAssertEqual(g.fills.count, 1)
        XCTAssertNil(g.model)
        XCTAssertEqual(g.figures, [])
        g.model = .duke390
        g.figures = [BikeFigure(name: "Front Tyre", value: "2.0 bar")]
        XCTAssertEqual(try JSONDecoder().decode(Garage.self, from: JSONEncoder().encode(g)), g)
    }

    /// A model from a later version must not make the file unreadable.
    func testUnknownModelIsIgnored() throws {
        let later = #"{"riddenSince":0,"fills":[],"reminders":[],"modelName":"390 Something New"}"#
        XCTAssertNil(try JSONDecoder().decode(Garage.self, from: Data(later.utf8)).model)
    }

    /// Every model but the last has a picture, and the picture is in the app.
    func testPicturesExist() {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../App/Assets.xcassets/Bikes")
        XCTAssertEqual(BikeModel.allCases.filter { $0.picture == nil }, [.other])
        for name in BikeModel.allCases.compactMap(\.picture) {
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(name).imageset/\(name).jpg").path), name)
        }
    }

    func testOnlyTheManualsBikeGetsItsFigures() {
        XCTAssertEqual(BikeModel.allCases.filter(OwnersManual.covers), [.adventureX390])
        XCTAssertFalse(OwnersManual.covers(nil))
        XCTAssertEqual(Set(BikeModel.allCases.map(\.rawValue)).count, BikeModel.allCases.count)
    }

    func testOdometerFollowsRides() {
        var g = Garage()
        g.addRide(metres: 5000)
        XCTAssertNil(g.odometer)
        g.setReading(6964); g.addRide(metres: 12_300)
        XCTAssertEqual(g.odometer ?? 0, 6976.3, accuracy: 0.001)
        g.add(FuelFill(date: day(0), odometer: 6000, litres: 9, cost: 0, full: true))
        XCTAssertEqual(g.odometer ?? 0, 6976.3, accuracy: 0.001, "an old receipt must not turn it back")
    }

    func testServiceDue() {
        let r = ServiceReminder(name: "Chain", everyKm: 500, everyMonths: 1, lastOdometer: 6900, lastDate: day(0))
        let early = r.due(odometer: 7000, now: day(5))
        XCTAssertEqual(early.km, 400); XCTAssertFalse(early.soon)
        XCTAssertTrue(r.due(odometer: 7250, now: day(5)).soon)
        XCTAssertTrue(r.due(odometer: 7400, now: day(5)).overdue)
        XCTAssertTrue(r.due(odometer: 7000, now: day(40)).overdue)
    }
}
