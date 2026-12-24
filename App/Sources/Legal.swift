import BccuKit
import SwiftUI
import DashLink

/// Who is behind the app, from the LEGAL_* settings in project.yml, and the bundled documents that use it.
enum Legal {
    /// Raise when the terms or the privacy policy change in a way that matters. The app then asks again.
    static let version = 2
    static let acceptedKey = "legal.accepted"
    static let effective = "22 December 2026"

    enum Document: String, Identifiable {
        case terms = "Terms", privacy = "Privacy"
        var id: String { rawValue }
        var title: String { self == .terms ? "Terms of Use" : "Privacy Policy" }

        /// The file without its "# Title" line, with the placeholders filled in. A line left empty is dropped.
        var text: String {
            let raw = Bundle.main.url(forResource: rawValue, withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            let values = ["{{DATE}}": Legal.effective, "{{APP}}": Legal.info("CFBundleDisplayName"), "{{DEVELOPER}}": Legal.info("LegalDeveloper"),
                          "{{ADDRESS}}": Legal.info("LegalAddress"), "{{CONTACT}}": Legal.info("LegalContact")]
            return (raw ?? "").split(separator: "\n", omittingEmptySubsequences: false).dropFirst().map(String.init).filter { line in
                values[line]?.isEmpty != true
            }.map { line in values.reduce(line) { $0.replacingOccurrences(of: $1.key, with: $1.value) } }.joined(separator: "\n")
        }
    }

    static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
}

/// Renders the small part of Markdown the documents use: "## " headings, "- " items, paragraphs, bold.
struct LegalView: View {
    let document: Legal.Document

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(document.text.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                    if line.hasPrefix("## ") {
                        Text(line.dropFirst(3)).font(.title3.bold()).padding(.top, 12).accessibilityAddTraits(.isHeader)
                    } else if line.hasPrefix("- ") {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\u{2022}").accessibilityHidden(true)
                            Text(styled(line.dropFirst(2)))
                        }
                    } else {
                        Text(styled(line))
                    }
                }
            }
            .textSelection(.enabled)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func styled(_ line: Substring) -> AttributedString {
        (try? AttributedString(markdown: String(line))) ?? AttributedString(line)
    }
}

/// Shown before first use: the safety notice Apple requires for navigation apps, the terms, and the choice about logs.
struct AgreementView: View {
    @AppStorage(Legal.acceptedKey) private var accepted = 0
    @AppStorage(DashLog.savingKey) private var savesLogs = false
    @State private var document: Legal.Document?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Before You Ride").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                item("eye", "Eyes on the Road", "Set your destination before you ride. Stop somewhere safe to use the phone.")
                item("signpost.right", "Signs Come First", "Directions can be wrong or late. Follow road signs, traffic laws and your own judgment.")
                item("hand.raised", "Your Data Stays Here", "Location goes only to Apple Maps, for places and routes. Trips are saved only if you choose. No account, no tracking.")
                Text("YOUR USE OF THIS REAL TIME ROUTE GUIDANCE APPLICATION IS AT YOUR SOLE RISK. LOCATION DATA MAY NOT BE ACCURATE.")
                    .font(.footnote.weight(.semibold))
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Save Diagnostic Logs", isOn: $savesLogs).font(.headline)
                    Text("Off unless you turn it on. Records the Bluetooth exchange and the roads shown, on this iPhone only, for up to 7 days.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .card()
                HStack(spacing: 24) {
                    Button("Terms of Use") { document = .terms }
                    Button("Privacy Policy") { document = .privacy }
                }
                .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Text("By continuing you accept the Terms of Use and have read the Privacy Policy.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { accepted = Legal.version } label: { Text("Agree and Continue").bold().frame(maxWidth: .infinity) }
                    .primaryAction()
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            .background(.regularMaterial)
        }
        .background(Color(.systemGroupedBackground))
        .onChange(of: savesLogs) { _, on in Task { await DashLog.shared.setSaving(on) } }
        .sheet(item: $document) { shown in NavigationStack { LegalView(document: shown).doneButton() } }
    }

    private func item(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.accentColor).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PrivacySettings: View {
    @Environment(DashModel.self) private var model
    @Environment(DashCheck.self) private var check
    @Environment(Navigator.self) private var navigator
    @Environment(TripTracker.self) private var tracker
    @Environment(LogbookStore.self) private var store
    @AppStorage(Legal.acceptedKey) private var accepted = 0
    @AppStorage(DashLog.savingKey) private var savesLogs = false
    @AppStorage(TripTracker.recordKey) private var recordsTrips = false
    @AppStorage(TripTracker.parkingKey) private var parking = false
    @State private var confirm = false
    @State private var confirmTrips = false

    var body: some View {
        List {
            Section {
                Toggle("Save Diagnostic Logs", isOn: $savesLogs)
            } footer: {
                Text("Records the Bluetooth exchange with your bike, including pairing data, and the roads shown. Kept on this iPhone for up to 7 days. Turning this off deletes saved logs.")
            }
            Section {
                Toggle("Record Rides with Directions", isOn: $recordsTrips)
                Toggle("Remember Where I Parked", isOn: $parking)
                    .onChange(of: parking) { _, on in if !on { store.garage.parked = nil } }
                Button("Delete All Trips", role: .destructive) { confirmTrips = true }.disabled(store.trips.isEmpty)
            } footer: {
                Text("Trips save the route you rode, with times and speeds, on this iPhone. They are kept until you delete them.")
            }
            Section {
                Button("Clear Recent Places") { navigator.clearRecents() }.disabled(navigator.recents.isEmpty)
            } footer: { Text("Recent places are deleted after 30 days.") }
            Section { NavigationLink("Privacy Policy") { LegalView(document: .privacy) } }
            Section {
                Button("Delete All Data", role: .destructive) { confirm = true }
            } footer: {
                Text("Removes your bike and its pairing keys, trips, fuel and service records, places, Icon Check answers, logs and settings from this iPhone.")
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: savesLogs) { _, on in Task { await DashLog.shared.setSaving(on) } }
        .confirmationDialog("Delete All Trips?", isPresented: $confirmTrips, titleVisibility: .visible) {
            Button("Delete All Trips", role: .destructive) { store.deleteTrips() }
        }
        .confirmationDialog("Delete All Data?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete All Data", role: .destructive) {
                savesLogs = false
                navigator.clearRecents()
                navigator.favourite = nil
                tracker.stop()
                store.eraseAll()
                recordsTrips = false
                parking = false
                HandlebarButton.allCases.forEach { UserDefaults.standard.removeObject(forKey: HandlebarActions.key($0)) }
                check.reset()
                navigator.sheet = nil
                model.endPractice()
                model.forgetBike()
                accepted = 0
            }
        } message: { Text("You\u{2019}ll need to pair with your bike again.") }
    }
}
