import Charts
import Guidance
import Logbook
import MapKit
import SwiftUI

struct TripsView: View {
    @Environment(LogbookStore.self) private var store
    @Environment(TripTracker.self) private var tracker
    @AppStorage(TripTracker.recordKey) private var record = false

    var body: some View {
        NavigationStack {
            Group {
                if store.trips.isEmpty { empty } else { list }
            }
            .navigationTitle("Trips")
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No Trips Yet", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        } description: {
            Text(record ? "Your next ride with directions is recorded by itself. You can also tap Record Trip on the Ride tab."
                        : "Keep the route, distance, time and speed of your rides. They stay on this iPhone.")
        } actions: {
            if !record { Button("Record My Rides") { record = true }.primaryAction() }
        }
    }

    private var list: some View {
        let months = Dictionary(grouping: store.trips) { Calendar.current.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }
        return List {
            ForEach(months.keys.sorted(by: >), id: \.self) { month in
                let trips = months[month] ?? []
                Section {
                    ForEach(trips) { trip in
                        NavigationLink { TripDetailView(trip: trip) } label: { row(trip) }
                    }
                    .onDelete { offsets in offsets.map { trips[$0] }.forEach(store.delete) }
                } header: {
                    HStack {
                        Text(month, format: .dateTime.month(.wide).year())
                        Spacer()
                        Text(TripText.distance(trips.reduce(0) { $0 + $1.distance }))
                    }
                }
            }
        }
    }

    private func row(_ trip: TripSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(trip.title).font(.headline).lineLimit(1)
            Text("\(trip.start.formatted(date: .abbreviated, time: .shortened)), \(TripText.distance(trip.distance)), \(TripText.duration(trip.movingTime))")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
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
    @State private var detail: LogbookStore.Detail?
    @State private var loading = true
    @State private var file: URL?
    @State private var renaming = false
    @State private var confirmDelete = false
    @State private var name = ""

    private var current: TripSummary { store.trips.first { $0.id == trip.id } ?? trip }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let detail {
                    map(detail)
                    numbers
                    if detail.track.count > 10 { speed(detail) }
                } else {
                    Group {
                        if loading { ProgressView() } else {
                            Label("The route of this trip can\u{2019}t be read.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                    numbers
                }
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(current.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                if let file { ShareLink("Share as GPX", item: file) }
                Button("Rename", systemImage: "pencil") { name = current.name; renaming = true }
                Button("Delete Trip", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: { Label("More", systemImage: "ellipsis.circle") }
        }
        .alert("Rename Trip", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Save") { store.rename(trip, to: name.trimmingCharacters(in: .whitespaces)) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this trip?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Trip", role: .destructive) { store.delete(trip); dismiss() }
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
            MapPolyline(coordinates: detail.track.map { CLLocationCoordinate2D($0.point) }).stroke(Color.dashInk, lineWidth: 5)
            if let a = detail.track.first { Marker("Start", systemImage: "flag.fill", coordinate: .init(a.point)).tint(.green) }
            if let b = detail.track.last { Marker("End", systemImage: "flag.checkered", coordinate: .init(b.point)).tint(Color.buttonFill) }
            ForEach(detail.events.indices, id: \.self) { i in
                let event = detail.events[i]
                Marker(event.kind.title, systemImage: event.kind.symbol, coordinate: .init(event.point)).tint(event.kind == .marked ? .blue : .red)
            }
        }
        .frame(height: 300)
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
    }

    private var numbers: some View {
        let t = current
        return VStack(alignment: .leading, spacing: 16) {
            Text(t.start.formatted(date: .complete, time: .shortened)).font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 16) {
                figure("Distance", TripText.distance(t.distance))
                figure("Moving", TripText.duration(t.movingTime))
                figure("Average", TripText.speed(t.averageSpeed))
                figure("Top Speed", TripText.speed(t.topSpeed))
                figure("Climb", "\(Int(t.climb)) m")
                figure("Stops Over 1 min", "\(t.stops)")
                figure("Hard Braking", "\(t.hardBraking)")
                figure("Hard Acceleration", "\(t.hardAcceleration)")
                if let rough = t.roughTime { figure("Rough Road", TripText.duration(rough, zero: "None")) }
            }
            Text("Measured by your iPhone, not the bike. In a pocket, hard braking and rough road are estimates.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .card()
    }

    private func figure(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func speed(_ detail: LogbookStore.Detail) -> some View {
        let step = max(1, detail.track.count / 300)
        let points = stride(from: 0, to: detail.track.count, by: step).map { detail.track[$0] }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Speed").font(.title3.bold())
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
        .card()
    }
}

extension TripEvent.Kind {
    var title: String { self == .marked ? "Marked" : self == .hardBraking ? "Hard Braking" : "Hard Acceleration" }
    var symbol: String { self == .marked ? "mappin" : self == .hardBraking ? "arrow.down" : "arrow.up" }
}
