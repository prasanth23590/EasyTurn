import BccuKit
import DashLink
import Logbook
import SwiftUI

/// What pressing a handlebar button does in the dash's Remote Control Mode. Everything is off until the rider chooses.
@MainActor
final class HandlebarActions {
    enum Action: String, CaseIterable, Identifiable {
        case none, fuel, favourite, mark, summary, end
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: return "Nothing"
            case .fuel: return "Go to Nearest Fuel"
            case .favourite: return "Go to Favourite Place"
            case .mark: return "Mark This Spot"
            case .summary: return "Show Ride on Dash"
            case .end: return "End Directions"
            }
        }
    }

    static func key(_ button: HandlebarButton) -> String { "handlebar.\(button.rawValue)" }

    private let dash: DashModel, navigator: Navigator, tracker: TripTracker

    init(dash: DashModel, navigator: Navigator, tracker: TripTracker) {
        self.dash = dash; self.navigator = navigator; self.tracker = tracker
    }

    func pressed(_ button: HandlebarButton) {
        let action = UserDefaults.standard.string(forKey: Self.key(button)).flatMap(Action.init(rawValue:)) ?? .none
        dash.note("HANDLEBAR \(button) -> \(action.rawValue)")
        run(action)
    }

    func run(_ action: Action) {
        switch action {
        case .none: break
        case .fuel: navigator.goNow("fuel station") { [weak self] in self?.say($0) }
        case .favourite:
            if let place = navigator.favourite { navigator.goNow(to: place) { [weak self] in self?.say($0) } } else { say("No favourite") }
        case .mark:
            if tracker.isRecording { tracker.mark(); say("Spot marked") } else { say("Not recording") }
        case .summary:
            if let t = tracker.recorder?.summary {
                say("\(Int(t.distance / 1000)) km \(TripText.duration(t.movingTime))")
            } else { say("Not recording") }
        case .end: navigator.stop()
        }
    }

    /// The dash banner shows about 13 characters.
    private func say(_ text: String) { dash.sendNotification(text: String(text.prefix(16)), icon: .information) }
}

struct HandlebarSettings: View {
    @Environment(Navigator.self) private var navigator
    @Environment(DashModel.self) private var model

    var body: some View {
        List {
            Section {
                LabeledContent("Remote Control Mode", value: model.isRemoteOn ? "On" : "Off")
            } footer: {
                Text("With no menu open on the dash, hold Back for about 3 seconds. The dash shows \u{201C}RCM Active\u{201D}, and its buttons then work in this app instead of on the dash. Hold Back again to leave.")
            }
            Section {
                ActionPicker(button: .up, title: "Up")
                ActionPicker(button: .down, title: "Down")
                ActionPicker(button: .set, title: "Set")
                ActionPicker(button: .back, title: "Back")
            } footer: {
                Text("A short press is enough. Choose what each button does before you ride.")
            }
            Section {
                LabeledContent("Favourite Place", value: navigator.favourite?.name ?? "Not Set")
                if !navigator.recents.isEmpty {
                    Menu("Choose from Recent Places") {
                        ForEach(navigator.recents) { place in Button(place.name) { navigator.favourite = place } }
                    }
                }
                if navigator.favourite != nil { Button("Remove Favourite", role: .destructive) { navigator.favourite = nil } }
            } footer: {
                Text("From the handlebar, directions can start only while you are already recording a trip or following a route. iOS does not let a locked phone start using location.")
            }
        }
        .themedList()
        .navigationTitle("Handlebar Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private struct ActionPicker: View {
        let title: String
        @AppStorage private var action: HandlebarActions.Action

        init(button: HandlebarButton, title: String) {
            self.title = title
            _action = AppStorage(wrappedValue: .none, HandlebarActions.key(button))
        }
        var body: some View {
            Picker(title, selection: $action) { ForEach(HandlebarActions.Action.allCases) { Text($0.title).tag($0) } }
        }
    }
}
