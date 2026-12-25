import MapKit
import SwiftUI
import Guidance
import DashLink

/// While riding: the next turn, large enough to read at a glance, over the map it comes from. The dash shows the same.
/// The map is not decoration: Apple allows its directions to be shown only together with an Apple map.
struct RideView: View {
    @Environment(Navigator.self) private var navigator
    @Environment(DashModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var camera = MapCameraPosition.userLocation(followsHeading: true, fallback: .automatic)

    var body: some View {
        Map(position: $camera, interactionModes: []) {
            MapPolyline(coordinates: navigator.path.map { CLLocationCoordinate2D($0) }).stroke(Color.route(scheme), lineWidth: 9)
            UserAnnotation()
        }
        .accessibilityHidden(true)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                banner
                StatusChip(text: model.isPractice ? "Practice" : model.isAuthenticated ? "On your dash" : "Dash not connected",
                           dot: model.isAuthenticated ? .good : .caution)
                // Without a bike, show what its dash would.
                if model.isPractice { DashMirrorView(mirror: model.mirror).frame(width: 230) }
            }
            .padding(.horizontal, 12).padding(.top, 6)
            .background(alignment: .top) {   // the clock and the battery stay readable over the map's names
                LinearGradient(colors: [Color.canvas.opacity(0.9), Color.canvas.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 40).ignoresSafeArea(edges: .top)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { panel }
        .confirmationDialog("Go to the Place You Shared?", isPresented: .init(get: { navigator.pendingShare != nil }, set: { if !$0 { navigator.pendingShare = nil } }),
                            titleVisibility: .visible, presenting: navigator.pendingShare) { text in
            Button("End These Directions") { navigator.stop(); navigator.open(text) }
            Button("Keep Riding", role: .cancel) {}
        } message: { _ in Text("You\u{2019}re following directions to \(navigator.destination?.name ?? "another place").") }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sensoryFeedback(.success, trigger: navigator.ride) { _, now in now == .arrived }
    }

    private var banner: some View {
        Group {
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
                    TurnGlyph(icon: g.icon).frame(width: 104)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(DashText.distance(g.distance))
                            .font(.app(size: 54, .bold, relativeTo: .largeTitle)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                        Text(g.road).font(.app(.title2, .semibold)).lineLimit(3).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            } else {
                message("location.fill", "Finding Your Position", navigator.destination?.name ?? "")
            }
        }
        .foregroundStyle(Color.onFill)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(maxWidth: .infinity, minHeight: 128)
        .background(Color.fill, in: .rect(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }

    private func message(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 18) {
            Image(systemName: symbol).font(.system(size: 48, weight: .semibold)).frame(width: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.app(.title, .bold))
                if !text.isEmpty { Text(text).font(.app(.headline)).opacity(0.85) }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var panel: some View {
        HStack(spacing: 16) {
            if navigator.ride == .riding, !navigator.signalLost, let g = navigator.guidance {
                VStack(alignment: .leading, spacing: 2) {
                    Text(TripText.arrival(g.remainingTime)).font(.app(size: 32, .bold, relativeTo: .title)).monospacedDigit()
                        .accessibilityLabel("Arrival \(TripText.arrival(g.remainingTime))")
                    Text("\(TripText.duration(g.remainingTime)) \u{00B7} \(DashText.distance(g.remainingDistance)) to go")
                        .font(.app(.body)).foregroundStyle(.secondary).monospacedDigit()
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Button { navigator.stop() } label: { Text("End").frame(minWidth: 64) }.secondaryAction()
            } else if navigator.ride == .arrived {
                Button { navigator.stop() } label: { Text("Done").frame(maxWidth: .infinity) }.primaryAction()
            } else {
                Button { navigator.stop() } label: { Text("End").frame(maxWidth: .infinity) }.secondaryAction()
            }
        }
        .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 10)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous).fill(Color.canvas)
                .shadow(color: .black.opacity(0.14), radius: 14, y: -3).ignoresSafeArea(edges: .bottom)
        }
    }
}
