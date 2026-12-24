import SwiftUI
import DashLink

/// First run: what the app does and one button. Bluetooth permission is asked only after "Set Up".
struct WelcomeView: View {
    let setUp: () -> Void
    @Environment(DashModel.self) private var model
    @State private var about = false

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                Image("Logo")
                    .resizable().frame(width: 96, height: 96)
                    .clipShape(.rect(cornerRadius: 22, style: .continuous))
                    .accessibilityHidden(true)
                Text("Directions on\nYour Dash")
                    .font(.largeTitle.bold()).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 24) {
                    point("speedometer", "Works with Gen-3 KTM", "Pairs with the colour dash over Bluetooth.")
                    point("key.horizontal", "Pair Once", "After that it reconnects when you switch the ignition on.")
                    point("lock", "Stays on Your iPhone", "No account, no ads, no tracking.")
                }
                Button("Unofficial app, not affiliated with KTM") { about = true }
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 32)
            .padding(.top, 56)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 14) {
                Button { setUp() } label: { Text("Set Up Your Dash").bold().frame(maxWidth: .infinity) }
                    .primaryAction()
                Button("Try Without a Bike") { model.startPractice() }.font(.headline)
            }
                .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 8)
                .background {
                    // Text scrolling underneath fades out instead of colliding with the button.
                    LinearGradient(stops: [.init(color: Color(.systemBackground).opacity(0), location: 0),
                                           .init(color: Color(.systemBackground), location: 0.35)],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                }
        }
        .sheet(isPresented: $about) { NavigationStack { AboutView().doneButton() } }
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 18) {
            Image(systemName: symbol).font(.title).foregroundStyle(Color.accentColor)
                .frame(width: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
