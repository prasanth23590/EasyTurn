import SwiftUI
import MapKit
import Guidance
import DashLink

/// Search, then the route on a map, then Start.
struct PlannerView: View {
    @Environment(Navigator.self) private var navigator
    @State private var search = PlaceSearch()
    @State private var query = ""

    var body: some View {
        @Bindable var navigator = navigator
        NavigationStack {
            list
                .themedList()
                .navigationTitle("Where to?")
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Place or address")
                .onChange(of: query) { _, text in search.update(text, near: navigator.position) }
                .onSubmit(of: .search) {
                    // Coordinates or a link typed or pasted into the field.
                    if PlaceLink.parse(query) != nil { return navigator.open(query) }
                    navigator.plan {
                        guard let place = try await PlaceFinder.search(query, near: navigator.position).first
                        else { throw PlaceError.notFound(query) }
                        return place
                    }
                }
                .doneButton()
                .overlay { if navigator.busy { ProgressView().controlSize(.large) } }
                .navigationDestination(isPresented: Binding(
                    get: { navigator.destination != nil },
                    set: { if !$0 { navigator.clearDestination() } })) { RoutePreview() }
        }
        .sheet(item: $navigator.pinRequest) { PinPicker(request: $0) }
        .onAppear { navigator.beginPlanning() }
        .onDisappear { navigator.endPlanning() }
    }

    private var list: some View {
        List {
            if let problem = navigator.problem, navigator.destination == nil {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.caution)
            }
            if query.isEmpty {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("From Google Maps or Waze").font(.app(.headline))
                            Text("Tap Share on a place, then EasyTurn. Or copy its link and paste it here.")
                                .font(.app(.subheadline)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        PasteButton(payloadType: String.self) { texts in
                            Task { @MainActor in if let text = texts.first { navigator.open(text) } }
                        }
                        .labelStyle(.iconOnly).buttonBorderShape(.circle).tint(.brand)
                    }
                }
                if !navigator.recents.isEmpty {
                    Section("Recent") {
                        ForEach(navigator.recents) { place in
                            Button { navigator.plan(place) } label: { PlaceRow(symbol: "clock.arrow.circlepath", title: place.name, detail: place.detail) }
                        }
                    }
                }
            } else {
                ForEach(search.results, id: \.self) { result in
                    Button {
                        navigator.plan { try await search.place(for: result) }
                    } label: { PlaceRow(symbol: "mappin", title: result.title, detail: result.subtitle) }
                }
            }
            Section {
                Button { navigator.pinRequest = .init(name: nil, near: navigator.position) } label: {
                    PlaceRow(symbol: "map", title: "Choose on the Map", detail: "For places the search doesn\u{2019}t list")
                }
            }
        }
    }
}

/// Apple Maps does not know every place. The rider taps the spot instead.
private struct PinPicker: View {
    let request: Navigator.PinRequest
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var pin: GeoPoint?
    @State private var satellite = false

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(initialPosition: request.near.map {
                    .region(MKCoordinateRegion(center: .init($0), latitudinalMeters: request.exact ? 1500 : 12_000, longitudinalMeters: request.exact ? 1500 : 12_000))
                } ?? .userLocation(fallback: .automatic)) {
                    if let pin { Marker(request.name ?? "Here", coordinate: .init(pin)).tint(Color.brand) }
                    UserAnnotation()
                }
                .mapStyle(satellite ? .hybrid : .standard)
                .onTapGesture { spot in proxy.convert(spot, from: .local).map { pin = GeoPoint($0) } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 14) {
                    Text(request.name.map { "Apple Maps doesn\u{2019}t list \u{201C}\($0)\u{201D}. \(request.exact ? "Tap where it is." : "It\u{2019}s somewhere around here. Zoom in and tap it.")" } ?? "Tap the place on the map.")
                        .multilineTextAlignment(.center)
                    Button {
                        guard let pin else { return }
                        dismiss()
                        navigator.plan(pin: pin, name: request.name)
                    } label: { Text("Get Directions").bold().frame(maxWidth: .infinity) }
                    .primaryAction().disabled(pin == nil)
                }
                .padding(20).background(Color.canvas)
            }
            .navigationTitle("Choose on the Map").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Toggle(isOn: $satellite) { Label("Satellite", systemImage: "globe.asia.australia.fill") }
                }
            }
        }
    }
}

struct PlaceRow: View {
    let symbol: String, title: String, detail: String

    var body: some View {
        HStack(spacing: 14) {
            IconTile(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(.headline)).foregroundStyle(Color.primary)
                // `Color.secondary`, because the hierarchical style takes on a button's tint.
                if !detail.isEmpty { Text(detail).font(.app(.subheadline)).foregroundStyle(Color.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}

struct RoutePreview: View {
    @Environment(Navigator.self) private var navigator
    @Environment(DashModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    @State private var camera = MapCameraPosition.automatic

    var body: some View {
        Map(position: $camera) {
            ForEach(navigator.routes.indices, id: \.self) { i in
                if i != navigator.selected { line(i).stroke(Color.gray.opacity(0.7), lineWidth: 6) }
            }
            if navigator.routes.indices.contains(navigator.selected) {
                line(navigator.selected).stroke(Color.route(scheme), lineWidth: 8)
            }
            if let place = navigator.destination { Marker(place.name, coordinate: place.coordinate).tint(Color.brand) }
            UserAnnotation()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { panel }
        .navigationTitle(navigator.destination?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func line(_ i: Int) -> MapPolyline {
        MapPolyline(coordinates: navigator.routes[i].path.points.map { CLLocationCoordinate2D($0) })
    }

    private var panel: some View {
        VStack(spacing: 14) {
            if navigator.busy {
                HStack(spacing: 12) { ProgressView(); Text("Getting directions\u{2026}").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else if let problem = navigator.problem {
                Text(problem).multilineTextAlignment(.center)
                if navigator.locationDenied { settingsButton } else if let place = navigator.destination {
                    Button { navigator.plan(place) } label: { Text("Try Again").bold().frame(maxWidth: .infinity) }.secondaryAction()
                }
            } else {
                ForEach(navigator.routes.indices, id: \.self) { i in option(i) }
                if let gap = navigator.gapToPlace, gap > 100 {
                    Text("Apple Maps has no road to the exact spot. This route ends about \(TripText.distance(gap)) away.")
                        .font(.app(.footnote)).foregroundStyle(Color.caution).multilineTextAlignment(.center)
                }
                if navigator.approximateOnly {
                    Text("Turn on Precise Location for this app in Settings. Turns can\u{2019}t be followed without it.")
                        .font(.app(.footnote)).foregroundStyle(Color.caution).multilineTextAlignment(.center)
                    settingsButton
                } else {
                    Button { navigator.start() } label: { Text("Start").bold().frame(maxWidth: .infinity) }
                        .primaryAction().disabled(navigator.routes.isEmpty)
                    if !model.isAuthenticated {
                        Text("Directions appear on the dash once it connects.").font(.app(.footnote)).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(20)
        .background(Color.canvas)
    }

    private var settingsButton: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } label: { Text("Open Settings").bold().frame(maxWidth: .infinity) }.primaryAction()
    }

    private func option(_ i: Int) -> some View {
        let route = navigator.routes[i], chosen = i == navigator.selected
        return Button { withAnimation(.snappy) { navigator.selected = i } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(TripText.duration(route.expectedTime)).font(.app(.title3, .bold))
                    Text(route.name.isEmpty ? TripText.distance(route.path.length)
                                            : "\(TripText.distance(route.path.length)) via \(route.name)")
                        .font(.app(.subheadline)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(TripText.arrival(route.expectedTime)).foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(Color.primary)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

enum TripText {
    static var currency: String { Locale.current.currency?.identifier ?? "INR" }
    static func speed(_ metresPerSecond: Double) -> String { "\(Int((metresPerSecond * 3.6).rounded())) km/h" }
    static func duration(_ seconds: Double, zero: String) -> String { seconds < 1 ? zero : duration(seconds) }
    static func duration(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        return minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }
    static func distance(_ metres: Double) -> String { DashText.distance(metres) }
    static func arrival(_ seconds: Double) -> String {
        Date().addingTimeInterval(seconds).formatted(date: .omitted, time: .shortened)
    }
}
