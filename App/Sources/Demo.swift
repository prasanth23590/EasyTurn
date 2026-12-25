#if DEBUG
import SwiftUI
import BccuKit
import DashLink
import Guidance
import Logbook

/// Screens with sample state for simulator screenshots: launch with `-demo <name>`. Not in Release builds.
enum Demo: String {
    case planner, pin, nameonly, film, trips, tripsend, trip, garage, garageend, bikecheck, handlebar
    case terms, practice, privacy, policy, live, share, welcome, search, choose, confirm, issue, done, home, waiting, reconfirm
    case glyphs, check, roundabout, results, settings, tools, log, about

    static let current: Demo? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demo"), i + 1 < args.count else { return nil }
        return Demo(rawValue: args[i + 1])
    }()

    static let sampleLog: [LogLine] = [
        ("BLE", "didConnect KTM0000"),
        ("Auth", "Received m1 (bike nonce)"),
        ("Auth", "cmd=HELLO (known bike) - replying GENERATE_KEYS for silent reconnect"),
        ("Auth", ">>> AUTHENTICATED <<< (key index 5)"),
        ("Dash", ">> 0703 NAVIGATION_STATE (32 B, withResponse)  [NAV_STATE ON plain=03 ff]"),
        ("UI", "CHECK QUITE_RIGHT (code 7) -> sending"),
        ("Dash", ">> 0704 TURN_ICON (32 B, withResponse)  [TURN_ICON QUITE_RIGHT(7) plain=03 07]"),
        ("UI", "CHECK QUITE_RIGHT (code 7): Matches"),
    ].enumerated().map { LogLine.sample(id: $0.offset, time: "18:42:0\($0.offset).120", tag: $0.element.0, text: $0.element.1) }
}

struct DemoRoot: View {
    let demo: Demo
    @Environment(DashModel.self) private var model
    @Environment(DashCheck.self) private var check
    @Environment(Navigator.self) private var navigator
    @Environment(LogbookStore.self) private var store
    @State private var ready = false

    var body: some View {
        ZStack {
            if ready { screen }
        }
        .task {
            UserDefaults.standard.set([.terms, .film].contains(demo) ? 0 : Legal.version, forKey: Legal.acceptedKey)
            applySample()
            if [.film, .home, .waiting, .trips, .tripsend, .trip, .garage, .garageend].contains(demo) { loadLogbook() }
            if demo == .home { navigator.showSampleRecents() }
            switch demo {
            case .home, .check, .waiting: check.loadDemo(5)
            case .roundabout: check.loadDemo(17)
            case .results: check.loadDemo(DashCheck.total)
            default: break
            }
            check.resume()
            ready = true
            // On a slow Mac the model's own first state, "no bike", arrives late and replaces the sample.
            if demo != .live { Task { try? await Task.sleep(for: .seconds(1)); applySample() } }
            if demo == .live { await live() }
            if demo == .film { await exportRoutes() }
            if demo == .planner { navigator.sheet = .planner }
            // Shared links with a name and Google's place ID (Gateway of India) but no coordinates: one place Apple cannot know, one it can.
            if demo == .pin { navigator.open("https://maps.google.com/?q=Zyxwv+Unlisted+Garage,+Mumbai&ftid=0x3be7d1c73a0d5cad:0xc70a25a7209c733c") }
            if demo == .nameonly { navigator.open("https://maps.google.com/?q=Gateway+Of+India+Mumbai,+Apollo+Bandar,+Colaba,+Mumbai&ftid=0x3be7d1c73a0d5cad:0xc70a25a7209c733c") }
        }
    }

    private func applySample() {
        switch demo {
        case .terms, .practice, .film: break
        case .welcome, .search: model.applyDemo(.searching)
        case .choose: model.applyDemo(.found)
        case .confirm, .reconfirm: model.applyDemo(.confirming)
        case .issue: model.applyDemo(.silent)
        case .waiting, .share, .planner, .pin, .nameonly: model.applyDemo(.waiting)
        case .done: model.applyDemo(.ready)
        default: model.applyDemo(.guiding)
        }
    }

    /// Invented rides on a made-up loop.
    private func loadLogbook() {
        store.eraseAll()
        let days = [40, 26, 12, 9, 8, 4, 2, 1]
        for (n, day) in days.enumerated() {
            let start = Date().addingTimeInterval(Double(-day) * 86_400)
            var r = TripRecorder(start: start, name: n == days.count - 2 ? "Sample Loop" : ""), a = 0.0
            for t in 0..<(1500 + n % 3 * 900) {
                let v = 14 + 8 * sin(Double(t) / 60) + (t % 400 > 385 && n < 5 ? -12 : 0)
                a += v / 3000
                r.add(.init(time: start.addingTimeInterval(Double(t)), point: GeoPoint(19.085 + 0.027 * sin(a), 72.89 + 0.02 * sin(2 * a) + Double(n) * 0.002),
                            accuracy: 5, altitude: 900 + 40 * sin(a), speed: max(0, v)))
                if t % 50 == 0 { r.addShake(rms: t % 300 == 0 ? 3 : 1, seconds: 2) }
            }
            store.finish(r)
        }
        store.garage.model = .adventureX390
        store.garage.setReading(6964)
        for (d, km, l, c) in [(30, 6100.0, 11.2, 1150.0), (18, 6420, 10.4, 1068), (4, 6760, 11.5, 1181)] {
            store.garage.add(FuelFill(date: Date().addingTimeInterval(Double(-d) * 86_400), odometer: km, litres: l, cost: c, full: true))
        }
        store.garage.reminders = [ServiceReminder(name: "Chain", everyKm: 500, everyMonths: nil, lastOdometer: 6900, lastDate: Date()),
                                  ServiceReminder(name: "Service", everyKm: 7000, everyMonths: 12, lastOdometer: 0, lastDate: Date().addingTimeInterval(-200 * 86_400))]
    }

    /// Writes every route being followed to Documents/path-N.txt, so tools/film.sh can ride it.
    private func exportRoutes() async {
        var last: [GeoPoint] = [], n = 0
        while !Task.isCancelled {
            if navigator.path != last {
                last = navigator.path
                if !last.isEmpty {
                    n += 1
                    let text = last.map { "\($0.latitude),\($0.longitude)" }.joined(separator: "\n")
                    try? text.write(to: URL.documentsDirectory.appending(path: "path-\(n).txt"), atomically: true, encoding: .utf8)
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// The real thing with the simulator's location: `-demo live -to "<link or coordinates>" [-start]`.
    private func live() async {
        model.applyDemo(.ready)
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-to"), i + 1 < args.count else { return }
        navigator.open(args[i + 1])
        while navigator.routes.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        // For `simctl location start`, so the simulated ride follows the planned route.
        let line = navigator.routes[0].path.points.map { "\($0.latitude),\($0.longitude)" }.joined(separator: "\n")
        try? line.write(to: URL.documentsDirectory.appending(path: "route.txt"), atomically: true, encoding: .utf8)
        model.applyDemo(.ready)
        guard args.contains("-start") else { return }
        try? await Task.sleep(for: .seconds(4))
        navigator.start()
    }

    @ViewBuilder private var screen: some View {
        switch demo {
        case .live, .terms, .film, .planner, .pin, .nameonly: RootContent()
        case .practice: RootContent().onAppear { model.startPractice() }
        case .share:
            RootContent().overlay(alignment: .top) {
                ShareLink("Share Test Place", item: URL(string: "https://www.google.com/maps/place/Forum/@18.9,72.8,17z/data=!4m2!3m1!8m2!3d18.9220!4d72.8347")!)
                    .padding(.top, 60)
            }
        case .welcome: WelcomeView {}
        case .search, .choose: WelcomeView {}.sheet(isPresented: .constant(true)) { PairingSheet() }
        case .confirm, .issue, .done:
            WelcomeView {}.sheet(isPresented: .constant(true)) { PairingSheet(chosen: "KTM0000") }
        case .home, .waiting, .reconfirm: MainTabs()
        case .trips: MainTabs(tab: .rides)
        case .trip: NavigationStack { TripDetailView(trip: store.trips[1]) }
        case .garage: MainTabs(tab: .garage)
        case .tripsend: MainTabs(tab: .rides).defaultScrollAnchor(.bottom)
        case .garageend: MainTabs(tab: .garage).defaultScrollAnchor(.bottom)
        case .bikecheck: NavigationStack { HandlebarCheckView() }
        case .handlebar: NavigationStack { HandlebarSettings() }
        case .glyphs:
            LazyVGrid(columns: Array(repeating: GridItem(), count: 6), spacing: 14) {
                ForEach(DashCheck.icons, id: \.self) { TurnGlyph(icon: $0).foregroundStyle(Color.dashInk) }
            }
            .padding().frame(maxHeight: .infinity).background(.black)
        case .check, .roundabout: DashCheckView()
        case .results: DashCheckView(showingResults: true)
        case .settings: SettingsView()
        case .privacy: NavigationStack { PrivacySettings() }
        case .policy: NavigationStack { LegalView(document: .privacy) }
        case .tools: NavigationStack { DashToolsView() }
        case .log: NavigationStack { LogView() }
        case .about: NavigationStack { AboutView() }
        }
    }
}
#endif
