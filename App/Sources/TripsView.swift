import Charts
import Guidance
import Logbook
import MapKit
import SwiftUI

struct TripsView: View {
    @Environment(LogbookStore.self) private var store
    @AppStorage(TripTracker.recordKey) private var record = false
    @AppStorage("rides.period") private var period = RideInsights.Period.week

    var body: some View {
        NavigationStack {
            Group {
                if store.trips.isEmpty { empty } else { list }
            }
            .background(Color.canvas)
            .navigationTitle("Your Rides")
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No Rides Yet", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        } description: {
            Text(record ? "Your next ride with directions is recorded by itself. You can also tap Record a Ride on the Go tab."
                        : "Keep the route, distance, time and speed of your rides. They stay on this iPhone.")
        } actions: {
            if !record { Button("Record My Rides") { record = true }.primaryAction() }
        }
    }

    private var list: some View {
        let months = Dictionary(grouping: store.trips) { Calendar.current.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }
        return List {
            InsightsView(insights: RideInsights(trips: store.trips, period: period), costPerKm: store.garage.costPerKm, period: $period)
                .listRowInsets(.init(top: 4, leading: 20, bottom: 12, trailing: 20)).listRowSeparator(.hidden).listRowBackground(Color.canvas)
            ForEach(months.keys.sorted(by: >), id: \.self) { month in
                let trips = months[month] ?? []
                HStack(alignment: .firstTextBaseline) {
                    Text(month, format: .dateTime.month(.wide).year()).font(.app(.title3, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(TripText.distance(trips.reduce(0) { $0 + $1.distance })).font(.app(.subheadline)).foregroundStyle(.secondary).monospacedDigit()
                }
                .listRowInsets(.init(top: 18, leading: 20, bottom: 4, trailing: 20)).listRowSeparator(.hidden).listRowBackground(Color.canvas)
                ForEach(trips) { trip in
                    row(trip).listRowInsets(.init(top: 8, leading: 20, bottom: 8, trailing: 20)).listRowSeparator(.hidden).listRowBackground(Color.canvas)
                }
                .onDelete { offsets in offsets.map { trips[$0] }.forEach(store.delete) }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
    }

    private func row(_ trip: TripSummary) -> some View {
        NavigationLink { TripDetailView(trip: trip) } label: {
            HStack(spacing: 14) {
                MapThumb(id: trip.id.uuidString) { await store.detail(trip)?.track.map(\.point) ?? [] }
                VStack(alignment: .leading, spacing: 3) {
                    Text(trip.title).font(.app(.headline)).lineLimit(1)
                    Text("\(TripText.distance(trip.distance)) \u{00B7} \(TripText.duration(trip.movingTime))").font(.app(.subheadline)).foregroundStyle(.secondary).monospacedDigit()
                    Text(trip.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())).font(.app(.footnote)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// What the chosen period adds up to. Everything here is worked out on this iPhone from the recorded rides.
private struct InsightsView: View {
    let insights: RideInsights, costPerKm: Double?
    @Binding var period: RideInsights.Period

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            tabs
            VStack(alignment: .leading, spacing: 6) {
                Text(TripText.distance(insights.distance)).font(.app(size: 44, .bold, relativeTo: .largeTitle)).monospacedDigit().contentTransition(.numericText())
                Text(dates).font(.app(.subheadline)).foregroundStyle(.secondary)
                if let comparison {
                    HStack(spacing: 6) { Image(systemName: comparison.symbol).accessibilityHidden(true); Text(comparison.text) }
                        .font(.app(.footnote, .semibold)).foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 12).padding(.vertical, 7).background(Color.tint, in: .capsule).padding(.top, 2)
                }
            }
            if insights.rides > 0 { chart }
            HStack(spacing: 10) {
                tile("timer", TripText.duration(insights.movingTime, zero: "0 min"), "riding")
                tile("speedometer", TripText.speed(insights.averageSpeed), "average")
                if let costPerKm, insights.distance > 0 {
                    tile("fuelpump", (costPerKm * insights.distance / 1000).formatted(.currency(code: TripText.currency).precision(.fractionLength(0))), "fuel, about")
                } else {
                    tile("flag.checkered", "\(insights.rides)", insights.rides == 1 ? "ride" : "rides")
                }
            }
            if let s = insights.smoothness { smoothness(s) }
        }
        .animation(.snappy, value: period)
    }

    private var tabs: some View {
        HStack(spacing: 24) {
            ForEach(RideInsights.Period.allCases, id: \.self) { p in
                Button { period = p } label: {
                    Text(p.rawValue).font(.app(.callout, .semibold)).foregroundStyle(p == period ? Color.ink : Color.secondary)
                        .frame(minHeight: 44)
                        .overlay(alignment: .bottom) { if p == period { Rectangle().fill(Color.ink).frame(height: 2) } }
                }
                .buttonStyle(.plain)   // several buttons in one list row
                .accessibilityAddTraits(p == period ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private var dates: String {
        guard let i = insights.interval else { return insights.rides == 1 ? "1 ride" : "\(insights.rides) rides" }
        switch period {
        case .week: return (i.start..<i.end.addingTimeInterval(-1)).formatted(.interval.day().month(.wide))
        case .month: return i.start.formatted(.dateTime.month(.wide).year())
        default: return i.start.formatted(.dateTime.year())
        }
    }

    /// The period is usually not over yet, so less than last time is not called "less".
    private var comparison: (text: String, symbol: String)? {
        guard let before = insights.previousDistance else { return nil }
        let name = "last \(period.rawValue.lowercased())", more = insights.distance - before
        return more >= 1000 ? ("\(TripText.distance(more)) more than \(name)", "arrow.up.right") : ("\(TripText.distance(before)) \(name)", "calendar")
    }

    private var chart: some View {
        let most = insights.bars.map(\.metres).max() ?? 0
        return Chart(insights.bars) { bar in
            BarMark(x: .value("When", label(bar.start)), y: .value("km", max(bar.metres, most * 0.02) / 1000), width: .ratio(0.72))
                .foregroundStyle(bar.metres == 0 ? Color.hairline : bar.metres == most ? Color.fill : Color.accentColor.opacity(0.30))
                .cornerRadius(7)
                .annotation(position: .top, spacing: 4) {
                    if bar.metres == most { Text("\(Int((bar.metres / 1000).rounded()))").font(.app(.caption, .bold)).monospacedDigit() }
                }
                .accessibilityLabel(label(bar.start)).accessibilityValue(TripText.distance(bar.metres))
        }
        .chartXScale(domain: insights.bars.map { label($0.start) })
        .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.app(.caption)) } }
        .chartYAxis(.hidden)
        .frame(height: 140)
    }

    /// Each must be different: bars with the same name would be stacked.
    private func label(_ date: Date) -> String {
        switch period {
        case .week: date.formatted(.dateTime.weekday(.abbreviated))
        case .month: date.formatted(.dateTime.day())
        case .year: date.formatted(.dateTime.month(insights.bars.count > 6 ? .narrow : .abbreviated)) + String(repeating: "\u{200B}", count: Calendar.current.component(.month, from: date))
        case .all: date.formatted(.dateTime.year())
        }
    }

    private func tile(_ symbol: String, _ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Figure(value: value, label: label)
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
        .raised(.rect(cornerRadius: 18, style: .continuous))
    }

    private func smoothness(_ s: RideInsights.Smoothness) -> some View {
        func n(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(0...1))) }
        let title = switch s.verdict { case .smoother: "Smoother than your usual"; case .usual: "As smooth as usual"; case .rougher: "More hard braking than usual" }
        return HStack(spacing: 14) {
            IconTile(symbol: s.verdict == .rougher ? "exclamationmark.triangle" : "leaf", caution: s.verdict == .rougher)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(.headline))
                Text("\(n(s.per100km)) hard brakes per 100 km, usually \(n(s.usual))").font(.app(.subheadline)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .card()
    }
}

extension TripSummary {
    var title: String {
        if !name.isEmpty { return name }
        switch Calendar.current.component(.hour, from: start) {
        case 4..<12: return "Morning Ride"
        case 12..<17: return "Afternoon Ride"
        case 17..<21: return "Evening Ride"
        default: return "Night Ride"
        }
    }
}

struct TripDetailView: View {
    @Environment(LogbookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let trip: TripSummary
    @Environment(\.colorScheme) private var scheme
    @State private var detail: LogbookStore.Detail?
    @State private var loading = true
    @State private var file: URL?
    @State private var renaming = false
    @State private var confirmDelete = false
    @State private var name = ""

    private var current: TripSummary { store.trips.first { $0.id == trip.id } ?? trip }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let detail {
                    map(detail)
                } else {
                    Group {
                        if loading { ProgressView() } else {
                            Label("The route of this ride can\u{2019}t be read.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 380).background(Color.tint)
                }
                VStack(alignment: .leading, spacing: 20) {
                    heading
                    numbers
                    Divider().overlay(Color.hairline)
                    highlights
                    if let detail, detail.track.count > 10 {
                        Divider().overlay(Color.hairline)
                        speed(detail)
                    }
                    Text("Measured by your iPhone, not the bike. In a pocket, hard braking and rough road are estimates.")
                        .font(.app(.footnote)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 22).padding(.top, 26).padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.canvas, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
                .padding(.top, -28)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.canvas)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            Menu {
                if let file { ShareLink("Share as GPX", item: file) }
                Button("Rename", systemImage: "pencil") { name = current.name; renaming = true }
                Button("Delete Ride", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: { Label("More", systemImage: "ellipsis.circle") }
        }
        .alert("Rename Ride", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Save") { store.rename(trip, to: name.trimmingCharacters(in: .whitespaces)) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this ride?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Ride", role: .destructive) { store.delete(trip); dismiss() }
        }
        .task {
            detail = await store.detail(trip)
            loading = false
            if let detail { file = await store.gpx(current, detail) }
        }
        .onDisappear { if let file { try? FileManager.default.removeItem(at: file) } }
    }

    private func map(_ detail: LogbookStore.Detail) -> some View {
        Map(interactionModes: [.pan, .zoom]) {
            MapPolyline(coordinates: detail.track.map { CLLocationCoordinate2D($0.point) }).stroke(Color.route(scheme), lineWidth: 6)
            if let a = detail.track.first { Marker("Start", systemImage: "flag.fill", coordinate: .init(a.point)).tint(.green) }
            if let b = detail.track.last { Marker("End", systemImage: "flag.checkered", coordinate: .init(b.point)).tint(Color.brand) }
            ForEach(detail.events.indices, id: \.self) { i in
                let event = detail.events[i]
                Marker(event.kind.title, systemImage: event.kind.symbol, coordinate: .init(event.point)).tint(event.kind == .marked ? .blue : Color(light: 0xB86E00, dark: 0xB86E00))
            }
        }
        .safeAreaPadding(.top, 100)      // the ride stays clear of the buttons
        .safeAreaPadding(.bottom, 32)   // the sheet below covers the map's edge and must not cover Apple's name
        .frame(height: 400)
    }

    private var heading: some View {
        let t = current
        return VStack(alignment: .leading, spacing: 6) {
            Text(t.title).font(.app(.title, .bold)).accessibilityAddTraits(.isHeader)
            Text("\(t.start.formatted(.dateTime.weekday(.wide).day().month(.wide))), \((t.start..<max(t.start, t.end)).formatted(date: .omitted, time: .shortened))")
                .font(.app(.subheadline)).foregroundStyle(.secondary)
        }
    }

    private var numbers: some View {
        let t = current
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { figures(t) }
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 16) { figures(t) }
        }
    }

    @ViewBuilder private func figures(_ t: TripSummary) -> some View {
        Figure(value: TripText.distance(t.distance), label: "distance").frame(maxWidth: .infinity, alignment: .leading)
        Figure(value: TripText.duration(t.movingTime), label: "riding").frame(maxWidth: .infinity, alignment: .leading)
        Figure(value: TripText.speed(t.averageSpeed), label: "average").frame(maxWidth: .infinity, alignment: .leading)
        Figure(value: TripText.speed(t.topSpeed), label: "top").frame(maxWidth: .infinity, alignment: .leading)
    }

    private var highlights: some View {
        let t = current, hard = t.hardBraking + t.hardAcceleration
        func count(_ n: Int, _ one: String, _ many: String) -> String { n == 0 ? "no \(many)" : "\(n) \(n == 1 ? one : many)" }
        let calm = Double(hard) / max(t.distance, 1) * 100_000 <= 5
        let how = "\(count(t.hardBraking, "hard brake", "hard brakes")), \(count(t.hardAcceleration, "hard acceleration", "hard accelerations"))"
        let road = [t.roughTime.map { "\(TripText.duration($0, zero: "no time")) on rough road" }, count(t.stops, "stop over a minute", "stops over a minute")].compactMap { $0 }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 16) {
            highlight(calm ? "leaf" : "bolt", calm ? "A smooth ride" : "A lively ride", how)
            highlight("mountain.2", "\(Int(t.climb)) m of climbing", road)
        }
    }

    private func highlight(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            IconTile(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(.headline))
                Text(text.prefix(1).uppercased() + text.dropFirst()).font(.app(.subheadline)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func speed(_ detail: LogbookStore.Detail) -> some View {
        let step = max(1, detail.track.count / 300)
        let points = stride(from: 0, to: detail.track.count, by: step).map { detail.track[$0] }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Speed").font(.app(.title3, .bold))
            Chart(points.indices, id: \.self) { i in
                AreaMark(x: .value("Time", points[i].time), y: .value("km/h", points[i].speed * 3.6))
                    .foregroundStyle(Color.accentColor.opacity(0.18))
                LineMark(x: .value("Time", points[i].time), y: .value("km/h", points[i].speed * 3.6))
                    .foregroundStyle(Color.accentColor)
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) {
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                }
            }
            .chartYAxisLabel("km/h")
            .frame(height: 180)
            .accessibilityLabel("Speed over time, up to \(TripText.speed(current.topSpeed))")
        }
    }
}

extension TripEvent.Kind {
    var title: String { self == .marked ? "Marked" : self == .hardBraking ? "Hard Braking" : "Hard Acceleration" }
    var symbol: String { self == .marked ? "mappin" : self == .hardBraking ? "arrow.down" : "arrow.up" }
}
