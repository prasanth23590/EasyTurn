/// Decides when what the dash shows can no longer be trusted, and when a ride is over although nobody said so.
/// Location updates cannot do this: their absence is the problem. Ask once a second.
public struct RideWatch: Sendable {
    public enum End: String, Sendable { case bikeOff = "bike switched off", bikeOffNearby = "bike switched off near the destination", standing = "no movement" }

    /// Fixes arrive about once a second. Ten seconds is 170 m at 60 km/h.
    static let signalLimit = 10.0
    static let nearby = 300.0, nearbyLimit = 120.0
    /// The same patience as for recorded trips: a fuel stop is part of the ride.
    static let bikeOffLimit = 600.0, standingLimit = 1800.0

    private var lastGood: Double
    private var lastMoved: Double
    private var bikeOffSince: Double?

    public init(start: Double) { lastGood = start; lastMoved = start }

    public mutating func fix(accuracy: Double, speed: Double?, at time: Double) {
        if (0...100).contains(accuracy) { lastGood = time }
        if (speed ?? 0) > 1.5 { lastMoved = time }
    }

    public mutating func bike(connected: Bool, at time: Double) {
        bikeOffSince = connected ? nil : bikeOffSince ?? time
    }

    public func signalLost(at time: Double) -> Bool { time - lastGood > Self.signalLimit }

    /// `left`: metres to the destination, if known.
    public func ended(at time: Double, left: Double?) -> End? {
        if let off = bikeOffSince {
            if time - off > Self.bikeOffLimit { return .bikeOff }
            if time - off > Self.nearbyLimit, (left ?? .infinity) < Self.nearby { return .bikeOffNearby }
        }
        return time - lastMoved > Self.standingLimit ? .standing : nil
    }
}
