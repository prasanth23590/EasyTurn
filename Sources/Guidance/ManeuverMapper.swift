import Foundation
import BccuKit

public struct Maneuver: Equatable, Sendable {
    public var icon: TurnIcon
    /// Short text for the dash's road line.
    public var road: String
    /// Where it starts, in metres along the route. The countdown runs to here.
    public var at: Double
    /// Where it is over and the next one may be shown. For a roundabout that is its exit.
    public var doneAt: Double
}

/// Turns written directions into dash icons. The words decide; geometry supplies roundabout angles and covers
/// wording it does not know (including other languages).
public enum ManeuverMapper {

    public static func maneuvers(for route: Route, drivesOnLeft: Bool, destination: String) -> [Maneuver] {
        var out: [Maneuver] = []
        for (i, step) in route.steps.enumerated() {
            let text = step.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
            let verb = Self.verb(text)
            if text.isEmpty || verb.contains("prepare to park") || isArrival(text) { continue }
            // "Enter the roundabout" is followed by "Exit the roundabout onto ...", which has the road and the angle.
            if verb.hasPrefix("enter the roundabout"), i + 1 < route.steps.count,
               Self.verb(route.steps[i + 1].instruction).hasPrefix("exit the roundabout") { continue }

            let road = roadLine(text)
            if verb.contains("roundabout") || verb.contains("rotary") || verb.contains("traffic circle") {
                let ring = Ring(path: route.path, exit: step.at, drivesOnLeft: drivesOnLeft)
                out.append(Maneuver(icon: ring.icon(verb: verb), road: road,
                                    // Not before the previous turn, when that one leads straight into the ring.
                                    at: min(max(ring.entrance, out.last?.doneAt ?? 0), step.at), doneAt: step.at + 5))
            } else {
                let turn = Self.turn(route.path, at: step.at)
                out.append(Maneuver(icon: icon(verb: verb, turn: turn, drivesOnLeft: drivesOnLeft),
                                    road: road, at: step.at, doneAt: step.at + 8))
            }
        }
        // Turns that follow at once are gone from the dash within a second or two, so announce them with the one before.
        for i in out.indices.dropLast() where out[i + 1].at - out[i].at < 50 {
            guard let next = then(out[i + 1].icon) else { continue }
            let both = out[i].road + ", then " + next
            if both.count <= BccuPayload.turnRoadMax { out[i].road = both }
        }
        let end = route.path.length
        out.append(Maneuver(icon: .end, road: DashText.road(destination), at: end, doneAt: .infinity))
        return out
    }

    // MARK: Words

    static func isArrival(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.hasPrefix("arrive") || t.contains("destination is") || t.contains("your destination")
    }

    /// The instruction without place names, so "Turn right onto Left Bank Road" cannot be misread.
    static func verb(_ text: String) -> String {
        var t = text.lowercased()
        for stop in [" onto ", " toward ", " towards ", " at ", " on "] {
            if let r = t.range(of: stop) { t = String(t[..<r.lowerBound]) }
        }
        return t
    }

    static func icon(verb: String, turn: Double?, drivesOnLeft: Bool) -> TurnIcon {
        func has(_ words: String...) -> Bool { words.contains { verb.contains($0) } }
        let left = has("left"), right = has("right")

        if has("u-turn", "u turn", "uturn") { return drivesOnLeft ? .uturnRight : .uturnLeft }
        if has("ferry") { return .ferry }
        if left != right {
            if has("sharp") { return left ? .heavyLeft : .heavyRight }
            if has("slight", "bear", "veer") { return left ? .lightLeft : .lightRight }
            if has("keep", "stay") { return left ? .keepLeft : .keepRight }
            if has("exit") { return left ? .leaveHighwayLeftLane : .leaveHighwayRightLane }
            return left ? .quiteLeft : .quiteRight
        }
        if has("middle") { return .keepMiddle }
        if has("exit", "off-ramp") { return drivesOnLeft ? .leaveHighwayLeftLane : .leaveHighwayRightLane }
        if has("merge", "on-ramp") { return drivesOnLeft ? .enterHighwayLeftLane : .enterHighwayRightLane }
        if has("continue", "straight", "proceed", "head ") { return .goStraight }

        guard let turn else { return .goStraight }
        switch abs(turn) {
        case ..<20: return .goStraight
        case ..<60: return turn < 0 ? .lightLeft : .lightRight
        case ..<120: return turn < 0 ? .quiteLeft : .quiteRight
        case ..<165: return turn < 0 ? .heavyLeft : .heavyRight
        default: return drivesOnLeft ? .uturnRight : .uturnLeft
        }
    }

    /// What to print next to the arrow: the road you turn into, else where it leads, else the junction, else the words.
    static func roadLine(_ text: String) -> String {
        func after(_ word: String, stop: [String]) -> String? {
            guard let r = text.range(of: word, options: .caseInsensitive) else { return nil }
            var rest = String(text[r.upperBound...])
            for s in stop { if let e = rest.range(of: s, options: .caseInsensitive) { rest = String(rest[..<e.lowerBound]) } }
            let clean = DashText.road(rest)
            return clean.isEmpty ? nil : clean
        }
        let name = after(" onto ", stop: [" toward ", " towards "]) ?? after(" toward ", stop: []) ?? after(" towards ", stop: [])
            ?? after(" at ", stop: [])
        var exit = ""
        if let r = text.range(of: #"\bexit [0-9]+[A-Za-z]?\b"#, options: [.regularExpression, .caseInsensitive]) {
            exit = "Exit " + text[r].dropFirst(5)
        }
        let line = [exit, name ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        return DashText.road(line.isEmpty ? brief(text) : line)
    }

    /// "Take a slight left turn" -> "Slight left". The arrow says the rest.
    static func brief(_ text: String) -> String {
        guard let r = text.range(of: #"^take an? (slight |sharp )?(left|right)( turn)?$"#, options: [.regularExpression, .caseInsensitive])
        else { return text }
        let words = text[r].split(separator: " ").dropFirst(2).filter { $0.lowercased() != "turn" }.joined(separator: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    static func then(_ icon: TurnIcon) -> String? {
        switch icon {
        case .quiteLeft, .lightLeft, .heavyLeft: return "left"
        case .quiteRight, .lightRight, .heavyRight: return "right"
        case .keepLeft: return "keep left"
        case .keepRight: return "keep right"
        case .uturnLeft, .uturnRight: return "U-turn"
        default: return nil
        }
    }

    // MARK: Geometry

    static func turn(_ path: Polyline, at s: Double) -> Double? {
        guard s > 10, s < path.length - 10 else { return nil }
        return Geo.turn(path.heading(from: s - 35, to: s - 8), path.heading(from: s + 8, to: s + 35))
    }

    /// The part of a route that runs around a roundabout. Directions mark its exit; the entrance is found by walking
    /// back while the path keeps curving the way traffic circulates.
    struct Ring {
        var entrance: Double
        /// Direction change from the approach to the exit road, -180...180, positive = right. nil if unknown.
        var turn: Double?
        var clockwise: Bool

        init(path: Polyline, exit: Double, drivesOnLeft: Bool) {
            clockwise = drivesOnLeft
            entrance = exit
            guard exit > 20 else { return }
            let step = 5.0, sign = clockwise ? 1.0 : -1.0
            func heading(_ s: Double) -> Double { path.heading(from: s, to: s + step) }

            var s = exit - 2 * step, straight = 0.0, curved = 0.0
            while s > step, exit - s < 400 {
                let bend = Geo.turn(heading(s - step), heading(s)) * sign
                if bend < -12 { break }                       // the swerve into the ring
                if bend < 1 { straight += step } else { straight = 0; curved += bend }
                if straight >= 25 { s += straight; break }    // an ordinary road
                s -= step
            }
            // Less than 30 degrees of circulation: the map draws it as a plain junction.
            if curved >= 30 { entrance = max(0, s) }
            let approach = path.heading(from: max(0, entrance - 35), to: max(1, entrance - 8))
            if exit + 10 < path.length { turn = Geo.turn(approach, path.heading(from: exit + 8, to: exit + 35)) }
        }

        func icon(verb: String) -> TurnIcon {
            // The words bound the angle when they are specific; exit numbers alone say nothing about direction.
            var angle = turn ?? 0
            var travel: Double
            if verb.contains("u-turn") {
                travel = 360
            } else {
                if verb.contains("left") { angle = min(max(angle, -135), -45) }
                else if verb.contains("right") { angle = min(max(angle, 45), 135) }
                else if verb.contains("continue") || verb.contains("straight") { angle = min(max(angle, -45), 45) }
                travel = clockwise ? 180 + angle : 180 - angle
            }
            travel = min(max(travel, 22.5), 360)
            let section = UInt8((travel / 22.5).rounded())     // 1...16
            return TurnIcon(rawValue: (clockwise ? 41 : 25) + section) ?? .goStraight
        }
    }
}
