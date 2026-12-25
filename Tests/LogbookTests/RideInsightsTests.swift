import XCTest
@testable import Logbook

final class RideInsightsTests: XCTestCase {
    private var calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kolkata")!; c.firstWeekday = 2; return c }()
    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    private func trip(_ start: Date, km: Double, hours: Double = 1, brakes: Int = 0) -> TripSummary {
        var t = TripSummary(start: start, end: start.addingTimeInterval(hours * 3600))
        t.distance = km * 1000; t.movingTime = hours * 3600; t.hardBraking = brakes
        return t
    }
    /// Friday, 25 December 2026.
    private var now: Date { day(2026, 12, 25, 18) }
    private func insights(_ trips: [TripSummary], _ period: RideInsights.Period) -> RideInsights { RideInsights(trips: trips, period: period, now: now, calendar: calendar) }

    func testWeekAddsUpAndHasSevenBars() {
        let i = insights([trip(day(2026, 12, 21), km: 24), trip(day(2026, 12, 25), km: 30, hours: 0.5), trip(day(2026, 12, 25, 17), km: 11, hours: 0.5), trip(day(2026, 12, 20), km: 99)], .week)
        XCTAssertEqual(i.distance, 65_000, accuracy: 1)
        XCTAssertEqual(i.rides, 3)
        XCTAssertEqual(i.movingTime, 7200, accuracy: 1)
        XCTAssertEqual(i.averageSpeed * 3.6, 32.5, accuracy: 0.01)
        XCTAssertEqual(i.bars.map { ($0.metres / 1000).rounded() }, [24, 0, 0, 0, 41, 0, 0])
        XCTAssertEqual(i.previousDistance, 99_000)
        XCTAssertEqual(i.interval?.start, day(2026, 12, 21, 0))
    }

    func testMonthHasWeeksAndYearHasMonths() {
        let trips = [trip(day(2026, 12, 2), km: 10), trip(day(2026, 12, 24), km: 20), trip(day(2026, 1, 5), km: 7)]
        let month = insights(trips, .month), year = insights(trips, .year)
        XCTAssertEqual(month.distance, 30_000, accuracy: 1)
        // 30 November to 3 January: the first and last weeks are cut at the month's ends.
        XCTAssertEqual(month.bars.count, 5)
        XCTAssertEqual(month.bars.reduce(0) { $0 + $1.metres }, 30_000, accuracy: 1)
        XCTAssertEqual(month.bars[0].start, day(2026, 12, 1, 0))
        XCTAssertEqual(year.bars.count, 12)
        XCTAssertEqual(year.bars[0].metres, 7000, accuracy: 1)
        XCTAssertEqual(year.bars[11].metres, 30_000, accuracy: 1)
    }

    /// Without rides in the period before there is nothing to compare with, and "All" never compares.
    func testNoFalseComparison() {
        XCTAssertNil(insights([trip(day(2026, 12, 25), km: 5)], .week).previousDistance)
        let all = insights([trip(day(2024, 3, 1), km: 5), trip(day(2026, 12, 25), km: 6)], .all)
        XCTAssertNil(all.previousDistance)
        XCTAssertNil(all.interval)
        XCTAssertEqual(all.bars.count, 3)
        XCTAssertEqual(all.distance, 11_000, accuracy: 1)
    }

    func testNoTrips() {
        for period in RideInsights.Period.allCases {
            let i = insights([], period)
            XCTAssertEqual(i.distance, 0)
            XCTAssertEqual(i.averageSpeed, 0)
            XCTAssertNil(i.smoothness)
        }
        XCTAssertTrue(insights([], .all).bars.isEmpty)
    }

    func testSmoothnessNeedsEnoughKilometres() {
        XCTAssertNil(insights([trip(day(2026, 12, 25), km: 40, brakes: 1), trip(day(2026, 11, 1), km: 500, brakes: 20)], .week).smoothness)
        XCTAssertNil(insights([trip(day(2026, 12, 25), km: 80, brakes: 1), trip(day(2026, 11, 1), km: 90, brakes: 20)], .week).smoothness)
    }

    func testSmoothnessComparesWithEarlierRides() {
        let before = trip(day(2026, 11, 1), km: 200, brakes: 10)   // 5 per 100 km
        func rating(_ brakes: Int) -> RideInsights.Smoothness? { insights([trip(day(2026, 12, 25), km: 100, brakes: brakes), before], .week).smoothness }
        XCTAssertEqual(rating(2), .init(per100km: 2, usual: 5))
        XCTAssertEqual(rating(2)?.verdict, .smoother)
        XCTAssertEqual(rating(5)?.verdict, .usual)
        XCTAssertEqual(rating(8)?.verdict, .rougher)
    }

    /// Next to nothing in both is not worth calling better or worse.
    func testTinyDifferencesAreUsual() {
        let i = insights([trip(day(2026, 12, 25), km: 100, brakes: 0), trip(day(2026, 11, 1), km: 1000, brakes: 3)], .week)
        XCTAssertEqual(i.smoothness?.verdict, .usual)
    }

    func testReminderProgressTakesTheFurtherOne() {
        var r = ServiceReminder(name: "Service", everyKm: 1000, everyMonths: 12, lastOdometer: 5000, lastDate: day(2026, 12, 25, 0))
        XCTAssertEqual(r.progress(odometer: 5250, now: now, calendar: calendar), 0.25, accuracy: 0.001)
        XCTAssertEqual(r.progress(odometer: 9000, now: now, calendar: calendar), 1)
        r.lastDate = day(2026, 6, 25, 0)
        XCTAssertEqual(r.progress(odometer: 5250, now: now, calendar: calendar), 0.501, accuracy: 0.002)
        r.everyKm = nil; r.everyMonths = nil
        XCTAssertEqual(r.progress(odometer: 5250, now: now, calendar: calendar), 0)
    }
}
