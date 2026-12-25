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

    /// How much of the interval is used up, 0 to 1, whichever of distance and time is further along.
    public func progress(odometer: Double, now: Date, calendar: Calendar = .current) -> Double {
        let left = due(odometer: odometer, now: now, calendar: calendar)
        let byKm = everyKm.flatMap { every in left.km.map { every > 0 ? 1 - $0 / every : 0 } }
        let whole = everyMonths.flatMap { calendar.date(byAdding: .month, value: $0, to: lastDate) }.map { $0.timeIntervalSince(lastDate) / 86_400 }
        let byDays = whole.flatMap { all in left.days.map { all > 0 ? 1 - Double($0) / all : 0 } }
        return min(1, max(0, byKm ?? 0, byDays ?? 0))
    }
}

public struct ParkedSpot: Codable, Equatable, Sendable {
    public var point: GeoPoint
    public var date: Date
    /// The signal was gone at the bike itself (underground parking): this is the last place it was good.
    public var lastSeen: Bool?
    public init(point: GeoPoint, date: Date, lastSeen: Bool? = nil) { self.point = point; self.date = date; self.lastSeen = lastSeen }
}

/// The bikes the rider can choose from. The dash does not say which one it is on: it reports only the part number of its Bluetooth unit.
public enum BikeModel: String, CaseIterable, Identifiable, Sendable {
    // The 349 cc bike in India is the plain "390 Adventure"; X, S and R have 399 cc.
    case adventureX390 = "390 Adventure X", adventure390 = "390 Adventure", adventureS390 = "390 Adventure S", adventureR390 = "390 Adventure R", adventure250 = "250 Adventure"
    case duke390 = "390 Duke", dukeR390 = "390 Duke R", duke250 = "250 Duke", duke200 = "200 Duke", duke125 = "125 Duke"
    case enduroR390 = "390 Enduro R", enduroR125 = "125 Enduro R", smcR390 = "390 SMC R", smcR125 = "125 SMC R"
    case svartpilen401 = "Svartpilen 401", svartpilen125 = "Svartpilen 125", vitpilen401 = "Vitpilen 401", vitpilen250 = "Vitpilen 250", vitpilen125 = "Vitpilen 125"
    case other = "Another Model"
    public var id: String { rawValue }

    /// The picture of the bike, rendered with tools/bikes. None for a model the app does not know.
    public var picture: String? {
        switch self {
        case .adventureX390: "advx"
        case .adventure390: "adv390"
        case .adventureS390: "advs"
        case .adventureR390: "advr"
        case .adventure250: "adv250"
        case .duke390, .dukeR390: "duke390"
        case .duke250: "duke250"
        case .duke200: "duke200"
        case .duke125: "duke125"
        case .enduroR390: "enduro390"
        case .enduroR125: "enduro125"
        case .smcR390: "smc390"
        case .smcR125: "smc125"
        case .svartpilen401: "svart401"
        case .svartpilen125: "svart125"
        case .vitpilen401: "vit401"
        case .vitpilen250: "vit250"
        case .vitpilen125: "vit125"
        case .other: nil
        }
    }
}

/// A specification the rider looked up, for bikes the app has no manual for.
public struct BikeFigure: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String, value: String
    public init(name: String, value: String) { self.name = name; self.value = value }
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
    // Both came with 0.8.0 and are optional: a file without them must still open. The name is kept as text, so that
    // an older version of the app can open a file with a model it does not know.
    private var modelName: String?
    private var ownFigures: [BikeFigure]?

    public init() {}

    public var model: BikeModel? {
        get { modelName.flatMap(BikeModel.init) }
        set { modelName = newValue?.rawValue }
    }
    /// What the rider entered.
    public var figures: [BikeFigure] {
        get { ownFigures ?? [] }
        set { ownFigures = newValue.isEmpty ? nil : newValue }
    }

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
