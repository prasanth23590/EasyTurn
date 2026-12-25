import SwiftUI
import BccuKit
import DashLink
import Logbook

/// Where to go, the bike, and places to go again.
struct HomeView: View {
    let openGarage: () -> Void
    @Environment(DashModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(TripTracker.self) private var tracker
    @Environment(LogbookStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                whereTo
                if let notice { noticeCard(notice.0, notice.1) }
                bike
                trip
                recents
                if model.isPractice {
                    Button("Set Up a Real Dash") { model.endPractice(); navigator.sheet = .pairing }.font(.app(.headline)).frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 28)
            .animation(.snappy, value: model.state)
            .animation(.snappy, value: model.issue)
        }
        .background(Color.canvas)
        .sensoryFeedback(.success, trigger: model.isAuthenticated) { _, now in now }
    }

    private var whereTo: some View {
        HStack(spacing: 8) {
            Button { navigator.sheet = .planner } label: {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .semibold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Where to?").font(.app(.headline, .bold))
                        Text("Search, or paste a map link").font(.app(.footnote)).foregroundStyle(Color.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.ink)
                .padding(.leading, 20).frame(minHeight: 64).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Where to?")
            // The system's own button: it may read the clipboard without asking each time.
            PasteButton(payloadType: String.self) { texts in
                Task { @MainActor in if let text = texts.first { navigator.open(text) } }
            }
            .labelStyle(.iconOnly).buttonBorderShape(.circle).tint(.brand)
            .padding(.trailing, 12)
        }
        .raised(.capsule)
    }

    private var status: StatusChip {
        if model.isPractice { return StatusChip(text: "Shows what a real dash would", dot: .good) }
        if model.isAuthenticated { return StatusChip(text: "Connected", dot: .good) }
        switch model.bluetooth {
        case .poweredOff: return StatusChip(text: "Bluetooth is off", dot: .caution)
        case .unauthorized: return StatusChip(text: "Bluetooth not allowed", dot: .caution)
        default: break
        }
        switch model.state {
        case .discovering, .handshaking: return StatusChip(text: "Connecting\u{2026}", dot: .caution)
        case .unsupported: return StatusChip(text: "Not supported", dot: .caution)
        default: return StatusChip(text: "Connects when the ignition is on", dot: .gray)
        }
    }

    private var settings: some View {
        Button { navigator.sheet = .settings } label: {
            Image(systemName: "gearshape").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.ink)
                .frame(width: 44, height: 44).raised(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel("Settings")
    }

    private var bike: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let picture = store.garage.model?.picture, !model.isPractice {
                BikePicture(name: picture)
                    .overlay(alignment: .top) { HStack(alignment: .top) { status; Spacer(minLength: 8); settings }.padding(12) }
            } else {
                HStack { status; Spacer(minLength: 8); settings }
                DashMirrorView(mirror: model.mirror, asleep: model.isAuthenticated ? nil : "moon.zzz")
            }
            Button(action: openGarage) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.app(.title2, .bold)).foregroundStyle(Color.ink)
                        if let detail { Text(detail.text).font(.app(.subheadline)).foregroundStyle(detail.caution ? Color.caution : Color.secondary) }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var title: String {
        if model.isPractice { return "Practice Dash" }
        if let bike = store.garage.model, bike != .other { return bike.rawValue }
        return model.knownBikeName ?? "Your Bike"
    }

    /// The odometer and whichever reminder comes first.
    private var detail: (text: String, caution: Bool)? {
        guard !model.isPractice, let km = store.garage.odometer else { return nil }
        let next = store.garage.reminders.max { $0.progress(odometer: km, now: Date()) < $1.progress(odometer: km, now: Date()) }
        let due = next?.due(odometer: km, now: Date())
        let parts = ["\(Int(km).formatted()) km", next.flatMap { r in due.map { $0.overdue ? "\(r.name) is due" : "\(r.name) \($0.text)" } }].compactMap { $0 }
        return (parts.joined(separator: " \u{00B7} "), due?.overdue == true)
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
        HStack(alignment: .top, spacing: 14) {
            IconTile(symbol: model.awaitingAddDevice ? "hand.tap.fill" : "exclamationmark.triangle.fill", caution: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.app(.headline))
                Text(text).font(.app(.subheadline)).foregroundStyle(.secondary)
                if model.bluetooth == .unauthorized {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .font(.app(.headline)).padding(.top, 6)
                }
            }
        }
        .card()
    }

    /// Record without directions, and the running trip.
    @ViewBuilder private var trip: some View {
        if let t = tracker.recorder?.summary {
            VStack(alignment: .leading, spacing: 14) {
                Label("Recording", systemImage: "record.circle").font(.app(.headline)).foregroundStyle(.red)
                Text("\(TripText.distance(t.distance)), \(TripText.duration(t.movingTime)) moving").font(.app(.title3, .bold)).monospacedDigit()
                Button { tracker.stop() } label: { Text("Finish Ride").frame(maxWidth: .infinity) }.secondaryAction()
            }
            .card()
        } else if !model.isPractice {
            Button { tracker.start() } label: { Label("Record a Ride", systemImage: "record.circle").frame(maxWidth: .infinity) }
                .secondaryAction().disabled(tracker.locationDenied)
        }
    }

    @ViewBuilder private var recents: some View {
        if !navigator.recents.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Go Again").font(.app(.title3, .bold)).accessibilityAddTraits(.isHeader)
                ForEach(navigator.recents.prefix(3)) { place in
                    Button {
                        navigator.sheet = .planner
                        navigator.plan(place)
                    } label: {
                        HStack(spacing: 14) {
                            MapThumb(id: "\(place.point.latitude),\(place.point.longitude)") { [place.point] }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name).font(.app(.headline)).foregroundStyle(Color.ink).lineLimit(2)
                                if !place.detail.isEmpty { Text(place.detail).font(.app(.subheadline)).foregroundStyle(Color.secondary).lineLimit(1) }
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 6)
        }
    }
}

/// The rider's bike on its backdrop, which comes in a light and a dark version.
struct BikePicture: View {
    let name: String
    var body: some View {
        Color.clear.aspectRatio(1.3, contentMode: .fit)
            .overlay { Image("Bikes/\(name)").resizable().scaledToFill() }
            .clipShape(.rect(cornerRadius: 26, style: .continuous))
            .accessibilityElement().accessibilityLabel("Illustration of your bike").accessibilityAddTraits(.isImage)
    }
}
