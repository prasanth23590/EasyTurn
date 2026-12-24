import Foundation
import Observation
import BccuKit
import DashLink

/// The rider's verdict on each dash icon. Survives relaunches, and every step is logged so an exported
/// log records exactly what was sent and what the rider saw.
@MainActor @Observable
final class DashCheck {
    enum Verdict: String, Codable, CaseIterable {
        case matches = "Matches", mirrored = "Mirrored", angle = "Wrong Angle"
        case other = "Different Icon", nothing = "Nothing Shown"
    }

    struct Group: Identifiable {
        let id: String
        let icons: [TurnIcon]
    }

    /// Ordered by what matters first on the road. Left-hand traffic (India) before right-hand.
    static let groups: [Group] = {
        func icons(_ codes: ClosedRange<UInt8>) -> [TurnIcon] { codes.compactMap(TurnIcon.init(rawValue:)) }
        return [
            Group(id: "Turns", icons: icons(2...13)),
            Group(id: "Roundabouts, Driving on the Left", icons: icons(42...57)),
            Group(id: "Highways", icons: icons(14...19)),
            Group(id: "Places and Transit", icons: icons(20...25)),
            Group(id: "Roundabouts, Driving on the Right", icons: icons(26...41)),
        ]
    }()
    static let icons = groups.flatMap(\.icons)
    static var total: Int { icons.count }

    private(set) var verdicts: [UInt8: Verdict]
    var index = 0
    @ObservationIgnored private let key = "iconCheck.verdicts"

    init() {
        let stored = UserDefaults.standard.data(forKey: key)
        verdicts = stored.flatMap { try? JSONDecoder().decode([UInt8: Verdict].self, from: $0) } ?? [:]
    }

    var done: Int { verdicts.count }
    var isComplete: Bool { done >= Self.total }
    var problems: Int { verdicts.values.filter { $0 != .matches }.count }
    var current: TurnIcon { Self.icons[min(index, Self.total - 1)] }
    var group: String { Self.groups.first { $0.icons.contains(current) }?.id ?? "" }

    func resume() { index = Self.icons.firstIndex { verdicts[$0.rawValue] == nil } ?? 0 }

    func show(on model: DashModel) {
        let icon = current
        model.note("CHECK \(icon.wireName) (code \(icon.rawValue)) -> sending")
        // May have been switched off in Dash Tools, which would look like a missing icon.
        if !model.mirror.guidanceOn { model.sendNavigationState(on: true) }
        model.send(icon: icon)
        // The road line names the icon, so photos of the dash identify themselves. The dash font is ASCII only.
        let name = IconAppearance(icon).title.replacingOccurrences(of: "\u{B0}", with: " deg")
        model.sendDashText(distance: "350 m", road: name, eta: "12:45", remaining: "12.3 km")
    }

    /// Records the verdict and moves on. Returns false when that was the last open icon.
    func record(_ verdict: Verdict, model: DashModel) -> Bool {
        verdicts[current.rawValue] = verdict
        model.note("CHECK \(current.wireName) (code \(current.rawValue)): \(verdict.rawValue)")
        save()
        let next = (1...Self.total).map { (index + $0) % Self.total }
            .first { verdicts[Self.icons[$0].rawValue] == nil }
        guard let next else { return false }
        index = next
        return true
    }

    func reset() { verdicts = [:]; index = 0; save() }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(verdicts), forKey: key) }

    #if DEBUG
    func loadDemo(_ count: Int) {
        verdicts = Dictionary(uniqueKeysWithValues: Self.icons.prefix(count).map { ($0.rawValue, Verdict.matches) })
        if count > 14 { verdicts[Self.icons[13].rawValue] = .mirrored; verdicts[Self.icons[3].rawValue] = .angle }
    }
    #endif
}
