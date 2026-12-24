import CoreLocation
import CoreMotion
import DashLink
import Guidance
import Logbook
import Observation

/// Records a trip while riding, with or without directions, and remembers where the bike was left.
@MainActor @Observable
final class TripTracker: NSObject {
    static let recordKey = "trips.record", parkingKey = "parking.save"

    private(set) var recorder: TripRecorder?
    private(set) var locationDenied = false
    var isRecording: Bool { recorder != nil }

    @ObservationIgnored private let dash: DashModel
    @ObservationIgnored private let store: LogbookStore
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var lastFix: CLLocation?
    @ObservationIgnored private var lastCheckpoint = Date.distantPast
    /// The trip as it was when the bike was switched off, so the walk away from it is not part of the ride.
    @ObservationIgnored private var atSwitchOff: (recorder: TripRecorder, date: Date)?
    @ObservationIgnored private var shakes: [Double] = []
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var wantsParkingFix = false
    /// The last position good enough to walk back to.
    @ObservationIgnored private var lastGoodFix: CLLocation?

    init(dash: DashModel, store: LogbookStore) {
        self.dash = dash
        self.store = store
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    /// Starting needs the app on screen (or directions already running), because access is "While Using".
    func start(name: String = "") {
        guard recorder == nil, !dash.isPractice else { return }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        recorder = TripRecorder(start: Date(), name: name)
        atSwitchOff = nil
        lastCheckpoint = Date()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        background = CLBackgroundActivitySession()
        manager.startUpdatingLocation()
        watchShaking()
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                self?.finishIfOver()
            }
        }
        dash.note("TRIP recording started")
    }

    func startIfWanted(name: String) {
        if UserDefaults.standard.bool(forKey: Self.recordKey) { start(name: name) }
    }

    @discardableResult
    func stop() -> TripSummary? {
        guard let recorder else { return nil }
        self.recorder = nil
        clock?.cancel()
        clock = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        motion.stopDeviceMotionUpdates()
        background?.invalidate()
        background = nil
        let trip = store.finish(atSwitchOff?.recorder ?? recorder)
        atSwitchOff = nil
        dash.note(trip.map { "TRIP saved: \(Int($0.distance)) m, \(Int($0.movingTime)) s moving" } ?? "TRIP too short, not kept")
        return trip
    }

    func mark() { recorder?.mark(at: Date()) }

    /// From the dash: ignition on or off, as far as Bluetooth can tell.
    func bikeConnected(_ connected: Bool) {
        if connected {
            atSwitchOff = nil
            wantsParkingFix = false
            store.garage.parked = nil
            return
        }
        if let recorder { atSwitchOff = (recorder, Date()) }
        guard UserDefaults.standard.bool(forKey: Self.parkingKey) else { return }
        if let fix = lastFix, fix.timestamp.timeIntervalSinceNow > -20 {
            park(at: fix)
        } else if [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) {
            // Works only while the app is open; in the background iOS does not answer.
            wantsParkingFix = true
            manager.requestLocation()
        }
    }

    private func park(at fix: CLLocation) {
        wantsParkingFix = false
        // Underground, the entrance is a better answer than a guess 100 m wide.
        var spot = fix, lastSeen = false
        if fix.horizontalAccuracy < 0 || fix.horizontalAccuracy > 30, let good = lastGoodFix, good.timestamp.timeIntervalSinceNow > -300 {
            spot = good
            lastSeen = true
        }
        store.garage.parked = ParkedSpot(point: GeoPoint(spot.coordinate), date: Date(), lastSeen: lastSeen)
        dash.note("PARKED spot saved, accuracy \(Int(spot.horizontalAccuracy)) m\(lastSeen ? ", from before the signal was lost" : "")")
    }

    private func add(_ location: CLLocation) {
        lastFix = location
        if location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 20 { lastGoodFix = location }
        if wantsParkingFix, location.timestamp.timeIntervalSinceNow > -20 { park(at: location) }
        guard recorder != nil else { return }
        recorder?.add(.init(time: location.timestamp, point: GeoPoint(location.coordinate), accuracy: location.horizontalAccuracy,
                            altitude: location.altitude, speed: location.speed >= 0 ? location.speed : nil))
        if let recorder, Date().timeIntervalSince(lastCheckpoint) > 60 {
            lastCheckpoint = Date()
            store.checkpoint(recorder)
        }
    }

    /// Also runs without location updates: underground there may be none, and the trip would never end.
    private func finishIfOver() {
        guard recorder != nil else { return }
        // A fuel stop or a coffee is part of the trip; ten minutes without the bike is not.
        let off = atSwitchOff.map { Date().timeIntervalSince($0.date) > 600 } ?? false
        if off || (recorder?.standing(at: Date()) ?? 0) > 1800 { stop() }
    }

    /// Up-and-down shaking, whichever way the phone lies.
    private func watchShaking() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 25
        shakes = []
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let a = data.userAcceleration, g = data.gravity
            let vertical = (a.x * g.x + a.y * g.y + a.z * g.z) * 9.81
            MainActor.assumeIsolated { self?.shake(vertical) }
        }
    }

    private func shake(_ value: Double) {
        shakes.append(value * value)
        guard shakes.count >= 50 else { return }
        recorder?.addShake(rms: (shakes.reduce(0, +) / Double(shakes.count)).squareRoot(), seconds: 2)
        shakes.removeAll(keepingCapacity: true)
    }
}

extension TripTracker: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { locations.forEach(add) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { locationDenied = [.denied, .restricted].contains(manager.authorizationStatus) }
    }
}
