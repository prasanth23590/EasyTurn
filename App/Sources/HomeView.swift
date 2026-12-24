import SwiftUI
import BccuKit
import DashLink

/// The bike, what its dash is showing, and where to go.
struct HomeView: View {
    @Environment(DashModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(TripTracker.self) private var tracker
    @Environment(LogbookStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 16) {
                        status
                        DashMirrorView(mirror: model.mirror, asleep: model.isAuthenticated ? nil : "moon.zzz")
                    }
                    if let notice { noticeCard(notice.0, notice.1) }
                    whereTo
                    trip
                    if let due = dueService { noticeRow(due) }
                    recents
                    if model.isPractice {
                        Button("Set Up a Real Dash") { model.endPractice(); navigator.sheet = .pairing }.font(.headline)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 24)
                .animation(.snappy, value: model.state)
                .animation(.snappy, value: model.issue)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(model.isPractice ? "Practice Dash" : model.knownBikeName ?? "Your Bike")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { navigator.sheet = .settings } label: { Label("Settings", systemImage: "gearshape") }
                }
            }
            .sensoryFeedback(.success, trigger: model.isAuthenticated) { _, now in now }
        }
    }

    private var status: some View {
        let (symbol, text, tint): (String, String, Color) = {
            if model.isPractice { return ("play.circle.fill", "Shows what a real dash would", .green) }
            if model.isAuthenticated { return ("checkmark.circle.fill", "Connected", .green) }
            switch model.bluetooth {
            case .poweredOff: return ("exclamationmark.circle.fill", "Bluetooth is off", .orange)
            case .unauthorized: return ("exclamationmark.circle.fill", "Bluetooth not allowed", .orange)
            default: break
            }
            switch model.state {
            case .discovering, .handshaking: return ("circle.dotted", "Connecting\u{2026}", .secondary)
            case .unsupported: return ("exclamationmark.circle.fill", "Not supported", .orange)
            default: return ("moon.fill", "Connects when the ignition is on", .secondary)
            }
        }()
        return Label { Text(text).foregroundStyle(.secondary) } icon: {
            Image(systemName: symbol).foregroundStyle(tint).contentTransition(.symbolEffect(.replace))
        }
        .font(.body.weight(.medium))
    }

    /// At most one notice: the dash prompt beats everything else.
    private var notice: (String, String)? {
        if model.awaitingAddDevice {
            return ("Confirm on the Dash",
                    "If the dash asks to add this device, accept with the handlebar buttons.")
        }
        switch model.bluetooth {
        case .poweredOff: return ("Turn On Bluetooth", "Your dash connects over Bluetooth. Turn it on in Control Center.")
        case .unauthorized: return ("Allow Bluetooth", "Turn on Bluetooth for this app in Settings.")
        default: return model.issue.map { ($0.title, $0.message) }
        }
    }

    private func noticeCard(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: model.awaitingAddDevice ? "hand.tap.fill" : "exclamationmark.triangle.fill")
                .font(.headline).foregroundStyle(Color.accentColor)
            Text(text).font(.subheadline)
            if model.bluetooth == .unauthorized {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .padding(.top, 6)
            }
        }
        .card()
    }

    private var whereTo: some View {
        Button { navigator.sheet = .planner } label: {
            Label("Where To?", systemImage: "magnifyingglass")
                .font(.title3.bold()).frame(maxWidth: .infinity)
        }
        .primaryAction()
    }

    /// Record without directions, and the running trip.
    @ViewBuilder private var trip: some View {
        if let t = tracker.recorder?.summary {
            VStack(alignment: .leading, spacing: 14) {
                Label("Recording Trip", systemImage: "record.circle").font(.headline).foregroundStyle(.red)
                Text("\(TripText.distance(t.distance)), \(TripText.duration(t.movingTime)) moving").font(.title3.bold()).monospacedDigit()
                Button { tracker.stop() } label: { Text("Finish Trip").bold().frame(maxWidth: .infinity) }.secondaryAction()
            }
            .card()
        } else if !model.isPractice {
            Button { tracker.start() } label: { Label("Record Trip", systemImage: "record.circle").bold().frame(maxWidth: .infinity) }
                .secondaryAction().disabled(tracker.locationDenied)
        }
    }

    private var dueService: String? {
        guard let km = store.garage.odometer else { return nil }
        return store.garage.reminders.first { $0.due(odometer: km, now: Date()).overdue }?.name
    }

    private func noticeRow(_ name: String) -> some View {
        Label("\(name) is due", systemImage: "wrench.and.screwdriver.fill").font(.headline).foregroundStyle(Color.accentColor).card()
    }

    @ViewBuilder private var recents: some View {
        if !navigator.recents.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text("Recent").font(.title3.bold())
                ForEach(navigator.recents.prefix(3)) { place in
                    Button {
                        navigator.sheet = .planner
                        navigator.plan(place)
                    } label: { PlaceRow(symbol: "clock", title: place.name, detail: place.detail) }
                    .buttonStyle(.plain) // the default tints the address
                }
            }
            .card()
        }
    }
}
