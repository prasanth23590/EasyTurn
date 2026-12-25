import SwiftUI
import BccuKit
import DashLink

struct SettingsView: View {
    @Environment(DashModel.self) private var model
    @Environment(DashCheck.self) private var check
    @Environment(Navigator.self) private var navigator
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @State private var confirmForget = false
    @State private var checking = false

    var body: some View {
        NavigationStack {
            List {
                Section("Bike") {
                    LabeledContent("Name", value: model.isPractice ? "Practice Dash" : model.knownBikeName ?? "Unknown")
                    BikeModelRow()
                    ForEach(["Model", "Firmware", "Hardware", "Software"], id: \.self) { key in
                        // What the Bluetooth unit calls its model is its own part number, not the bike's model.
                        if let value = model.deviceInfo[key] { LabeledContent(key == "Model" ? "Connectivity Unit" : key, value: value) }
                    }
                }
                Section {
                    Picker("Appearance", selection: $appearance) { ForEach(Appearance.allCases) { Text($0.title).tag($0) } }
                    NavigationLink("Handlebar Shortcuts") { HandlebarSettings() }
                }
                Section {
                    Button { checking = true } label: {
                        LabeledContent("Icon Check", value: "\(check.done) of \(DashCheck.total)")
                    }
                    .foregroundStyle(Color.primary)
                    NavigationLink("Dash Tools") { DashToolsView() }
                    NavigationLink("Handlebar Check") { HandlebarCheckView() }
                    NavigationLink("Log") { LogView() }
                } header: { Text("Troubleshooting") }
                Section {
                    NavigationLink("Privacy") { PrivacySettings() }
                    NavigationLink("Terms of Use") { LegalView(document: .terms) }
                    NavigationLink("About and Credits") { AboutView() }
                }
                Section {
                    if model.isPractice {
                        Button("End Practice", role: .destructive) { navigator.sheet = nil; model.endPractice() }
                    } else {
                        Button("Forget This Bike", role: .destructive) { confirmForget = true }
                    }
                }
            }
            .themedList()
            .navigationTitle("Settings")
            .doneButton()
            .fullScreenCover(isPresented: $checking) { DashCheckView() }
            .confirmationDialog("Forget This Bike?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Forget This Bike", role: .destructive) { model.forgetBike() }
            } message: {
                Text("You\u{2019}ll need to confirm the phone on the dash again. Also remove it from the dash\u{2019}s own device list.")
            }
        }
    }
}

/// Raw controls kept from the first build, for chasing protocol problems.
struct DashToolsView: View {
    @Environment(DashModel.self) private var model
    @State private var nextRoad = 0

    /// Short, two lines, near the limit, exactly 32 characters, over the limit.
    private static let roads = ["MG Road", "Outer Ring Road", "Old Harbour Road Flyover", "towards Mahatma Gandhi Road",
                                "Jawaharlal International Airport", "Dr. Babasaheb Ambedkar Memorial Road"]

    var body: some View {
        List {
            Section { DashMirrorView(mirror: model.mirror, asleep: model.isAuthenticated ? nil : "moon.zzz") }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            Section {
                Toggle("Navigation Display", isOn: Binding(
                    get: { model.mirror.guidanceOn },
                    set: { model.sendNavigationState(on: $0) }))
                Button("Fill Every Text Field") {
                    model.note("TEST all labels at max length")
                    model.send(icon: .goStraight)
                    model.sendDashText(distance: "12345678", info: "ABCDEFGHIJKLMNOP",
                                       road: "0123456789ABCDEFGHIJKLMNOPQRSTUV", eta: "12:45 PM", remaining: "123.4 km")
                }
                Button("Show Next Road Name") {
                    let road = Self.roads[nextRoad]
                    nextRoad = (nextRoad + 1) % Self.roads.count
                    model.note("TEST road name \"\(road)\"")
                    model.send(icon: .quiteRight)
                    model.sendDashText(distance: "350 m", road: road, eta: "12:45", remaining: "12.3 km")
                }
                Button("Show Test Banner") {
                    model.sendNotification(text: "ABCDEFGHIJKLMNOP", icon: .information)
                }
                Button("Clear Display") { model.clearGuidance() }
            } footer: {
                Text("The picture above shows only what the dash has acknowledged. If the real dash differs, share the log.")
            }
            .disabled(!model.isAuthenticated)
        }
        .themedList()
        .navigationTitle("Dash Tools")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct LogView: View {
    static let privacyNote = "The log includes your bike\u{2019}s Bluetooth pairing exchange and the roads you rode. Share it only with someone you trust, and don\u{2019}t post it publicly."

    @AppStorage(DashLog.savingKey) private var saves = false
    @State private var lines: [LogLine] = []
    @State private var query = ""

    var body: some View {
        let shown = query.isEmpty ? lines : lines.filter { $0.formatted.localizedCaseInsensitiveContains(query) }
        List {
            Text(saves ? Self.privacyNote : "This log is not being saved. To share it, turn on Save Diagnostic Logs under Settings, Privacy.")
                .font(.app(.footnote)).foregroundStyle(.secondary)
            Section {
                ForEach(shown.reversed()) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(line.time)  \(line.tag)").font(.app(.caption2)).foregroundStyle(.secondary)
                        Text(line.text).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            } header: { Text("Newest First") }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Auth, Dash, TURN_ICON\u{2026}")
        .navigationTitle("Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if saves { ShareLink(item: DashLog.shared.fileURL) } }
        .task {
            #if DEBUG
            if Demo.current != nil { lines = Demo.sampleLog; return }
            #endif
            // Polling twice a second keeps a chatty ride from redrawing the list for every line.
            while !Task.isCancelled {
                let now = await DashLog.shared.snapshot()
                if now.last?.id != lines.last?.id { lines = now }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}

struct AboutView: View {
    var body: some View {
        List {
            Section {
                Text("EasyTurn is an unofficial personal project. It is not affiliated with, endorsed by, or supported by KTM AG or Pierer Mobility.")
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
            Section("Developer") {
                LabeledContent("Name", value: Legal.info("LegalDeveloper"))
                if !Legal.info("LegalContact").isEmpty { LabeledContent("Contact", value: Legal.info("LegalContact")) }
                if let site = URL(string: "https://" + Legal.info("LegalSite")), !Legal.info("LegalSite").isEmpty {
                    Link("Support", destination: site)
                }
            }
            Section("Protocol") {
                Text("The dash protocol is a Swift port of Navigator Gen3 / OpenDash by Arun Jose and the OpenDash contributors, used under the MIT license. Their source notes that the protocol was worked out from the BikeConnect and KTM apps.")
                if let url = URL(string: "https://github.com/Pavanayi1/KTM-Nav-GEN3") {
                    Link("Navigator Gen3 on GitHub", destination: url)
                }
                NavigationLink("MIT License") {
                    ScrollView {
                        Text(LicenseText.navigatorGen3MIT).font(.app(.footnote)).textSelection(.enabled).padding()
                    }
                    .navigationTitle("MIT License").navigationBarTitleDisplayMode(.inline)
                }
            }
            Section("Typeface") {
                Text("Figtree, Copyright 2022 The Figtree Project Authors, used under the SIL Open Font License 1.1.")
                NavigationLink("Open Font License") {
                    ScrollView { Text(LicenseText.figtree).font(.app(.footnote)).textSelection(.enabled).padding() }
                        .navigationTitle("Open Font License").navigationBarTitleDisplayMode(.inline)
                }
            }
            Section { Text("EasyTurn is MIT licensed, Copyright (c) 2026 the EasyTurn authors.").font(.app(.footnote)) }
        }
        .themedList()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DoneButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}

extension View {
    func doneButton() -> some View { modifier(DoneButton()) }
}
