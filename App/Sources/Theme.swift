import SwiftUI

extension Color {
    /// Filled-button orange. Dark enough for white text; the accent itself is tuned for text and glyphs.
    static let buttonFill = Color("ButtonFill")
    /// Glyphs on the black dash picture, which stays dark in both appearances.
    static let dashInk = Color(red: 1, green: 0.48, blue: 0.14)
}

extension View {
    /// The one main action on a screen. Liquid Glass on iOS 26, a filled capsule before that.
    @ViewBuilder func primaryAction() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.buttonStyle(.glassProminent).tint(.buttonFill).controlSize(.extraLarge)
        } else {
            legacyPrimary()
        }
        #else
        legacyPrimary()
        #endif
    }

    @ViewBuilder func secondaryAction() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.buttonStyle(.glass).controlSize(.extraLarge)
        } else {
            legacySecondary()
        }
        #else
        legacySecondary()
        #endif
    }

    private func legacyPrimary() -> some View {
        buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.buttonFill).controlSize(.extraLarge)
    }

    private func legacySecondary() -> some View {
        buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.extraLarge)
    }

    /// Rounded content card on a grouped background.
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    }
}
