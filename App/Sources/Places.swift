import CoreLocation
import Guidance
import MapKit
import Observation

struct Place: Codable, Hashable, Identifiable {
    var name: String
    var detail: String
    var point: GeoPoint
    /// ISO country code, for the side of the road.
    var country: String?
    var id: GeoPoint { point }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(point) }
}

extension CLLocationCoordinate2D {
    init(_ p: GeoPoint) { self.init(latitude: p.latitude, longitude: p.longitude) }
}

extension GeoPoint {
    init(_ c: CLLocationCoordinate2D) { self.init(c.latitude, c.longitude) }
}

extension Place {
    init(_ item: MKMapItem) {
        let mark = item.placemark
        self.init(name: item.name ?? mark.name ?? "Pinned Place", detail: mark.title ?? "",
                  point: GeoPoint(mark.coordinate), country: mark.isoCountryCode)
    }
}

enum PlaceError: LocalizedError {
    case unreadable, notFound(String), offline, noRoute
    /// Apple Maps does not list it. The rider can point at it on a map.
    /// `exact`: `near` is the address, not just the district.
    case needsPin(name: String, near: GeoPoint?, exact: Bool)

    var errorDescription: String? {
        switch self {
        case .unreadable: return "That isn\u{2019}t a link to a place in Google Maps, Waze or Apple Maps."
        case .notFound(let name), .needsPin(let name, _, _): return "Couldn\u{2019}t find \u{201C}\(name)\u{201D}. Try choosing it on the map."
        case .noRoute: return "Apple Maps has no route to this place. Try a spot on the road nearby."
        case .offline: return "Couldn\u{2019}t open the link. Check your internet connection."
        }
    }
}

/// Turns searches and shared links into places.
enum PlaceFinder {
    static func search(_ query: String, near: GeoPoint?) async throws -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let near {
            request.region = MKCoordinateRegion(center: .init(near), latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        do { return try await MKLocalSearch(request: request).start().mapItems.map(Place.init) }
        catch let error as MKError where error.code == .placemarkNotFound { throw PlaceError.notFound(query) }
    }

    /// A spot on the map, with the name of what is there.
    static func place(at point: GeoPoint, name: String?) async -> Place {
        let marks = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: point.latitude, longitude: point.longitude))
        let mark = marks?.first
        let area = [mark?.name, mark?.subLocality, mark?.locality].compactMap { $0 }
        return Place(name: name ?? mark?.name ?? "Chosen Place", detail: area.joined(separator: ", "), point: point, country: mark?.isoCountryCode)
    }

    /// A name and an address, but no coordinates. `area` is within a few kilometres of the place.
    private static func lookUp(_ shared: SharedAddress, title: String?, area: GeoPoint?, near: GeoPoint?) async throws -> Place {
        let name = title ?? shared.name
        if let point = shared.point { return await place(at: point, name: name) }
        let center = await locate(shared, area: area)
        // A chain has many branches, so the name alone is not enough: it must also be where the address is.
        let reference = center ?? area, reach = center != nil ? 2500.0 : 8000
        for attempt in ["\(name), \(shared.address)", name] {
            let same = ((try? await search(attempt, near: reference ?? near)) ?? []).filter { PlaceName.matches(name, $0.name) }
            guard let reference else {
                if let first = same.first { return first }
                continue
            }
            if let best = same.min(by: { $0.point.distance(to: reference) < $1.point.distance(to: reference) }),
               best.point.distance(to: reference) < reach { return best }
        }
        throw PlaceError.needsPin(name: name, near: reference, exact: center != nil)
    }

    /// Where the address is, to a street or a building. nil if Apple knows only the town.
    private static func locate(_ shared: SharedAddress, area: GeoPoint?) async -> GeoPoint? {
        func fits(_ p: GeoPoint) -> Bool { area.map { $0.distance(to: p) < 12_000 } ?? true }
        for landmark in shared.landmarks {
            let found = (try? await search("\(landmark), \(shared.address)", near: area)) ?? []
            if let hit = found.first(where: { PlaceName.matches(landmark, $0.name) && fits($0.point) }) { return hit.point }
        }
        guard let mark = try? await CLGeocoder().geocodeAddressString(shared.address).first, let spot = mark.location else { return nil }
        let point = GeoPoint(spot.coordinate)
        let radius = (mark.region as? CLCircularRegion)?.radius ?? .infinity
        return radius < 2500 && fits(point) ? point : nil
    }

    /// Follows a short link to where it leads.
    static func follow(_ text: String) async throws -> PlaceLink {
        guard var link = PlaceLink.parse(text) else { throw PlaceError.unreadable }
        for _ in 0..<3 {
            guard case .follow(let url) = link else { break }
            guard let (_, response) = try? await URLSession.shared.data(from: url), let final = response.url
            else { throw PlaceError.offline }
            guard final != url, let next = PlaceLink.parse(final) else { throw PlaceError.unreadable }
            link = next
        }
        return link
    }

    static func resolve(_ text: String, near: GeoPoint?) async throws -> Place {
        switch try await follow(text) {
        case .place(let point, let name):
            return await self.place(at: point, name: name)
        case .search(let query, let area):
            return try await lookUp(SharedAddress(query, near: area ?? near), title: SharedAddress.title(in: text), area: area, near: near)
        case .follow:
            throw PlaceError.unreadable
        }
    }
}

/// Suggestions while typing.
@MainActor @Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ query: String, near: GeoPoint?) {
        if let near {
            completer.region = MKCoordinateRegion(center: .init(near), latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        if query.isEmpty { completer.cancel(); results = [] } else { completer.queryFragment = query }
    }

    func place(for completion: MKLocalSearchCompletion) async throws -> Place {
        let items: [MKMapItem]
        do { items = try await MKLocalSearch(request: .init(completion: completion)).start().mapItems }
        catch let error as MKError where error.code == .placemarkNotFound { throw PlaceError.notFound(completion.title) }
        guard let item = items.first else { throw PlaceError.notFound(completion.title) }
        return Place(item)
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { results = completer.results }
    }
    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
}

struct MapKitRouteProvider: RouteProvider {
    func routes(from: GeoPoint, to: GeoPoint) async throws -> [Route] {
        do { return try await exact(from: from, to: to) }
        catch PlaceError.noRoute {
            // Inside a compound or a park there may be no road Apple knows. Try just outside, and prefer what ends closest.
            for metres in [150.0, 400] {
                let found = await withTaskGroup(of: [Route].self) { group in
                    for heading in [0.0, 90, 180, 270] {
                        group.addTask { (try? await exact(from: from, to: to.moved(metres, heading: heading))) ?? [] }
                    }
                    return await group.reduce(into: [Route]()) { $0 += $1 }
                }
                func gap(_ r: Route) -> Double { r.path.point(at: r.path.length).distance(to: to) }
                if let best = found.min(by: { gap($0) < gap($1) }) { return [best] }
            }
            throw PlaceError.noRoute
        }
    }

    private func exact(from: GeoPoint, to: GeoPoint) async throws -> [Route] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: .init(from)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: .init(to)))
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        let response: MKDirections.Response
        do { response = try await MKDirections(request: request).calculate() }
        catch let error as MKError where error.code == .directionsNotFound || error.code == .placemarkNotFound { throw PlaceError.noRoute }
        return response.routes.map { route in
            Route(name: route.name,
                           legs: route.steps.map { ($0.instructions, $0.polyline.geoPoints) },
                           expectedTime: route.expectedTravelTime)
        }
    }
}

extension MKPolyline {
    var geoPoints: [GeoPoint] {
        var c = [CLLocationCoordinate2D](repeating: .init(), count: pointCount)
        getCoordinates(&c, range: NSRange(location: 0, length: pointCount))
        return c.map(GeoPoint.init)
    }
}
