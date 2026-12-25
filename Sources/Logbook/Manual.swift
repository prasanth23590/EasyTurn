/// Figures from KTM's owner's manual for the 390 Adventure X, 2025 (3240184en). Facts only, no text or pictures from it.
/// The manual says that service intervals can differ between countries, so the app offers them and never applies them by itself.
public enum OwnersManual {
    /// The figures are right for this bike only.
    public static func covers(_ model: BikeModel?) -> Bool { model == .adventureX390 }

    public static let title = "390 Adventure X owner\u{2019}s manual, 2025"

    public struct Interval: Identifiable, Sendable {
        public let name: String, km: Double?, months: Int?
        public var id: String { name }
    }

    /// Pages 63 and 64.
    public static let schedule = [
        Interval(name: "Service and Oil Change", km: 10_000, months: 12),
        Interval(name: "Air Filter", km: 10_000, months: nil),
        Interval(name: "Valve Clearance", km: 20_000, months: nil),
        Interval(name: "Brake Fluid", km: nil, months: 24),
        Interval(name: "Coolant", km: nil, months: 48),
    ]

    /// Litres, both approximate. Pages 131 and 132.
    public static let tank = 14.0, reserve = 2.0

    public struct Figure: Identifiable, Sendable {
        public let name: String, value: String
        public var id: String { name }
    }

    /// Pages 72, 98, 130 and 132.
    public static let figures = [
        Figure(name: "Tyres, Solo", value: "2.0 bar front, 2.0 rear"),
        Figure(name: "Tyres, Passenger or Full Load", value: "2.0 bar front, 2.2 rear"),
        Figure(name: "Engine Oil", value: "SAE 15W/50, 1.7 L"),
        Figure(name: "Coolant", value: "1.2 L"),
        Figure(name: "Fuel Tank", value: "about 14 L, 2 L reserve"),
        Figure(name: "Battery", value: "ETZ-9-BS, 12 V, 8 Ah"),
        Figure(name: "Chain Tension", value: "5 to 7 mm"),
    ]
}

extension Garage {
    /// Kilometres from a full tank down to the reserve, at the measured average. Only for the bike whose tank is known.
    public var kmToReserve: Double? {
        OwnersManual.covers(model) ? kmPerLitre.map { $0 * (OwnersManual.tank - OwnersManual.reserve) } : nil
    }
}
