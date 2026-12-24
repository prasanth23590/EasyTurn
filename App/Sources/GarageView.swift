import DashLink
import Guidance
import Logbook
import MapKit
import SwiftUI

struct GarageView: View {
    enum Editor: Identifiable {
        case odometer, fuel, reminder(ServiceReminder?)
        var id: String {
            switch self { case .odometer: "odometer"; case .fuel: "fuel"; case .reminder(let r): r?.id.uuidString ?? "new" }
        }
    }

    @Environment(LogbookStore.self) private var store
    @Environment(DashModel.self) private var model
    @AppStorage(TripTracker.parkingKey) private var parking = false
    @State private var editor: Editor?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { editor = .odometer } label: {
                        LabeledContent("Odometer") { Text(store.garage.odometer.map { "\(Int($0).formatted()) km" } ?? "Set") }
                    }
                    .foregroundStyle(Color.primary)
                } footer: {
                    Text(store.garage.odometer == nil ? "Enter what the dash shows. Recorded trips are added to it." : "Estimated from your last entry and recorded trips. Tap to correct it.")
                }
                parked
                service
                fuel
                figures
            }
            .navigationTitle("Garage")
            .sheet(item: $editor) { editor in
                switch editor {
                case .odometer: OdometerEditor()
                case .fuel: FuelEditor()
                case .reminder(let r): ReminderEditor(existing: r)
                }
            }
        }
    }

    private var parked: some View {
        Section {
            Toggle("Remember Where I Parked", isOn: $parking)
                .onChange(of: parking) { _, on in if !on { store.garage.parked = nil } }
            if let spot = store.garage.parked, !model.isAuthenticated {
                Map(initialPosition: .region(MKCoordinateRegion(center: .init(spot.point), latitudinalMeters: 300, longitudinalMeters: 300)), interactionModes: []) {
                    Marker(model.knownBikeName ?? "Bike", coordinate: .init(spot.point)).tint(Color.buttonFill)
                    UserAnnotation()
                }
                .frame(height: 160).listRowInsets(EdgeInsets())
                Button("Walk to the Bike") {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(spot.point)))
                    item.name = model.knownBikeName ?? "Bike"
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                }
            }
        } header: { Text("Parking") } footer: {
            if let spot = store.garage.parked, !model.isAuthenticated {
                Text("Parked \(spot.date.formatted(.relative(presentation: .named))).\(spot.lastSeen == true ? " GPS was weak at the bike, so this is the last place with a good signal, such as the car park entrance." : "")")
            } else {
                Text("Saved when you switch the ignition off after a ride with directions or a recorded trip.")
            }
        }
    }

    private var service: some View {
        Section {
            ForEach(store.garage.reminders) { r in
                Button { editor = .reminder(r) } label: {
                    HStack {
                        Text(r.name).foregroundStyle(Color.primary)
                        Spacer()
                        let due = r.due(odometer: store.garage.odometer ?? r.lastOdometer, now: Date())
                        Text(due.text).foregroundStyle(due.overdue ? Color.red : due.soon ? Color.accentColor : Color.secondary)
                    }
                }
            }
            .onDelete { store.garage.reminders.remove(atOffsets: $0) }
            Button("Add Reminder", systemImage: "plus") { editor = .reminder(nil) }
        } header: { Text("Service") } footer: { Text("Check the intervals against the service booklet that came with your bike.") }
    }

    private var figures: some View {
        Section {
            DisclosureGroup("Specifications") {
                ForEach(OwnersManual.figures) { LabeledContent($0.name, value: $0.value) }
            }
        } footer: {
            Text("From the \(OwnersManual.title). Tyre pressures are for cold tyres. Measure the chain as the manual describes, with the rear wheel raised. If your own manual differs, follow yours.")
        }
    }

    private var fuel: some View {
        Section("Fuel") {
            if let average = store.garage.kmPerLitre {
                LabeledContent("Average", value: "\(average.formatted(.number.precision(.fractionLength(1)))) km/L")
            }
            if let cost = store.garage.costPerKm {
                LabeledContent("Cost", value: "\(cost.formatted(.currency(code: TripText.currency))) per km")
            }
            if let range = store.garage.kmToReserve {
                LabeledContent("Full Tank to Reserve", value: "about \(Int((range / 10).rounded(.down)) * 10) km")
            }
            let stretches = store.garage.stretches
            ForEach(store.garage.fills.reversed()) { fill in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(fill.litres.formatted()) L\(fill.full ? "" : ", not full")")
                        Text("\(fill.date.formatted(date: .abbreviated, time: .omitted)), \(Int(fill.odometer).formatted()) km").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let s = stretches[fill.id] { Text("\(s.formatted(.number.precision(.fractionLength(1)))) km/L").monospacedDigit() }
                }
            }
            .onDelete { offsets in
                let shown = Array(store.garage.fills.reversed())
                offsets.forEach { store.garage.removeFill(shown[$0].id) }
            }
            Button("Add Fill-Up", systemImage: "fuelpump") { editor = .fuel }
        }
    }
}

extension ServiceReminder.Due {
    var text: String {
        if overdue { return "Due" }
        let parts = [km.map { "\(Int($0).formatted()) km" }, days.map { "\($0) days" }].compactMap { $0 }
        return parts.isEmpty ? "No interval" : "in " + parts.joined(separator: " or ")
    }
}

/// A sheet with Cancel and Save.
private struct EditorSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String, canSave: Bool, save: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            Form { content }
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save(); dismiss() }.disabled(!canSave) }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

private func numberField(_ title: String, _ value: Binding<Double?>, unit: String) -> some View {
    LabeledContent(title) {
        HStack {
            TextField("0", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            Text(unit).foregroundStyle(.secondary)
        }
    }
}

private struct OdometerEditor: View {
    @Environment(LogbookStore.self) private var store
    @State private var km: Double?

    var body: some View {
        EditorSheet(title: "Odometer", canSave: (km ?? 0) > 0) { store.garage.setReading(km ?? 0) } content: {
            numberField("Dash Shows", $km, unit: "km")
        }
        .onAppear { km = store.garage.odometer?.rounded() }
    }
}

private struct FuelEditor: View {
    @Environment(LogbookStore.self) private var store
    @State private var date = Date()
    @State private var km: Double?
    @State private var litres: Double?
    @State private var cost: Double?
    @State private var full = true

    var body: some View {
        EditorSheet(title: "Fill-Up", canSave: (km ?? 0) > 0 && (litres ?? 0) > 0) {
            store.garage.add(FuelFill(date: date, odometer: km ?? 0, litres: litres ?? 0, cost: cost ?? 0, full: full))
        } content: {
            DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
            numberField("Odometer", $km, unit: "km")
            numberField("Fuel", $litres, unit: "L")
            numberField("Paid", $cost, unit: TripText.currency)
            Section { Toggle("Filled to the Top", isOn: $full) } footer: { Text("Consumption is measured from one full tank to the next.") }
        }
        .onAppear { km = store.garage.odometer?.rounded() }
    }
}

private struct ReminderEditor: View {
    @Environment(LogbookStore.self) private var store
    let existing: ServiceReminder?
    @State private var name = ""
    @State private var everyKm: Double?
    @State private var everyMonths: Double?
    @State private var lastKm: Double?
    @State private var lastDate = Date()

    var body: some View {
        EditorSheet(title: existing == nil ? "New Reminder" : "Reminder", canSave: !name.isEmpty && ((everyKm ?? 0) > 0 || (everyMonths ?? 0) >= 1)) {
            var r = existing ?? ServiceReminder(name: "", everyKm: nil, everyMonths: nil, lastOdometer: 0, lastDate: lastDate)
            r.name = name
            r.everyKm = everyKm.flatMap { $0 > 0 ? $0 : nil }
            r.everyMonths = everyMonths.flatMap { $0 >= 1 ? Int($0) : nil }
            r.lastOdometer = lastKm ?? store.garage.odometer ?? 0
            r.lastDate = lastDate
            store.garage.reminders.removeAll { $0.id == r.id }
            store.garage.reminders.append(r)
        } content: {
            Section {
                TextField("Name, such as Chain or Oil", text: $name)
                if existing == nil {
                    Menu("Choose from the Manual") {
                        ForEach(OwnersManual.schedule) { item in
                            Button(item.name) { name = item.name; everyKm = item.km; everyMonths = item.months.map(Double.init) }
                        }
                    }
                }
            } footer: {
                if existing == nil { Text("The schedule is from the \(OwnersManual.title). Intervals can differ in your country, so check them, then enter when it was last done.") }
            }
            Section("Repeat") {
                numberField("Every", $everyKm, unit: "km")
                numberField("Or Every", $everyMonths, unit: "months")
            }
            Section("Last Done") {
                numberField("At", $lastKm, unit: "km")
                DatePicker("On", selection: $lastDate, in: ...Date(), displayedComponents: .date)
                if existing != nil {
                    Button("Done Today") { lastDate = Date(); lastKm = store.garage.odometer?.rounded() }
                }
            }
        }
        .onAppear {
            lastKm = existing?.lastOdometer ?? store.garage.odometer?.rounded()
            guard let existing else { return }
            name = existing.name; everyKm = existing.everyKm; everyMonths = existing.everyMonths.map(Double.init); lastDate = existing.lastDate
        }
    }
}
