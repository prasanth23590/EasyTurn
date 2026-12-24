import MapKit
import SwiftUI
import Guidance
import DashLink

/// While riding: the next turn, large enough to read at a glance, over the map it comes from. The dash shows the same.
/// The map is not decoration: Apple allows its directions to be shown only together with an Apple map.
struct RideView: View {
    @Environment(Navigator.self) private var navigator
    @Environment(DashModel.self) private var model
    @State private var camera = MapCameraPosition.userLocation(followsHeading: true, fallback: .automatic)

    var body: some View {
        VStack(spacing: 0) {
            Label(model.isPractice ? "Practice" : model.isAuthenticated ? "On Your Dash" : "Dash Not Connected",
                  systemImage: model.isAuthenticated ? "checkmark.circle.fill" : "moon.fill")
                .font(.headline).foregroundStyle(model.isAuthenticated ? Color.green : Color.dashInk)
                .padding(.top, 12)
            center.padding(.vertical, 16)
            // Without a bike, show what its dash would.
            if model.isPractice { DashMirrorView(mirror: model.mirror).padding(.bottom, 16) }
            Map(position: $camera, interactionModes: []) {
                MapPolyline(coordinates: navigator.path.map { CLLocationCoordinate2D($0) }).stroke(Color.dashInk, lineWidth: 8)
                UserAnnotation()
            }
            .clipShape(.rect(cornerRadius: 24, style: .continuous))
            .padding(.bottom, 16)
            .accessibilityHidden(true)
            if navigator.ride == .riding, !navigator.signalLost, let g = navigator.guidance { trip(g) }
            Button { navigator.stop() } label: {
                Text(navigator.ride == .arrived ? "Done" : "End").bold().frame(maxWidth: .infinity)
            }
            .secondaryAction().padding(.top, 24)
        }
        .padding(.horizontal, 24).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .confirmationDialog("Go to the Place You Shared?", isPresented: .init(get: { navigator.pendingShare != nil }, set: { if !$0 { navigator.pendingShare = nil } }),
                            titleVisibility: .visible, presenting: navigator.pendingShare) { text in
            Button("End These Directions") { navigator.stop(); navigator.open(text) }
            Button("Keep Riding", role: .cancel) {}
        } message: { _ in Text("You\u{2019}re following directions to \(navigator.destination?.name ?? "another place").") }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sensoryFeedback(.success, trigger: navigator.ride) { _, now in now == .arrived }
    }

    @ViewBuilder private var center: some View {
        if navigator.ride == .arrived {
            message("flag.checkered", "You\u{2019}ve Arrived", navigator.destination?.name ?? "")
        } else if navigator.signalLost {
            message("location.slash.fill", "No GPS Signal", "Directions come back once your position is known again.")
        } else if navigator.turnBack {
            message(navigator.leftHand ? "arrow.uturn.right" : "arrow.uturn.left", "Turn Around", "When it\u{2019}s safe. Your route is behind you.")
        } else if navigator.rerouting {
            message("arrow.triangle.2.circlepath", "Rerouting", "Finding a new way from here.")
        } else if let g = navigator.guidance {
            HStack(spacing: 18) {
                TurnGlyph(icon: g.icon).foregroundStyle(Color.dashInk).frame(width: 128)
                VStack(alignment: .leading, spacing: 4) {
                    Text(DashText.distance(g.distance))
                        .font(.system(size: 60, weight: .bold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(g.road).font(.title2.weight(.semibold)).lineLimit(3).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .accessibilityElement(children: .combine)
        }
    }

    private func message(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 56, weight: .medium)).foregroundStyle(Color.dashInk)
            Text(title).font(.largeTitle.bold())
            Text(text).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func trip(_ g: TurnGuidance) -> some View {
        HStack {
            value(TripText.arrival(g.remainingTime), "arrival")
            Spacer()
            value(TripText.duration(g.remainingTime), "left")
            Spacer()
            value(DashText.distance(g.remainingDistance), "to go")
        }
    }

    private func value(_ text: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(text).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
