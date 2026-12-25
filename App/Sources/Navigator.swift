import CoreLocation
import Guidance
import BccuKit
import DashLink
import Observation
import UIKit

/// Plans a trip, follows it with GPS, and keeps the dash up to date.
@MainActor @Observable
final class Navigator: NSObject {
    enum Sheet: String, Identifiable { case pairing, planner, settings; var id: String { rawValue } }
    enum Ride: Equatable { case none, riding, arrived }

    // Planning
    var sheet: Sheet?
    private(set) var destination: Place?
    private(set) var routes: [Route] = []
    var selected = 0
    private(set) var busy = false
    var problem: String?
    /// Ask the rider to point at the place on a map.
    struct PinRequest: Identifiable { let id = UUID(); var name: String?; var near: GeoPoint?; var exact = true }
    var pinRequest: PinRequest?
    private(set) var recents: [Place] = []
    /// For the handlebar shortcut. Chosen by the rider, so it does not expire like recent places.
    var favourite: Place? {
        didSet { UserDefaults.standard.set(favourite.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.favouriteKey) }
    }
    /// Called with the destination's name when directions start.
    @ObservationIgnored var onStart: ((String) -> Void)?

    // Riding
    private(set) var ride = Ride.none
    private(set) var guidance: TurnGuidance?
    /// The route being followed, for the map.
    private(set) var path: [GeoPoint] = []
    private(set) var rerouting = false
    /// The route starts behind the rider.
    private(set) var turnBack = false
    /// No usable position for a while, so distances and turns would be guesses.
    private(set) var signalLost = false
    /// Shared from another app during a ride. The rider decides.
    var pendingShare: String?
    private(set) var locationDenied = false
    private(set) var approximateOnly = false
    private(set) var position: GeoPoint?

    /// What the dash should show now. "" blanks a field.
    private struct Frame: Equatable {
        var icon: TurnIcon
        var distance = "", road = "", eta = "", remaining = ""
    }

    @ObservationIgnored private let dash: DashModel
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var engine: GuidanceEngine?
    @ObservationIgnored private var sent: Frame?
    @ObservationIgnored private var dashWasReady = false
    @ObservationIgnored private var planning: Task<Void, Never>?
    @ObservationIgnored private var reroute: Task<Void, Never>?
    @ObservationIgnored private var nextReroute = Date.distantPast
    @ObservationIgnored private var arrivedAt: Date?
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var fixes = 0
    @ObservationIgnored private var watch = RideWatch(start: 0)
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var needsResend = false
    @ObservationIgnored private var nextResend = Date.distantPast
    /// Direction of travel while last moving.
    @ObservationIgnored private var course: Double?
    @ObservationIgnored private(set) var leftHand = true
    @ObservationIgnored private var history: [Visit] = []

    private static let recentsKey = "places.recent", favouriteKey = "places.favourite"

    init(dash: DashModel) {
        self.dash = dash
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        if let data = UserDefaults.standard.data(forKey: Self.recentsKey) {
            history = ((try? JSONDecoder().decode([Visit].self, from: data)) ?? []).filter { $0.date.timeIntervalSinceNow > -30 * 86_400 }
        }
        saveHistory()
        favourite = UserDefaults.standard.data(forKey: Self.favouriteKey).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }

    // MARK: Recent places

    /// Apple allows map results to be kept only temporarily, so every entry expires.
    private struct Visit: Codable { var place: Place; var date: Date }

    func clearRecents() {
        history = []
        saveHistory()
    }

    #if DEBUG
    /// For pictures of the app. Not kept.
    func showSampleRecents() {
        recents = [Place(name: "Gateway of India", detail: "Colaba, Mumbai", point: GeoPoint(18.9220, 72.8347)), Place(name: "Marine Drive", detail: "Churchgate, Mumbai", point: GeoPoint(18.9432, 72.8231))]
    }
    #endif

    private func saveHistory() {
        recents = history.map(\.place)
        if history.isEmpty { UserDefaults.standard.removeObject(forKey: Self.recentsKey) }
        else { UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: Self.recentsKey) }
    }

    // MARK: Planning

    /// Search needs a rough position to rank nearby places. This is where iOS asks for location access.
    func beginPlanning() {
        locate()
    }

    func endPlanning() {
        guard ride == .none else { return } // closed by Start
        clearDestination()
        pinRequest = nil
        manager.stopUpdatingLocation()
    }

    func plan(_ place: Place) { plan { place } }
    func plan(pin: GeoPoint, name: String?) { plan { await PlaceFinder.place(at: pin, name: name) } }

    /// Metres between where the selected route ends and the place itself.
    var gapToPlace: Double? {
        guard let destination, routes.indices.contains(selected) else { return nil }
        let path = routes[selected].path
        return path.point(at: path.length).distance(to: destination.point)
    }

    /// A link from the share sheet, the clipboard or another app.
    func open(_ text: String) {
        if ride == .riding { pendingShare = text; return }
        stop() // still showing the last arrival
        sheet = .planner
        plan { [weak self] in
            await self?.waitForPosition(seconds: 3)
            return try await PlaceFinder.resolve(text, near: self?.position)
        }
    }

    func open(_ url: URL) {
        guard url.scheme == "easyturn",
              let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "text" })?.value
        else { return }
        open(text)
    }

    func plan(_ find: @escaping () async throws -> Place) {
        planning?.cancel()
        problem = nil
        routes = []
        selected = 0
        busy = true
        locate()
        planning = Task {
            do {
                let place = try await find()
                guard !Task.isCancelled else { return }
                destination = place
                await waitForPosition(seconds: 12)
                guard !Task.isCancelled else { return }
                if let position {
                    let found = try await MapKitRouteProvider().routes(from: position, to: place.point)
                    guard !Task.isCancelled else { return }
                    routes = found
                    dash.note("NAV planned \(found.count) route(s): " + found.map { "\(Int($0.path.length)) m, \($0.steps.count) steps" }.joined(separator: "; "))
                } else {
                    problem = locationDenied ? "Allow location access in Settings to get directions."
                                             : "Couldn\u{2019}t find where you are. Try again with a clear view of the sky."
                }
            } catch {
                if Task.isCancelled { return }
                if case PlaceError.needsPin(let name, let near, let exact) = error {
                    dash.note("NAV shared place is not in Apple Maps, asking for a pin (\(near == nil ? "area unknown" : exact ? "address found" : "district known"))")
                    busy = false
                    pinRequest = PinRequest(name: name, near: near ?? position, exact: exact || near == nil)
                    return
                }
                problem = (error as? PlaceError)?.errorDescription ?? "Couldn\u{2019}t get directions. Check your internet connection."
                dash.note("NAV planning failed: \(error.localizedDescription)")
            }
            busy = false
        }
    }

    func clearDestination() {
        planning?.cancel()
        destination = nil
        routes = []
        problem = nil
        busy = false
    }

    private func locate() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    private func waitForPosition(seconds: Double) async {
        let deadline = Date().addingTimeInterval(seconds)
        // The permission question may be on screen, so its time does not count.
        while position == nil, !locationDenied, !Task.isCancelled,
              Date() < deadline || manager.authorizationStatus == .notDetermined {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    // MARK: Riding

    func start() {
        guard routes.indices.contains(selected), let place = destination else { return }
        history = [Visit(place: place, date: Date())] + history.filter { $0.place != place }.prefix(7)
        saveHistory()
        ride = .riding
        sheet = nil
        arrivedAt = nil
        nextReroute = .distantPast
        course = nil
        sent = nil
        // Started on screen, so "While Using" is enough to continue with the phone locked.
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        background = CLBackgroundActivitySession()
        manager.startUpdatingLocation()
        dash.sendNavigationState(on: true)
        watch = RideWatch(start: now)
        signalLost = false
        startClock()
        follow(routes[selected], to: place)
        routes = []
        onStart?(place.name)
    }

    /// From the handlebar: no map, no questions. Replaces the current route. `say` puts a few words on the dash.
    func goNow(_ query: String, say: @escaping (String) -> Void) {
        goNow(say: say) { [weak self] in
            let here = self?.position
            let found = try await PlaceFinder.search(query, near: here)
            // Search ranks by relevance; here the nearest one is wanted.
            guard let here, let best = found.min(by: { $0.point.distance(to: here) < $1.point.distance(to: here) }) else { throw PlaceError.notFound(query) }
            return best
        }
    }
    func goNow(to place: Place, say: @escaping (String) -> Void) { goNow(say: say) { place } }

    private func goNow(say: @escaping (String) -> Void, find: @escaping () async throws -> Place) {
        planning?.cancel()
        planning = Task {
            say("Searching")
            manager.startUpdatingLocation()
            position = ride == .none ? nil : position
            await waitForPosition(seconds: 8)
            guard !Task.isCancelled else { return }
            guard let position else { say("Open the app"); return }
            do {
                let place = try await find()
                let found = try await MapKitRouteProvider().routes(from: position, to: place.point)
                guard !Task.isCancelled, let best = Route.best(of: found, course: course) else { return }
                let heading = course
                if ride != .none { stop() }
                destination = place
                routes = [best]
                selected = 0
                start()
                // start() forgets the direction of travel, which is known here.
                if let heading { course = heading; follow(best, to: place) }
                say(DashText.distance(best.path.length))
            } catch {
                guard !Task.isCancelled else { return }
                dash.note("NAV shortcut failed: \(error.localizedDescription)")
                say("No route")
            }
        }
    }

    func stop() {
        guard ride != .none else { return }
        dash.note("NAV ended (\(ride))")
        ride = .none
        clock?.cancel()
        clock = nil
        signalLost = false
        pendingShare = nil
        reroute?.cancel()
        reroute = nil
        rerouting = false
        engine = nil
        path = []
        guidance = nil
        destination = nil
        sent = nil
        if dash.isAuthenticated {
            dash.clearGuidance()
            dash.sendNavigationState(on: false)
        }
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        background?.invalidate()
        background = nil
    }

    private func follow(_ route: Route, to place: Place) {
        let left = TrafficSide.drivesOnLeft(country: place.country ?? Locale.current.region?.identifier)
        leftHand = left
        let engine = GuidanceEngine(route: route, drivesOnLeft: left, destination: place.name, course: course)
        self.engine = engine
        turnBack = engine.mustTurnBack
        if turnBack { dash.note("NAV this route starts behind the rider (heading \(Int(course ?? -1)))") }
        path = route.path.points
        rerouting = false
        dash.note("NAV route \(Int(route.path.length)) m, \(Int(route.expectedTime)) s, left-hand traffic: \(left)")
        for m in engine.maneuvers { dash.note("NAV   at \(Int(m.at)) m \(m.icon.wireName) \"\(m.road)\"") }
        // Show the first turn at once instead of waiting for the next fix.
        guidance = engine.guidance
        show(frame())
    }

    // MARK: Watching over the ride

    private var now: Double { Date().timeIntervalSinceReferenceDate }

    private func startClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    /// Everything that must happen even when no position arrives.
    private func tick() {
        guard ride != .none else { return }
        if let arrivedAt, ride == .arrived, Date().timeIntervalSince(arrivedAt) > 20 { return stop() }
        let left = destination.flatMap { place in position.map { $0.distance(to: place.point) } }
        if let end = watch.ended(at: now, left: left) {
            dash.note("NAV over: \(end.rawValue)")
            return stop()
        }
        let lost = ride == .riding && watch.signalLost(at: now)
        if lost != signalLost {
            signalLost = lost
            dash.note(lost ? "NAV no usable position for 10 s" : "NAV position is back")
        }
        if needsResend, Date() >= nextResend {
            needsResend = false
            nextResend = Date().addingTimeInterval(10)
            sent = nil
            dash.note("NAV sending everything again after a failed write")
        }
        show(frame())
    }

    /// Ignition on or off, as far as Bluetooth can tell.
    func bikeConnected(_ connected: Bool) {
        watch.bike(connected: connected, at: now)
        // A new connection starts with an empty dash, even if the last one ended a moment ago.
        if connected { sent = nil; needsResend = false }
        if ride != .none { show(frame()) }
    }

    func displayWriteFailed() { needsResend = true }

    private func ride(_ location: CLLocation) {
        watch.fix(accuracy: location.horizontalAccuracy, speed: location.speed >= 0 ? location.speed : nil, at: now)
        if signalLost, !watch.signalLost(at: now) {
            signalLost = false
            dash.note("NAV position is back")
        }
        guard ride == .riding, var engine else { return }
        if location.speed > 2.5, location.course >= 0 { course = location.course }
        let status = engine.update(Fix(
            point: GeoPoint(location.coordinate), accuracy: location.horizontalAccuracy,
            speed: location.speed >= 0 ? location.speed : nil,
            course: location.course >= 0 && location.courseAccuracy >= 0 ? location.course : nil,
            time: location.timestamp.timeIntervalSince1970))
        self.engine = engine
        if turnBack, !engine.mustTurnBack { dash.note("NAV turned around") }
        turnBack = engine.mustTurnBack

        fixes += 1
        if fixes % 10 == 0 {
            dash.note("NAV at \(Int(engine.progress)) m, \(Int(engine.deviation)) m off the line, accuracy \(Int(location.horizontalAccuracy)) m, \(Int(max(0, location.speed) * 3.6)) km/h, heading \(Int(location.course))")
        }
        switch status {
        case .following(let now):
            if let now { guidance = now }
            // Back on the old route before a new one arrived.
            if rerouting, engine.deviation < GuidanceEngine.offRouteDistance {
                reroute?.cancel()
                reroute = nil
                rerouting = false
                dash.note("NAV back on the route")
            }
        case .offRoute:
            requestReroute(from: GeoPoint(location.coordinate))
        case .arrived:
            dash.note("NAV arrived")
            ride = .arrived
            arrivedAt = Date()
            rerouting = false
            reroute?.cancel()
        }
        show(frame())
    }

    private func requestReroute(from here: GeoPoint) {
        rerouting = true
        guard reroute == nil, Date() >= nextReroute, let place = destination else { return }
        dash.note("NAV off route, asking for a new one")
        reroute = Task {
            // A cancelled task was already replaced or cleared by whoever cancelled it.
            defer { if !Task.isCancelled { reroute = nil } }
            do {
                let found = try await MapKitRouteProvider().routes(from: here, to: place.point)
                guard !Task.isCancelled, ride == .riding, let best = Route.best(of: found, course: course) else { return }
                nextReroute = Date().addingTimeInterval(10)
                follow(best, to: place)
            } catch {
                guard !Task.isCancelled else { return }
                // Usually no mobile data. The old route stays loaded, so riding back onto it still works.
                nextReroute = Date().addingTimeInterval(15)
                dash.note("NAV reroute failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Dash

    private func frame() -> Frame {
        if ride == .arrived {
            return Frame(icon: .end, road: DashText.road(destination?.name ?? "Arrived"))
        }
        if signalLost { return Frame(icon: .headTo, road: "No GPS signal") }
        guard let g = guidance else { return Frame(icon: .headTo, road: "Finding GPS") }
        let eta = DashText.arrival(in: g.remainingTime), left = DashText.distance(g.remainingDistance)
        // Ahead of "Rerouting": riding away from the route keeps asking for new ones, and the message must not flicker.
        if turnBack { return Frame(icon: leftHand ? .uturnRight : .uturnLeft, road: "Turn around when safe", eta: eta, remaining: left) }
        if rerouting { return Frame(icon: .headTo, road: "Rerouting", eta: eta, remaining: left) }
        return Frame(icon: g.icon, distance: DashText.distance(g.distance), road: g.road, eta: eta, remaining: left)
    }

    /// Sends only what changed; everything after the dash (re)connects, for example at the next ignition.
    private func show(_ new: Frame) {
        let ready = dash.isAuthenticated
        if ready, !dashWasReady { sent = nil }
        dashWasReady = ready
        guard new != sent else { return }
        let old = sent
        dash.note("NAV show \(new.icon.wireName) | \(new.distance) | \(new.road) | \(new.eta) | \(new.remaining)\(ready ? "" : "  (dash not connected)")")
        sent = new
        guard ready else { return }
        if old?.icon != new.icon { dash.send(icon: new.icon) }
        func changed(_ field: KeyPath<Frame, String>) -> String? {
            old?[keyPath: field] == new[keyPath: field] ? nil : new[keyPath: field]
        }
        dash.sendDashText(distance: changed(\.distance), road: changed(\.road), eta: changed(\.eta), remaining: changed(\.remaining))
    }
}

extension Navigator: CLLocationManagerDelegate {
    // The manager was created on the main thread, so its callbacks arrive there.
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            for location in locations where location.timestamp.timeIntervalSinceNow > -10 && location.horizontalAccuracy >= 0 {
                if location.horizontalAccuracy < 200 { position = GeoPoint(location.coordinate) }
                ride(location)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { dash.note("NAV location error: \(error.localizedDescription)") }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            locationDenied = [.denied, .restricted].contains(manager.authorizationStatus)
            approximateOnly = manager.accuracyAuthorization == .reducedAccuracy && !locationDenied
        }
    }
}
