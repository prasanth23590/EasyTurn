import SwiftUI
import DashLink

/// Owns the model so Bluetooth comes up even when iOS relaunches the app in the background,
/// where no SwiftUI scene is created.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let model = DashModel()
    let check = DashCheck()
    let store = LogbookStore()
    private(set) lazy var navigator = Navigator(dash: model)
    private(set) lazy var tracker = TripTracker(dash: model, store: store)
    private lazy var handlebar = HandlebarActions(dash: model, navigator: navigator, tracker: tracker)

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Appearance.styleBars()
        model.onConnectionChange = { [weak self] in
            self?.tracker.bikeConnected($0)
            self?.navigator.bikeConnected($0)
        }
        model.onDisplayWriteFailed = { [weak self] in self?.navigator.displayWriteFailed() }
        model.onButtonPress = { [weak self] in self?.handlebar.pressed($0) }
        navigator.onStart = { [weak self] in self?.tracker.startIfWanted(name: $0) }
        #if DEBUG
        if Demo.current != nil { return true }
        #endif
        // Before a bike is known, Bluetooth (and its permission prompt) waits for the setup screen.
        if DashModel.hasBikeToRestore { model.start() }
        return true
    }
}

@main
struct EasyTurnApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(delegate.model)
                .environment(delegate.check)
                .environment(delegate.navigator)
                .environment(delegate.store)
                .environment(delegate.tracker)
        }
    }
}
