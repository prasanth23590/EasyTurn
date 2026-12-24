import DashLink
import Foundation
import Guidance
import Logbook
import Observation
import UIKit

/// Trips and bike records, as files in Application Support. Nothing leaves the iPhone unless the rider shares it.
@MainActor @Observable
final class LogbookStore {
    struct Detail: Codable, Sendable { var track: [TrackPoint]; var events: [TripEvent] }

    private(set) var trips: [TripSummary] = []
    var garage = Garage() { didSet { if garage != oldValue, !locked { garageFile.save(garage) } } }
    /// Something could not be read. Shown once.
    var problem: String?

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let tripsFile: RecordFile<[TripSummary]>
    @ObservationIgnored private let garageFile: RecordFile<Garage>
    /// The files exist but iOS does not open them yet (before the first unlock after a restart). Nothing may be written until then.
    @ObservationIgnored private var locked = false

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Logbook")) {
        self.folder = folder
        tripsFile = RecordFile(folder: folder, name: "trips.json")
        garageFile = RecordFile(folder: folder, name: "garage.json")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
        if locked {
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: UIApplication.protectedDataDidBecomeAvailableNotification).map({ _ in () }) {
                    guard let self, self.locked else { return }
                    self.load()
                }
            }
        }
    }

    private func load() {
        let saved = tripsFile.load(), bike = garageFile.load()
        locked = saved.outcome == .locked || bike.outcome == .locked
        guard !locked else { return DashLog.shared.log("UI", "LOGBOOK locked until the iPhone is unlocked") }
        trips = saved.value ?? []
        if let value = bike.value { garage = value }
        let outcomes = [saved.outcome, bike.outcome]
        if outcomes.contains(.damaged) {
            problem = "Some of your trips or bike records are damaged and couldn\u{2019}t be opened. The damaged file is kept on this iPhone."
        } else if outcomes.contains(.restored) {
            problem = "A file with your trips or bike records was damaged. An earlier copy is in use, so the latest changes may be missing."
        }
        if problem != nil { DashLog.shared.log("UI", "LOGBOOK trips \(saved.outcome), garage \(bike.outcome)") }
        // The app was closed during a trip: keep what was recorded.
        if let open = read(TripRecorder.self, "current.json") { finish(open) }
    }

    func checkpoint(_ recorder: TripRecorder) {
        let url = folder.appending(path: "current.json")
        Task.detached(priority: .utility) { RecordWriting.save(recorder, to: url) }
    }

    /// Returns the trip, or nil if it was too short to keep.
    @discardableResult
    func finish(_ recorder: TripRecorder) -> TripSummary? {
        defer { try? FileManager.default.removeItem(at: folder.appending(path: "current.json")) }
        guard !recorder.isEmpty else { return nil }
        let trip = recorder.summary
        guard !trips.contains(where: { $0.id == trip.id }) else { return nil }
        write(Detail(track: recorder.track, events: recorder.events), "\(trip.id).json")
        trips.insert(trip, at: 0)
        tripsFile.save(trips)
        garage.addRide(metres: trip.distance)
        return trip
    }

    /// A long ride has thousands of points, so reading and exporting run off the main thread.
    func detail(_ trip: TripSummary) async -> Detail? {
        let source = folder.appending(path: "\(trip.id).json")
        return await Task.detached(priority: .userInitiated) {
            (try? Data(contentsOf: source)).flatMap { try? JSONDecoder().decode(Detail.self, from: $0) }
        }.value
    }

    func gpx(_ trip: TripSummary, _ detail: Detail) async -> URL? {
        let title = trip.title
        let target = URL.temporaryDirectory.appending(path: "Trip \(trip.start.formatted(.iso8601.year().month().day())).gpx")
        return await Task.detached(priority: .utility) {
            let text = GPX.document(name: title, track: detail.track, events: detail.events)
            return (try? text.write(to: target, atomically: true, encoding: .utf8)) == nil ? nil : target
        }.value
    }

    func rename(_ trip: TripSummary, to name: String) {
        guard let i = trips.firstIndex(where: { $0.id == trip.id }) else { return }
        trips[i].name = name
        tripsFile.save(trips)
    }

    func delete(_ trip: TripSummary) {
        trips.removeAll { $0.id == trip.id }
        tripsFile.save(trips)
        tripsFile.forgetCopies()
        try? FileManager.default.removeItem(at: folder.appending(path: "\(trip.id).json"))
    }

    func deleteTrips() { trips.forEach(delete) }

    func eraseAll() {
        trips = []
        garage = Garage()
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        (try? Data(contentsOf: folder.appending(path: name))).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    private func write<T: Encodable>(_ value: T, _ name: String) { RecordWriting.save(value, to: folder.appending(path: name)) }
}
