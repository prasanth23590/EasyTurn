import XCTest
import BccuKit
@testable import Guidance

/// Builds paths in metres around a point in Mumbai.
private func path(_ metres: [(Double, Double)]) -> [GeoPoint] {
    metres.map { GeoPoint(18.94 + $0.1 / 111_320, 72.8 + $0.0 / (111_320 * cos(18.94 * .pi / 180))) }
}

final class ManeuverMapperTests: XCTestCase {
    /// Wording returned by Apple's directions service (tools/mapkit-probe), left-hand traffic.
    func testInstructionTable() {
        let table: [(String, TurnIcon, String)] = [
            ("Turn left at Temple Jn onto Bharat Ratna K Gandhi Road", .quiteLeft, "Bharat Ratna K Gandhi Road"),
            ("Turn right", .quiteRight, "Turn right"),
            ("Take a left", .quiteLeft, "Left"),
            ("Keep left toward Airport", .keepLeft, "Airport"),
            ("Keep right onto Srinagar Kanyakumari Highway toward Pune, Nashik", .keepRight, "Srinagar Kanyakumari Highway"),
            ("Take a slight right turn at Station Jn onto Outer Ring Road", .lightRight, "Outer Ring Road"),
            ("Take a slight left turn", .lightLeft, "Slight left"),
            ("Take a sharp left turn", .heavyLeft, "Sharp left"),
            ("Turn right to merge onto Harbour City Flyover", .quiteRight, "Harbour City Flyover"),
            ("Merge onto NH 44", .enterHighwayLeftLane, "NH 44"),
            ("Make a U-turn", .uturnRight, "Make a U-turn"),
            ("Take the exit", .leaveHighwayLeftLane, "Take the exit"),
            ("Take exit 402 onto Embarcadero Rd", .leaveHighwayLeftLane, "Exit 402 Embarcadero Rd"),
            ("Continue onto Srinagar Kanyakumari Highway", .goStraight, "Srinagar Kanyakumari Highway"),
            ("Turn right onto Left Bank Road", .quiteRight, "Left Bank Road"),
            ("Turn left at JN Circle", .quiteLeft, "JN Circle"),
            ("Take the ferry", .ferry, "Take the ferry"),
        ]
        for (text, icon, road) in table {
            XCTAssertEqual(ManeuverMapper.icon(verb: ManeuverMapper.verb(text), turn: nil, drivesOnLeft: true), icon, text)
            XCTAssertEqual(ManeuverMapper.roadLine(text), road, text)
        }
        XCTAssertEqual(ManeuverMapper.icon(verb: "make a u-turn", turn: nil, drivesOnLeft: false), .uturnLeft)
        XCTAssertEqual(ManeuverMapper.icon(verb: "take the exit", turn: nil, drivesOnLeft: false), .leaveHighwayRightLane)
    }

    func testUnknownWordingUsesGeometry() {
        for (turn, icon) in [(5.0, TurnIcon.goStraight), (-40, .lightLeft), (90, .quiteRight), (-140, .heavyLeft), (175, .uturnRight)] {
            XCTAssertEqual(ManeuverMapper.icon(verb: "links abbiegen", turn: turn, drivesOnLeft: true), icon)
        }
    }

    /// Clockwise ring of radius 20 m entered from the south. `exit` = degrees of travel around it.
    private func ringRoute(travel: Double, instruction: String) -> Route {
        var pts: [(Double, Double)] = [(0, -300), (0, -20)]
        for d in stride(from: 10.0, through: travel, by: 10) {
            let a = d * .pi / 180
            pts.append((-20 * sin(a), -20 * cos(a)))
        }
        let a = travel * .pi / 180
        let ring = pts
        let out = (0...20).map { i -> (Double, Double) in
            let r = 20 + Double(i) * 10; return (-r * sin(a), -r * cos(a))
        }
        return Route(name: "", legs: [("", path([ring[0]])), (instruction, path(ring)), ("Arrive at the destination", path(out))],
                     expectedTime: 60)
    }

    func testRoundaboutAngleAndEntrance() {
        for (travel, icon) in [(90.0, TurnIcon.rabSect4LH), (180, .rabSect8LH), (270, .rabSect12LH)] {
            let route = ringRoute(travel: travel, instruction: "At the roundabout, take the second exit onto Janpath")
            let m = ManeuverMapper.maneuvers(for: route, drivesOnLeft: true, destination: "Home")[0]
            XCTAssertEqual(Int(m.icon.rawValue), Int(icon.rawValue), accuracy: 1, "\(travel)")
            XCTAssertEqual(m.road, "Janpath")
            XCTAssertEqual(m.at, 280, accuracy: 15, "countdown must run to the entrance")
            XCTAssertGreaterThan(m.doneAt, m.at + 20 * travel * .pi / 180 - 20, "icon must stay until the exit")
        }
        let u = ringRoute(travel: 340, instruction: "Use the roundabout to make a U-turn")
        XCTAssertEqual(ManeuverMapper.maneuvers(for: u, drivesOnLeft: true, destination: "")[0].icon, .rabSect16LH)
    }

    func testEnterAndExitRoundaboutBecomeOneManeuver() {
        var route = ringRoute(travel: 180, instruction: "Exit the roundabout onto E 116th St")
        route.steps.insert(RouteStep(instruction: "Enter the roundabout, E 116th St", at: 280), at: 1)
        let m = ManeuverMapper.maneuvers(for: route, drivesOnLeft: true, destination: "Home")
        XCTAssertEqual(m.map(\.road), ["E 116th St", "Home"])
    }
}

final class DashTextTests: XCTestCase {
    func testDistance() {
        for (m, s) in [(0.0, "0 m"), (9, "0 m"), (19, "10 m"), (199, "190 m"), (200, "200 m"), (349, "300 m"), (999, "950 m"),
                       (1000, "1.0 km"), (12_345, "12.3 km"), (99_999, "99.9 km"), (126_437, "126 km"), (-5, "0 m")] {
            XCTAssertEqual(DashText.distance(m), s)
            XCTAssertLessThanOrEqual(s.count, 8)
        }
    }

    func testArrival() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        XCTAssertEqual(DashText.arrival(in: 600, now: Date(timeIntervalSince1970: 1_700_000_000), calendar: cal), "03:53")
    }

    func testRoad() {
        XCTAssertEqual(DashText.road("Caf\u{E9} de l\u{2019}\u{C9}toile"), "Cafe de l'Etoile")
        XCTAssertEqual(DashText.road("\u{0CAC}\u{0CC6}\u{0C82}\u{0C97}"), "", "Kannada cannot be shown")
        XCTAssertEqual(DashText.road("Jawaharlal International Airport Road"), "Jawaharlal Intl Airport Rd")
    }
}

final class GuidanceEngineTests: XCTestCase {
    /// 1 km north, right, 500 m east, then back west on the other carriageway after a U-turn.
    private func engine() -> GuidanceEngine {
        let route = Route(name: "", legs: [
            ("", path([(0, 0)])),
            ("Turn right onto MG Road", path([(0, 0), (0, 1000)])),
            ("Make a U-turn", path([(0, 1000), (500, 1000)])),
            ("The destination is on your left", path([(500, 1000), (500, 1012), (100, 1012)])),
        ], expectedTime: 200)
        return GuidanceEngine(route: route, drivesOnLeft: true, destination: "Marine Park")
    }
    private func fix(_ x: Double, _ y: Double, _ t: Double, course: Double?, speed: Double = 15, accuracy: Double = 5) -> Fix {
        Fix(point: path([(x, y)])[0], accuracy: accuracy, speed: speed, course: course, time: t)
    }
    private func guidance(_ s: GuidanceEngine.Status, line: UInt = #line) -> TurnGuidance? {
        if case .following(let g) = s { return g }
        XCTFail("not following: \(s)", line: line); return nil
    }

    func testFollowsTurnsAndArrives() {
        var e = engine(), t = 0.0
        var g = guidance(e.update(fix(3, 400, t, course: 0)))
        XCTAssertEqual(g?.icon, .quiteRight); XCTAssertEqual(g?.road, "MG Road")
        XCTAssertEqual(g?.distance ?? 0, 600, accuracy: 5)
        XCTAssertEqual(g?.remainingDistance ?? 0, 1512, accuracy: 10)
        for y in stride(from: 415.0, through: 1000, by: 15) { t += 1; _ = e.update(fix(-3, y, t, course: 0)) }
        for x in stride(from: 15.0, through: 450, by: 15) {
            t += 1; g = guidance(e.update(fix(x, 1003, t, course: 90)))
            XCTAssertEqual(g?.icon, .uturnRight, "must not snap to the return carriageway at x=\(x)")
        }
        for x in stride(from: 465.0, through: 500, by: 15) { t += 1; _ = e.update(fix(x, 1000, t, course: 90)) }
        t += 2; _ = e.update(fix(495, 1012, t, course: 270))
        var status = GuidanceEngine.Status.following(nil)
        for x in stride(from: 480.0, through: 110, by: -15) {
            t += 1; status = e.update(fix(x, 1012, t, course: 270))
            if case .following(let g) = status { XCTAssertEqual(g?.icon, .end); XCTAssertEqual(g?.road, "Marine Park") }
        }
        XCTAssertEqual(status, .arrived)
    }

    func testOffRouteNeedsBothDistanceAndTime() {
        var e = engine()
        _ = e.update(fix(0, 400, 0, course: 0))
        XCTAssertNotNil(guidance(e.update(fix(60, 415, 1, course: 90))), "one bad fix is not off route")
        XCTAssertNotNil(guidance(e.update(fix(5, 430, 2, course: 0))), "back on the line resets the timer")
        for t in 3...7 { XCTAssertNotNil(guidance(e.update(fix(60 + Double(t) * 10, 430, Double(t), course: 90)))) }
        XCTAssertEqual(e.update(fix(150, 430, 8, course: 90)), .offRoute)
    }

    func testWrongWayIsOffRouteButStandingStillIsNot() {
        var e = engine()
        _ = e.update(fix(0, 400, 0, course: 0))
        for t in 1...30 { XCTAssertNotNil(guidance(e.update(fix(0, 400, Double(t), course: 180, speed: 0)))) }
        var s = GuidanceEngine.Status.following(nil)
        for t in 31...37 { s = e.update(fix(0, 400 - Double(t - 30) * 10, Double(t), course: 180, speed: 10)) }
        XCTAssertEqual(s, .offRoute)
    }

    /// After a missed turn, every new route began behind the rider.
    func testRouteThatStartsBehindTheRider() {
        let back = Route(name: "", legs: [("", path([(0, 0)])), ("Turn left", path([(0, 0), (0, 300)])), ("", path([(0, 300), (-500, 300)]))], expectedTime: 100)
        var e = GuidanceEngine(route: back, drivesOnLeft: true, destination: "", course: 180)
        XCTAssertTrue(e.mustTurnBack)
        for t in 0...3 { _ = e.update(fix(0, -Double(t) * 8, Double(t), course: 180, speed: 8)) }
        XCTAssertTrue(e.mustTurnBack, "still riding away")
        _ = e.update(fix(0, -10, 10, course: 90, speed: 1))
        XCTAssertTrue(e.mustTurnBack, "course is noise at walking pace")
        let g = guidance(e.update(fix(0, 20, 15, course: 5, speed: 8)))
        XCTAssertFalse(e.mustTurnBack)
        XCTAssertEqual(g?.icon, .quiteLeft); XCTAssertEqual(g?.distance ?? 0, 280, accuracy: 5)
        XCTAssertFalse(GuidanceEngine(route: back, drivesOnLeft: true, destination: "", course: nil).mustTurnBack)
    }

    func testPrefersARouteAheadUnlessMuchSlower() {
        func route(_ y: Double, _ time: Double) -> Route { Route(name: "", legs: [("", path([(0, 0), (0, y)]))], expectedTime: time) }
        let behind = route(-500, 300), ahead = route(500, 480), slow = route(500, 900)
        XCTAssertEqual(Route.best(of: [behind, ahead], course: 0)?.expectedTime, 480)
        XCTAssertEqual(Route.best(of: [behind, slow], course: 0)?.expectedTime, 300)
        XCTAssertEqual(Route.best(of: [behind, ahead], course: nil)?.expectedTime, 300)
    }

    /// slight left, right and left within 29 m.
    func testTurnsInQuickSuccessionAreAnnouncedTogether() {
        let r = Route(name: "", legs: [("", path([(0, 0)])), ("Take a slight left turn", path([(0, 0), (0, 300)])),
                                       ("Turn right", path([(0, 300), (-10, 310)])), ("Turn left onto MG Road", path([(-10, 310), (10, 312)])),
                                       ("Arrive at the destination", path([(10, 312), (10, 600)]))], expectedTime: 60)
        XCTAssertEqual(ManeuverMapper.maneuvers(for: r, drivesOnLeft: true, destination: "Home").map(\.road),
                       ["Slight left, then right", "Turn right, then left", "MG Road", "Home"])
    }

    /// The last leg passes the destination, goes around the block and comes back to it.
    func testLoopBeforeTheDestination() {
        let r = Route(name: "", legs: [("", path([(0, 0)])), ("Turn left", path([(0, 0), (0, 400)])),
                                       ("Arrive at the destination", path([(0, 400), (-12, 400), (-12, 300)]))], expectedTime: 60)
        var e = GuidanceEngine(route: r, drivesOnLeft: true, destination: "Cafe"), t = 0.0
        for y in stride(from: 0.0, through: 290, by: 10) {
            t += 1
            let g = guidance(e.update(fix(-6, y, t, course: 0, speed: 10)))
            XCTAssertEqual(g?.icon, .quiteLeft, "skipped the turn at \(y) m")
        }
        XCTAssertLessThan(e.progress, 330)
        // Creeping past is not arriving; stopping outside is.
        var s = GuidanceEngine.Status.following(nil)
        for y in stride(from: 292.0, through: 304, by: 3) { t += 1; s = e.update(fix(-6, y, t, course: 0, speed: 3)) }
        XCTAssertNotEqual(s, .arrived)
        for _ in 0..<5 { t += 1; s = e.update(fix(-8, 300, t, course: nil, speed: 0.5)) }
        XCTAssertEqual(s, .arrived)
    }

    func testMissedTurnIsNoticedBeforeFortyMetres() {
        var e = engine()
        _ = e.update(fix(0, 985, 0, course: 0))
        var s = GuidanceEngine.Status.following(nil), t = 0.0
        while s != .offRoute, t < 20 { t += 1; s = e.update(fix(0, 985 + t * 8, t, course: 0, speed: 8)) }
        XCTAssertLessThanOrEqual(t, 10)
    }

    /// the signal went as the rider entered covered parking, 60 m before the end.
    func testLosingTheSignalAtTheDestination() {
        let r = Route(name: "", legs: [("", path([(0, 0)])), ("Turn right", path([(0, 0), (0, 400)])),
                                       ("Arrive at the destination", path([(0, 400), (70, 400)]))], expectedTime: 60)
        var e = GuidanceEngine(route: r, drivesOnLeft: true, destination: "Home"), t = 0.0
        for y in stride(from: 0.0, through: 400, by: 10) { t += 1; _ = e.update(fix(0, y, t, course: 0, speed: 10)) }
        // Drifting fixes, then silence, then one poor fix.
        for y in [408.0, 416, 424] { t += 1; _ = e.update(fix(0, y, t, course: 0, speed: 6, accuracy: 15)) }
        t += 16
        XCTAssertNotEqual(e.update(fix(5, 445, t, course: 0, speed: 3, accuracy: 28)), .offRoute, "silence is not time off the route")
        t += 1
        XCTAssertNotEqual(e.update(fix(5, 445, t, course: 0, speed: 3, accuracy: 28)), .offRoute)
        // Standing still with next to no signal, close to the destination.
        var s = GuidanceEngine.Status.following(nil)
        for _ in 0..<5 { t += 1; s = e.update(fix(40, 450, t, course: nil, speed: 0, accuracy: 118)) }
        XCTAssertEqual(s, .arrived)
    }

    func testPoorAndMissingFixes() {
        var e = engine()
        XCTAssertEqual(e.update(fix(0, 0, 0, course: nil, accuracy: -1)), .following(nil))
        _ = e.update(fix(0, 100, 1, course: 0))
        XCTAssertNotNil(guidance(e.update(fix(300, 100, 2, course: 0, accuracy: 500))), "a useless fix keeps the last guidance")
        // 40 s without signal, 600 m further on.
        XCTAssertEqual(guidance(e.update(fix(0, 700, 41, course: 0)))?.distance ?? 0, 300, accuracy: 5)
    }
}

final class SharedAddressTests: XCTestCase {
    /// The shape of a link that failed on the phone: door number first, name second. Names invented.
    func testNameAfterDoorNumber() {
        let a = SharedAddress("No:12/3, BLUE&CO Hairdressing, Northgate / Lakeside, ABC Towers, Oldtown - Newtown Rd, Green Fields, Lakeside, Mumbai, Lakeside, Maharashtra 400001")
        XCTAssertEqual(a.name, "BLUE&CO Hairdressing")
        XCTAssertEqual(a.landmarks, ["ABC Towers"])
        XCTAssertEqual(a.address, "Northgate / Lakeside, ABC Towers, Oldtown - Newtown Rd, Green Fields, Lakeside, Mumbai, Lakeside, Maharashtra 400001")
    }

    func testUsualShapes() {
        XCTAssertEqual(SharedAddress("Marine Park, Lake Road, Mumbai, Maharashtra 400001").name, "Marine Park")
        XCTAssertEqual(SharedAddress("MG Road Metro Station, MG Road, Mumbai").name, "MG Road Metro Station")
        XCTAssertEqual(SharedAddress("Shop No. 7, 1st Floor, Corner Cafe, 5th Cross Rd, Mumbai").name, "Corner Cafe")
        XCTAssertEqual(SharedAddress("Marine Park").name, "Marine Park")
        for n in ["No:12/3", "#42", "12/A", "1st Floor", "Plot 12 B", "400001"] { XCTAssertTrue(SharedAddress.isNumber(n), n) }
        for n in ["7 Hills Cafe", "Cafe 24", "BLUE&CO"] { XCTAssertFalse(SharedAddress.isNumber(n), n) }
    }

    func testPlusCodes() throws {
        // Examples from the Open Location Code documentation: Google's Zurich office and the Eiffel Tower area.
        let full = try XCTUnwrap(PlusCode.point(in: "8FVC9G8F+6X", near: nil))
        XCTAssertLessThan(full.distance(to: GeoPoint(47.365590, 8.524997)), 20)
        let short = try XCTUnwrap(PlusCode.point(in: "9G8F+6X Zurich", near: GeoPoint(47.40, 8.60)))
        XCTAssertLessThan(short.distance(to: full), 1)
        XCTAssertNil(PlusCode.point(in: "9G8F+6X Zurich", near: nil))
        XCTAssertNil(PlusCode.point(in: "Cafe+Bar", near: full))
        XCTAssertEqual(SharedAddress("9G8F+6X, Corner Cafe, Zurich", near: GeoPoint(47.40, 8.60)).name, "Corner Cafe")
        XCTAssertNotNil(SharedAddress("Corner Cafe, 9G8F+6X Zurich", near: GeoPoint(47.40, 8.60)).point)
    }

    func testTitle() {
        XCTAssertEqual(SharedAddress.title(in: "Corner Cafe\nLake Road\nhttps://maps.app.goo.gl/AbC123"), "Corner Cafe")
        XCTAssertNil(SharedAddress.title(in: "https://maps.app.goo.gl/AbC123"))
    }
}

final class PlaceIDTests: XCTestCase {
    /// Public landmarks. The ID gives the neighbourhood, not the door.
    func testAreaFromGoogleID() throws {
        let known: [(String, GeoPoint)] = [
            ("0x3be7d1c73a0d5cad", GeoPoint(18.92198, 72.83465)), ("0x39747121d702ff6d", GeoPoint(27.17501, 78.04210)),
            ("0x89c259a9b3117469", GeoPoint(40.74844, -73.98566)), ("0x6b12ae665e892fdd", GeoPoint(-33.85678, 151.21530)),
        ]
        for (id, place) in known {
            guard case .search("A Place", let near?) = PlaceLink.parse("https://maps.google.com/?q=A+Place&ftid=\(id):0x8ddca9ee380ef7e0")
            else { return XCTFail(id) }
            XCTAssertLessThan(near.distance(to: place), 300, id)
        }
        let long = PlaceLink.parse("https://www.google.com/maps/place/A+Place/data=!4m2!3m1!1s0x3be7d1c73a0d5cad:0xc70a25a7209c733c")
        guard case .search("A Place", .some) = long else { return XCTFail("\(String(describing: long))") }
    }

    func testMoved() {
        let p = GeoPoint(18.94, 72.82)
        for h in [0.0, 90, 180, 270] { XCTAssertEqual(p.moved(150, heading: h).distance(to: p), 150, accuracy: 1) }
        XCTAssertGreaterThan(p.moved(150, heading: 90).longitude, p.longitude)
    }

    func testOnlyTheSamePlaceCounts() {
        XCTAssertTrue(PlaceName.matches("Green Leaf Kitchen, Main Rd, Mumbai", "Green Leaf Kitchen"))
        XCTAssertTrue(PlaceName.matches("Caf\u{E9} Noir", "Cafe Noir Riverside"))
        XCTAssertFalse(PlaceName.matches("Green Leaf Kitchen", "Andhra Kitchen"))
        XCTAssertFalse(PlaceName.matches("Sri Lakshmi Tyres", "Sri Lakshmi Bakery and Sweets"))
        XCTAssertFalse(PlaceName.matches("Riverside Motors", "Riverside"))
    }
}

final class RideWatchTests: XCTestCase {
    func testSilenceIsNoticed() {
        var w = RideWatch(start: 0)
        XCTAssertFalse(w.signalLost(at: 9))
        XCTAssertTrue(w.signalLost(at: 11), "started underground")
        w.fix(accuracy: 8, speed: 10, at: 12)
        XCTAssertFalse(w.signalLost(at: 20))
        for t in 13...30 { w.fix(accuracy: 118, speed: nil, at: Double(t)) }
        XCTAssertTrue(w.signalLost(at: 30), "useless fixes are not a signal")
    }

    func testRideEndsWithTheBike() {
        var w = RideWatch(start: 0)
        w.fix(accuracy: 5, speed: 12, at: 100)
        XCTAssertNil(w.ended(at: 500, left: 5000))
        w.bike(connected: false, at: 500)
        w.bike(connected: false, at: 560)
        XCTAssertNil(w.ended(at: 1000, left: 5000), "a fuel stop")
        XCTAssertEqual(w.ended(at: 1101, left: 5000), .bikeOff)
        XCTAssertNil(w.ended(at: 610, left: 200))
        XCTAssertEqual(w.ended(at: 621, left: 200), .bikeOffNearby)
        w.bike(connected: true, at: 700)
        XCTAssertNil(w.ended(at: 1200, left: 200))
        XCTAssertEqual(w.ended(at: 1901, left: nil), .standing)
    }
}

final class PlaceLinkTests: XCTestCase {
    func testLinks() {
        let p = GeoPoint(18.9433, 72.8236)
        let table: [(String, PlaceLink?)] = [
            ("https://maps.app.goo.gl/AbC123", .follow(URL(string: "https://maps.app.goo.gl/AbC123")!)),
            ("Marine Park\nLake Road, Mumbai\nhttps://maps.app.goo.gl/AbC123?g_st=ic", .follow(URL(string: "https://maps.app.goo.gl/AbC123?g_st=ic")!)),
            ("https://www.google.com/maps/place/Marine+Park/@18.9,72.8,17z/data=!3m1!4b1!4m6!3m5!1s0x3b:0x3!8m2!3d18.9433!4d72.8236!16s", .place(p, name: "Marine Park")),
            ("https://maps.google.com/?q=18.9433,72.8236", .place(p, name: nil)),
            ("https://maps.google.com/maps?q=Marine+Park,+Mumbai&ftid=0x3b:0x3", .search("Marine Park, Mumbai")),
            ("https://www.google.co.in/maps/dir/18.9,72.8/Marine+Park/@18.9,72.8,13z/data=!4m9!1m1!4e1!1m5!1m1!1s0x!2m2!1d72.8236!2d18.9433", .place(p, name: "Marine Park")),
            ("https://www.google.com/maps/dir/?api=1&destination=18.9433%2C72.8236", .place(p, name: nil)),
            ("https://www.google.com/maps/@18.9433,72.8236,15z", .place(p, name: nil)),
            ("https://consent.google.com/m?continue=https://maps.google.com/?q%3D18.9433,72.8236&gl=DE", .place(p, name: nil)),
            ("https://waze.com/ul?ll=18.9433%2C72.8236&navigate=yes", .place(p, name: nil)),
            ("https://www.waze.com/live-map/directions?to=ll.18.9433%2C72.8236", .place(p, name: nil)),
            ("https://www.waze.com/ul?q=Marine%20Park", .search("Marine Park")),
            ("https://maps.apple.com/?ll=18.9433,72.8236&q=Marine%20Park", .place(p, name: "Marine Park")),
            ("geo:18.9433,72.8236?z=15", .place(p, name: nil)),
            ("18.9433, 72.8236", .place(p, name: nil)),
            ("https://example.com/maps?q=18.9433,72.8236", nil),
            ("https://evilgoogle.com/maps?q=18.9433,72.8236", nil),
            ("just text", nil),
        ]
        for (text, want) in table { XCTAssertEqual(PlaceLink.parse(text), want, text) }
    }

    func testWazeGeohash() {
        // Reference value from the original geohash documentation.
        guard case .place(let p, _)? = PlaceLink.parse("https://waze.com/ul/hu4pruydqqvj") else { return XCTFail() }
        XCTAssertEqual(p.latitude, 57.64911, accuracy: 0.0001); XCTAssertEqual(p.longitude, 10.40744, accuracy: 0.0001)
    }
}
