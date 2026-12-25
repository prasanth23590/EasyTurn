import SwiftUI
import DashLink

/// First run: what the app does and one button. Bluetooth permission is asked only after "Set Up".
struct WelcomeView: View {
    let setUp: () -> Void
    @Environment(DashModel.self) private var model
    @State private var about = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                BikePicture(name: "advx").accessibilityHidden(true)
                Text("Directions on Your Dash")
                    .font(.app(size: 34, .bold, relativeTo: .largeTitle))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 20) {
                    point("speedometer", "Works with Gen-3 KTM", "Pairs with the colour dash over Bluetooth.")
                    point("key.horizontal", "Pair Once", "After that it reconnects when you switch the ignition on.")
                    point("lock", "Stays on Your iPhone", "No account, no ads, no tracking.")
                }
                Button("Unofficial app, not affiliated with KTM") { about = true }
                    .font(.app(.footnote)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Color.canvas)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 14) {
                Button { setUp() } label: { Text("Set Up Your Dash").bold().frame(maxWidth: .infinity) }
                    .primaryAction()
                Button("Try Without a Bike") { model.startPractice() }.font(.app(.headline))
            }
                .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 8)
                .background {
                    // Text scrolling underneath fades out instead of colliding with the button.
                    LinearGradient(stops: [.init(color: Color.canvas.opacity(0), location: 0),
                                           .init(color: Color.canvas, location: 0.35)],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                }
        }
        .sheet(isPresented: $about) { NavigationStack { AboutView().doneButton() } }
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 16) {
            IconTile(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(.headline))
                Text(text).font(.app(.subheadline)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
