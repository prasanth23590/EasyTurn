import Foundation
import Guidance

public struct TrackPoint: Codable, Equatable, Sendable {
    public var time: Date
    public var point: GeoPoint
    public var altitude: Double
    /// m/s
    public var speed: Double
    public init(time: Date, point: GeoPoint, altitude: Double, speed: Double) {
        self.time = time; self.point = point; self.altitude = altitude; self.speed = speed
    }
}

public struct TripEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case hardBraking, hardAcceleration, marked }
    public var kind: Kind
    public var time: Date
    public var point: GeoPoint
}

public struct TripSummary: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var start: Date
    public var end: Date
    /// Metres.
    public var distance = 0.0
    /// Seconds spent moving.
    public var movingTime = 0.0
    /// m/s
    public var topSpeed = 0.0
    /// Metres climbed.
    public var climb = 0.0
    /// Stops of a minute or more.
    public var stops = 0
    public var hardBraking = 0
    public var hardAcceleration = 0
    /// Seconds on rough road, nil if the motion sensor was not used.
    public var roughTime: Double?

    public init(start: Date, end: Date) { self.start = start; self.end = end }
    public var averageSpeed: Double { movingTime > 0 ? distance / movingTime : 0 }
}

/// Builds one trip from GPS samples. A value type, so a copy is a checkpoint.
public struct TripRecorder: Codable, Sendable {
    public struct Sample: Sendable {
        public var time: Date, point: GeoPoint, accuracy: Double, altitude: Double
        /// m/s, nil if unknown.
        public var speed: Double?
        public init(time: Date, point: GeoPoint, accuracy: Double, altitude: Double, speed: Double?) {
            self.time = time; self.point = point; self.accuracy = accuracy; self.altitude = altitude; self.speed = speed
        }
    }

    // Typical motorcycle telematics limits, the same ones Navigator Gen3 uses.
    static let hardAccelerationLimit = 3.0, hardBrakingLimit = -3.5
    /// m/s² of shaking (RMS over a window) that counts as rough.
    static let roughLimit = 2.5

    public private(set) var summary: TripSummary
    public private(set) var track: [TrackPoint] = []
    public private(set) var events: [TripEvent] = []

    private var last: TrackPoint?
    /// Distance is measured from here; it moves only when the bike really has.
    private var anchor: GeoPoint?
    private var altitude: Double?
    private var climbFrom: Double?
    private var stillSince: Date?
    private var stopCounted = false

    public init(start: Date, name: String = "") {
        summary = TripSummary(start: start, end: start)
        summary.name = name
    }

    public var isEmpty: Bool { summary.distance < 200 }

    /// How long the bike has been standing, for ending a forgotten recording.
    public func standing(at now: Date) -> TimeInterval { stillSince.map { now.timeIntervalSince($0) } ?? 0 }

    public mutating func add(_ s: Sample) {
        guard s.accuracy >= 0, s.accuracy <= 50 else { return }
        if let last, s.time <= last.time { return }
        let speed = max(0, s.speed ?? 0)
        summary.end = s.time
        let now = TrackPoint(time: s.time, point: s.point, altitude: s.altitude, speed: speed)
        defer { last = now }
        guard let last, let from = anchor else {
            anchor = s.point
            track.append(now)
            return
        }

        let dt = s.time.timeIntervalSince(last.time)
        let moved = from.distance(to: s.point)
        if moved / dt > 90 {
            anchor = s.point                                   // a GPS jump
        } else if speed > 1.5 || moved > max(15, s.accuracy) {
            summary.distance += moved
            anchor = s.point
        }

        if speed > 1 {
            if dt <= 10 { summary.movingTime += dt }
            stillSince = nil
            stopCounted = false
        } else {
            let since = stillSince ?? s.time
            stillSince = since
            if !stopCounted, s.time.timeIntervalSince(since) >= 60 { summary.stops += 1; stopCounted = true }
        }
        // Two fixes must agree, so one bad value cannot set a record.
        summary.topSpeed = max(summary.topSpeed, min(speed, last.speed))

        if s.accuracy <= 20 {
            let smooth = altitude.map { $0 + 0.2 * (s.altitude - $0) } ?? s.altitude
            altitude = smooth
            let base = climbFrom ?? smooth
            if smooth > base + 5 { summary.climb += smooth - base; climbFrom = smooth }
            else if smooth < base { climbFrom = smooth } else { climbFrom = base }
        }

        if s.speed != nil, dt >= 0.5, dt <= 3 {
            let a = (speed - last.speed) / dt
            if a >= Self.hardAccelerationLimit { note(.hardAcceleration, now) }
            if a <= Self.hardBrakingLimit { note(.hardBraking, now) }
        }

        // Standing still adds nothing, but coming to a stop must show.
        if let kept = track.last, kept.point.distance(to: s.point) >= 5 || s.time.timeIntervalSince(kept.time) >= 30
            || (speed < 1) != (kept.speed < 1) { track.append(now) }
    }

    /// One window of motion-sensor shaking.
    public mutating func addShake(rms: Double, seconds: Double) {
        guard let last, last.speed > 4 else { return }
        summary.roughTime = (summary.roughTime ?? 0) + (rms > Self.roughLimit ? seconds : 0)
    }

    public mutating func mark(at time: Date) {
        guard let last else { return }
        events.append(TripEvent(kind: .marked, time: time, point: last.point))
    }

    private mutating func note(_ kind: TripEvent.Kind, _ at: TrackPoint) {
        // One manoeuvre spans several fixes.
        if let previous = events.last(where: { $0.kind == kind }), at.time.timeIntervalSince(previous.time) < 4 { return }
        events.append(TripEvent(kind: kind, time: at.time, point: at.point))
        if kind == .hardBraking { summary.hardBraking += 1 } else { summary.hardAcceleration += 1 }
    }
}

public enum GPX {
    public static func document(name: String, track: [TrackPoint], events: [TripEvent]) -> String {
        let iso = ISO8601DateFormatter()
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="EasyTurn" xmlns="http://www.topografix.com/GPX/1/1">

        """
        for e in events where e.kind == .marked {
            out += "<wpt lat=\"\(e.point.latitude)\" lon=\"\(e.point.longitude)\"><time>\(iso.string(from: e.time))</time><name>Marked</name></wpt>\n"
        }
        out += "<trk><name>\(escape(name))</name><trkseg>\n"
        for p in track {
            out += "<trkpt lat=\"\(p.point.latitude)\" lon=\"\(p.point.longitude)\"><ele>\((p.altitude * 10).rounded() / 10)</ele><time>\(iso.string(from: p.time))</time></trkpt>\n"
        }
        return out + "</trkseg></trk></gpx>\n"
    }
}
