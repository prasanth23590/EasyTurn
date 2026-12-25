import Foundation

/// What a week, a month, a year or all recorded rides add up to. Worked out on the iPhone from its own trips.
public struct RideInsights: Equatable, Sendable {
    public enum Period: String, CaseIterable, Sendable { case week = "Week", month = "Month", year = "Year", all = "All" }

    public struct Bar: Equatable, Identifiable, Sendable {
        public var start: Date, metres: Double
        public var id: Date { start }
    }

    /// Hard braking, compared with all rides before the period.
    public struct Smoothness: Equatable, Sendable {
        public enum Verdict: Sendable { case smoother, usual, rougher }
        public var per100km: Double, usual: Double
        public var verdict: Verdict {
            if abs(per100km - usual) < 0.5 { return .usual }
            return per100km < usual * 0.8 ? .smoother : per100km > usual * 1.25 ? .rougher : .usual
        }
    }

    /// nil for all rides.
    public private(set) var interval: DateInterval?
    public private(set) var rides = 0
    /// Metres.
    public private(set) var distance = 0.0
    public private(set) var movingTime = 0.0
    /// Metres in the period before, nil if there were no rides to compare with.
    public private(set) var previousDistance: Double?
    /// Days of a week, weeks of a month, months of a year, or years.
    public private(set) var bars: [Bar] = []
    /// nil until there are enough kilometres for it to mean something.
    public private(set) var smoothness: Smoothness?

    /// m/s
    public var averageSpeed: Double { movingTime > 0 ? distance / movingTime : 0 }

    public init(trips: [TripSummary], period: Period, now: Date = Date(), calendar: Calendar = .current) {
        let unit: Calendar.Component? = switch period { case .week: .weekOfYear; case .month: .month; case .year: .year; case .all: nil }
        interval = unit.flatMap { calendar.dateInterval(of: $0, for: now) }
        let span = interval
        // The end of a DateInterval belongs to the next one.
        func inside(_ t: TripSummary, _ i: DateInterval) -> Bool { t.start >= i.start && t.start < i.end }
        let mine = span.map { s in trips.filter { inside($0, s) } } ?? trips
        rides = mine.count
        distance = mine.reduce(0) { $0 + $1.distance }
        movingTime = mine.reduce(0) { $0 + $1.movingTime }

        if let unit, let span, let earlier = calendar.dateInterval(of: unit, for: span.start.addingTimeInterval(-1)) {
            let before = trips.filter { inside($0, earlier) }
            previousDistance = before.isEmpty ? nil : before.reduce(0) { $0 + $1.distance }
        }

        let step: Calendar.Component = switch period { case .week: .day; case .month: .weekOfYear; case .year: .month; case .all: .year }
        if let first = span?.start ?? trips.map(\.start).min(), let end = span?.end ?? trips.map(\.start).max()?.addingTimeInterval(1) {
            var at = first
            while at < end, let slot = calendar.dateInterval(of: step, for: at) {
                bars.append(Bar(start: at, metres: mine.filter { $0.start >= at && $0.start < slot.end }.reduce(0) { $0 + $1.distance }))
                at = slot.end
            }
        }

        if let span {
            let before = trips.filter { $0.start < span.start }, usualDistance = before.reduce(0) { $0 + $1.distance }
            if distance >= 50_000, usualDistance >= 100_000 {
                smoothness = Smoothness(per100km: Double(mine.reduce(0) { $0 + $1.hardBraking }) / distance * 100_000,
                                        usual: Double(before.reduce(0) { $0 + $1.hardBraking }) / usualDistance * 100_000)
            }
        }
    }
}
