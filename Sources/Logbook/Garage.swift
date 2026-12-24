import Foundation
import Guidance

public struct FuelFill: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var date: Date
    /// Kilometres on the bike's own counter.
    public var odometer: Double
    public var litres: Double
    /// Total paid.
    public var cost: Double
    /// Filled to the top. Consumption can only be measured between two full tanks.
    public var full: Bool
    public init(date: Date, odometer: Double, litres: Double, cost: Double, full: Bool) {
        self.date = date; self.odometer = odometer; self.litres = litres; self.cost = cost; self.full = full
    }
}

public struct ServiceReminder: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var everyKm: Double?
    public var everyMonths: Int?
    public var lastOdometer: Double
    public var lastDate: Date
    public init(name: String, everyKm: Double?, everyMonths: Int?, lastOdometer: Double, lastDate: Date) {
        self.name = name; self.everyKm = everyKm; self.everyMonths = everyMonths
        self.lastOdometer = lastOdometer; self.lastDate = lastDate
    }

    public struct Due: Equatable, Sendable {
        public var km: Double?
        public var days: Int?
        public var overdue: Bool { (km ?? 1) <= 0 || (days ?? 1) <= 0 }
        public var soon: Bool { overdue || (km ?? .infinity) <= 200 || (days ?? .max) <= 14 }
    }

    public func due(odometer: Double, now: Date, calendar: Calendar = .current) -> Due {
        let date = everyMonths.flatMap { calendar.date(byAdding: .month, value: $0, to: lastDate) }
        let days = date.flatMap { calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: $0)).day }
        return Due(km: everyKm.map { lastOdometer + $0 - odometer }, days: days)
    }
}

public struct ParkedSpot: Codable, Equatable, Sendable {
    public var point: GeoPoint
    public var date: Date
    /// The signal was gone at the bike itself (underground parking): this is the last place it was good.
    public var lastSeen: Bool?
    public init(point: GeoPoint, date: Date, lastSeen: Bool? = nil) { self.point = point; self.date = date; self.lastSeen = lastSeen }
}

/// Everything about the bike that the rider enters or the app works out.
public struct Garage: Codable, Equatable, Sendable {
    /// Last reading typed in by the rider, nil until then.
    public private(set) var reading: Double?
    /// Kilometres recorded since that reading.
    public private(set) var riddenSince = 0.0
    public private(set) var fills: [FuelFill] = []
    public var reminders: [ServiceReminder] = []
    public var parked: ParkedSpot?

    public init() {}

    /// Best estimate of what the bike's counter shows now.
    public var odometer: Double? { reading.map { $0 + riddenSince } }

    public mutating func setReading(_ km: Double) { reading = km; riddenSince = 0 }
    public mutating func addRide(metres: Double) { riddenSince += metres / 1000 }

    public mutating func add(_ fill: FuelFill) {
        fills.append(fill)
        fills.sort { $0.odometer < $1.odometer }
        if fill.odometer >= (odometer ?? 0) { setReading(fill.odometer) }
    }
    public mutating func removeFill(_ id: UUID) { fills.removeAll { $0.id == id } }

    /// From the first to the last full tank: what went in after the first covers the distance to the last.
    public var kmPerLitre: Double? { measured.map { $0.km / $0.litres } }
    public var costPerKm: Double? { measured.flatMap { $0.cost > 0 ? $0.cost / $0.km : nil } }

    /// km/L for each stretch that ends with a full tank, by the fill that ended it.
    public var stretches: [UUID: Double] {
        var out: [UUID: Double] = [:], from: Double?, litres = 0.0
        for f in fills {
            if from != nil { litres += f.litres }
            guard f.full else { continue }
            if let start = from, litres > 0, f.odometer > start { out[f.id] = (f.odometer - start) / litres }
            from = f.odometer
            litres = 0
        }
        return out
    }

    private var measured: (km: Double, litres: Double, cost: Double)? {
        guard let a = fills.firstIndex(where: \.full), let b = fills.lastIndex(where: \.full), b > a else { return nil }
        let used = fills[(a + 1)...b], km = fills[b].odometer - fills[a].odometer
        let litres = used.reduce(0) { $0 + $1.litres }
        return km > 0 && litres > 0 ? (km, litres, used.reduce(0) { $0 + $1.cost }) : nil
    }
}
