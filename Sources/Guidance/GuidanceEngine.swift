import Foundation
import BccuKit

public struct Fix: Sendable {
    public var point: GeoPoint
    /// Horizontal accuracy in metres; negative = invalid.
    public var accuracy: Double
    /// m/s, nil if unknown.
    public var speed: Double?
    /// Degrees from north, nil if unknown.
    public var course: Double?
    /// Seconds on any steady clock.
    public var time: Double

    public init(point: GeoPoint, accuracy: Double, speed: Double?, course: Double?, time: Double) {
        self.point = point
        self.accuracy = accuracy
        self.speed = speed
        self.course = course
        self.time = time
    }
}

public struct TurnGuidance: Equatable, Sendable {
    public var icon: TurnIcon
    public var road: String
    public var distance: Double
    public var remainingDistance: Double
    public var remainingTime: Double
}

/// Follows one route. Pure logic: feed it fixes in time order.
public struct GuidanceEngine: Sendable {
    public enum Status: Equatable, Sendable {
        /// `nil` until the first usable fix.
        case following(TurnGuidance?)
        case offRoute
        case arrived
    }

    public static let offRouteDistance = 40.0
    public static let offRouteTime = 5.0
    static let arrivalDistance = 30.0

    public let route: Route
    public let maneuvers: [Maneuver]
    /// Metres along the route.
    public private(set) var progress = 0.0
    /// Metres between the last fix and the route.
    public private(set) var deviation = 0.0

    /// The route starts behind the rider. Its first turn means nothing until the rider has turned around.
    public private(set) var mustTurnBack = false

    private var index = 0
    private var lastTime: Double?
    private var strayingSince: Double?
    private var atDoorSince: Double?
    private var fadedSince: Double?
    private var last: TurnGuidance?

    /// `course`: the rider's direction of travel, if moving.
    public init(route: Route, drivesOnLeft: Bool, destination: String, course: Double? = nil) {
        self.route = route
        mustTurnBack = course.map(route.startsBehind) ?? false
        maneuvers = ManeuverMapper.maneuvers(for: route, drivesOnLeft: drivesOnLeft, destination: destination)
    }

    public mutating func update(_ fix: Fix) -> Status {
        guard fix.accuracy >= 0 else { return .following(last) }
        // Underground parking: the signal fades at the destination and the last metres are never seen.
        let left = route.path.length - progress
        let toDoor = fix.point.distance(to: route.path.point(at: route.path.length))
        let faded = fix.accuracy > 20 && left < 150 && toDoor < 100
        if faded, (fix.speed ?? 0) < 1.5 {
            let since = fadedSince ?? fix.time
            fadedSince = since
            if fix.time - since >= 3 { return .arrived }
        } else {
            fadedSince = nil
        }
        guard fix.accuracy <= 100 else { return .following(last) }
        // Silence is not time spent off the route.
        if let lastTime, fix.time - lastTime > 4 { strayingSince = nil }
        let moving = (fix.speed ?? 0) > 2.5
        let course = moving ? fix.course : nil
        let tolerance = max(Self.offRouteDistance, min(fix.accuracy * 1.5, 80))
        let elapsed = max(0, fix.time - (lastTime ?? fix.time))
        let expected = progress + (fix.speed ?? 0) * elapsed
        lastTime = fix.time

        // Look a little behind and as far ahead as could have been ridden since the last fix.
        let ahead = 150 + max(100, 2 * (fix.speed ?? 0) * elapsed)
        var match = route.path.match(fix.point, in: max(0, progress - 60)...max(progress + ahead, 1),
                                     course: course, expected: expected, reach: 30 + (fix.speed ?? 0) * elapsed)
        if match.map({ $0.distance > tolerance }) ?? true {
            // Rejoined further on (a shortcut, or no signal for a while). Demand a close, aligned match.
            let far = route.path.match(fix.point, in: progress...max(route.path.length, progress), course: course, expected: nil)
            if let far, far.distance < 25, course.map({ abs(Geo.turn($0, far.heading)) < 45 }) ?? false { match = far }
        }
        // Stopped at the door, although the drawn route still has a loop around the block to go.
        if route.path.length - progress < 400, (fix.speed ?? 99) < 1.5, fix.accuracy <= 20,
           toDoor < Self.arrivalDistance {
            let since = atDoorSince ?? fix.time
            atDoorSince = since
            if fix.time - since >= 3 { return .arrived }
        } else {
            atDoorSince = nil
        }
        guard let match else { return .following(last) }

        deviation = match.distance
        let wrongWay = (fix.speed ?? 0) > 3 && (fix.course.map { abs(Geo.turn($0, match.heading)) > 120 } ?? false)
        // Rode past a turn: already 20 m away and not heading where the route goes next. No need to wait for 40.
        let onward = route.path.heading(from: match.along + 5, to: match.along + 35)
        let leaving = fix.accuracy <= 15 && match.distance > 20 && match.along + 35 < route.path.length
            && (course.map { abs(Geo.turn($0, onward)) > 60 } ?? false)
        if let course, match.distance <= tolerance, abs(Geo.turn(course, match.heading)) < 60 { mustTurnBack = false }
        if match.distance > tolerance || wrongWay || leaving {
            // A new route from a position this vague, this close, would only confuse.
            if faded { return .following(last) }
            let since = strayingSince ?? fix.time
            strayingSince = since
            return fix.time - since >= Self.offRouteTime ? .offRoute : .following(last)
        }
        strayingSince = nil
        progress = match.along

        let remaining = max(0, route.path.length - progress)
        if remaining <= Self.arrivalDistance { return .arrived }

        // Only forwards, so a jittery fix cannot bring a finished turn back.
        while index < maneuvers.count - 1, progress >= maneuvers[index].doneAt { index += 1 }
        last = guidance
        return .following(last)
    }

    /// The next maneuver as seen from `progress`.
    public var guidance: TurnGuidance {
        let next = maneuvers[index], remaining = max(0, route.path.length - progress)
        return TurnGuidance(
            icon: next.icon,
            road: next.road,
            // Inside a roundabout, count down to its exit.
            distance: max(0, (progress < next.at ? next.at : min(next.doneAt, route.path.length)) - progress),
            remainingDistance: remaining,
            remainingTime: route.expectedTime * remaining / max(route.path.length, 1)
        )
    }
}
