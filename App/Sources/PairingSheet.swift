import SwiftUI
import DashLink

/// Pairing as one card that changes with the connection: search, choose, confirm on the dash, done.
struct PairingSheet: View {
    @Environment(DashModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// Set once the rider picks a bike, so the list does not come back while connecting.
    @State var chosen: String?
    @State private var slow = false

    private enum Step: Equatable { case bluetooth, searching, choose, connecting, confirm, issue(DashIssue), done }

    private var step: Step {
        if model.isAuthenticated { return .done }
        if [.poweredOff, .unauthorized, .unsupported].contains(model.bluetooth) { return .bluetooth }
        if chosen == nil { return model.discovered.isEmpty ? .searching : .choose }
        if let issue = model.issue { return .issue(issue) }
        return model.awaitingAddDevice ? .confirm : .connecting
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24).padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .animation(.snappy, value: step)
            .safeAreaInset(edge: .bottom) { action.padding(.horizontal, 24).padding(.bottom, 8) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step != .done { Button("Cancel") { cancel() } }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(36)
        .presentationBackground(Color.canvas)
        .interactiveDismissDisabled(chosen != nil && step != .done)
        .sensoryFeedback(.success, trigger: model.isAuthenticated) { _, now in now }
        .sensoryFeedback(.warning, trigger: model.awaitingAddDevice) { _, now in now }
        .onAppear {
            #if DEBUG
            if Demo.current != nil { return }
            #endif
            model.startScan()
        }
        .onDisappear { model.stopScan() }
        .task {
            try? await Task.sleep(for: .seconds(12))
            slow = true
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .bluetooth:
            page("antenna.radiowaves.left.and.right.slash",
                 model.bluetooth == .unauthorized ? "Allow Bluetooth"
                     : model.bluetooth == .unsupported ? "Bluetooth Unavailable" : "Bluetooth Is Off",
                 model.bluetooth == .unauthorized
                     ? "The dash connects over Bluetooth. Turn it on for this app in Settings."
                     : model.bluetooth == .unsupported ? "This device doesn\u{2019}t support Bluetooth LE."
                     : "Turn it on in Control Center to find your dash.")
        case .searching:
            page("dot.radiowaves.left.and.right", "Looking for Your Bike",
                 slow ? "Still looking. Close KTM\u{2019}s KTMconnect app and turn off Bluetooth on other phones paired with the bike."
                      : "Switch the ignition on and stay close to the dash.", active: true)
        case .choose:
            VStack(spacing: 20) {
                heading("Choose Your Bike", "Tap the one shown on your dash.")
                VStack(spacing: 10) {
                    ForEach(model.discovered) { bike in
                        Button {
                            chosen = bike.name
                            model.connect(bike)
                        } label: {
                            HStack(spacing: 14) {
                                IconTile(symbol: "speedometer")
                                Text(bike.name).font(.app(.headline)).foregroundStyle(Color.primary)
                                Spacer()
                                Image(systemName: "wifi", variableValue: Double(bike.rssi + 95) / 45)
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel(bike.rssi > -70 ? "Close by" : "Further away")
                            }
                            .padding(.horizontal, 18).frame(minHeight: 66)
                            .background(Color.backdrop, in: .rect(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        case .connecting:
            page("dot.radiowaves.left.and.right", "Connecting to \(chosen ?? "Your Bike")",
                 slow ? "This takes a moment. Keep the ignition on." : "Keep the ignition on.", active: true)
        case .confirm:
            page("hand.tap", "Confirm on the Dash",
                 "When the dash asks to add this device, accept with the handlebar buttons. You only do this once.",
                 active: true)
        case .issue(let issue):
            page("exclamationmark.triangle", issue.title, issue.message)
        case .done:
            VStack(spacing: 24) {
                page("checkmark.circle.fill", "\(model.knownBikeName ?? "Your Bike") Is Ready",
                     "It reconnects by itself whenever the ignition is on.", tint: .green)
                BikeModelRow()
                    .padding(.horizontal, 18).frame(minHeight: 66)
                    .background(Color.backdrop, in: .rect(cornerRadius: 20, style: .continuous))
            }
        }
    }

    @ViewBuilder private var action: some View {
        switch step {
        case .done:
            Button { dismiss() } label: { Text("Done").bold().frame(maxWidth: .infinity) }.primaryAction()
        case .bluetooth where model.bluetooth == .unauthorized:
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: { Text("Open Settings").bold().frame(maxWidth: .infinity) }.primaryAction()
        case .issue(.unsupportedDash), .issue(.handshakeTimedOut), .issue(.dashSilent):
            Button { chosen = nil; model.forgetBike(); model.startScan() } label: {
                Text("Choose Another Bike").bold().frame(maxWidth: .infinity)
            }.secondaryAction()
        default:
            EmptyView()
        }
    }

    private func cancel() {
        // An unfinished first pairing must not keep retrying behind the rider's back.
        if chosen != nil, !model.hasKnownBike { model.forgetBike() }
        dismiss()
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.app(.title, .bold)).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private func page(_ symbol: String, _ title: String, _ text: String,
                      active: Bool = false, tint: Color = .accentColor) -> some View {
        VStack(spacing: 24) {
            Image(systemName: symbol)
                .font(.system(size: 68, weight: .medium))
                .foregroundStyle(tint)
                .symbolEffect(.variableColor.iterative, isActive: active)
                .frame(height: 110)
                .accessibilityHidden(true)
            heading(title, text)
        }
        .padding(.top, 8)
    }
}
