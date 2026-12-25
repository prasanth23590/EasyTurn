import BccuKit
import DashLink
import SwiftUI

/// Shows live which handlebar buttons reach the phone.
struct HandlebarCheckView: View {
    @Environment(DashModel.self) private var model
    @AppStorage(DashLog.savingKey) private var saves = false

    var body: some View {
        List {
            Section {
                LabeledContent("Dash", value: model.isAuthenticated && !model.isPractice ? "Connected" : "Not Connected")
                LabeledContent("Remote Control Mode", value: model.isRemoteOn ? "On" : "Off")
            } footer: {
                Text("Do this parked, with the ignition on. With no menu open on the dash, hold Back for about 3 seconds until it shows \u{201C}RCM Active\u{201D}.")
            }
            Section {
                ForEach([HandlebarButton.up, .down, .set, .back], id: \.self) { button in
                    LabeledContent {
                        Text("\(model.presses[button] ?? 0)").monospacedDigit()
                    } label: {
                        Label("\(button)".capitalized, systemImage: model.buttonsDown.contains(button) ? "circle.fill" : "circle")
                    }
                }
            } header: { Text("Presses") } footer: { Text("The circle fills while a button is down. A long press on Back leaves the mode and does not count.") }
            Section {
                if let number = model.frameNumber {
                    LabeledContent("Frame Number") { Text(number).textSelection(.enabled).font(.body.monospaced()) }
                } else {
                    Button("Read Frame Number") { model.readFrameNumber() }.disabled(!model.isAuthenticated || model.isPractice)
                }
            } footer: { Text("Shown here only. It is not saved and does not go into the log.") }
            if saves { Section { ShareLink("Share Log", item: DashLog.shared.fileURL) } footer: { Text(LogView.privacyNote) } }
        }
        .themedList()
        .navigationTitle("Handlebar Check")
        .navigationBarTitleDisplayMode(.inline)
    }
}
