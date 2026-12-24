import SwiftUI
import DashLink

struct RootView: View {
    var body: some View {
        #if DEBUG
        if let demo = Demo.current {
            DemoRoot(demo: demo)
        } else {
            content
        }
        #else
        content
        #endif
    }

    private var content: some View { RootContent() }
}

struct MainTabs: View {
    enum Tab: Hashable { case ride, trips, garage }
    @State var tab = Tab.ride
    @Environment(LogbookStore.self) private var store

    var body: some View {
        TabView(selection: $tab) {
            HomeView().tabItem { Label("Ride", systemImage: "location.north.fill") }.tag(Tab.ride)
            TripsView().tabItem { Label("Trips", systemImage: "map.fill") }.tag(Tab.trips)
            GarageView().tabItem { Label("Garage", systemImage: "wrench.and.screwdriver.fill") }.tag(Tab.garage)
        }
        .alert("Some Records Couldn\u{2019}t Be Read", isPresented: .init(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK") {}
        } message: { Text(store.problem ?? "") }
    }
}

/// One place owns every sheet, so a shared link can replace whatever is open.
struct RootContent: View {
    @Environment(DashModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @AppStorage(Legal.acceptedKey) private var accepted = 0

    var body: some View {
        @Bindable var navigator = navigator
        Group {
            if accepted < Legal.version { AgreementView() }
            else if navigator.ride != .none { RideView() }
            else if model.hasKnownBike || model.isPractice { MainTabs() }
            else { WelcomeView { navigator.sheet = .pairing } }
        }
        .animation(.default, value: model.hasKnownBike)
        .animation(.default, value: navigator.ride)
        .animation(.default, value: accepted)
        .animation(.default, value: model.isPractice)
        .sheet(item: $navigator.sheet) { sheet in
            switch sheet {
            case .pairing: PairingSheet()
            case .planner: PlannerView()
            case .settings: SettingsView()
            }
        }
        .onOpenURL { if accepted >= Legal.version { navigator.open($0) } }
    }
}
