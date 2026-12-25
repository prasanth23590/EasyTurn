import SwiftUI
import BccuKit
import DashLink

/// A picture of the dash's navigation screen, built only from values the dash has acknowledged.
/// Not a copy of KTM's layout: it shows the same fields in our own arrangement.
struct DashMirrorView: View {
    let mirror: DashMirror
    /// nil while connected; otherwise the sleeping screen shows this symbol.
    var asleep: String?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color(white: 0.16))
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black, in: .rect(cornerRadius: 20, style: .continuous))
                .padding(10)
        }
        .aspectRatio(5 / 3, contentMode: .fit)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.large) // it depicts a fixed-size screen
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private var screen: some View {
        if let asleep {
            Image(systemName: asleep)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(.white.opacity(0.35))
        } else if mirror.icon == nil && mirror.road == nil && mirror.distance == nil {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34, weight: .medium)).foregroundStyle(.green)
                Text("Ready").font(.app(.headline)).foregroundStyle(.white)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    if let icon = mirror.icon {
                        TurnGlyph(icon: icon).foregroundStyle(Color.dashInk).frame(width: 96)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mirror.distance ?? " ")
                            .font(.app(size: 38, .bold, relativeTo: .largeTitle)).monospacedDigit()
                        Text(mirror.road ?? " ").font(.app(.headline)).foregroundStyle(.white.opacity(0.8))
                            .lineLimit(2) // like the dash
                    }
                    .lineLimit(1).minimumScaleFactor(0.5)
                }
                .frame(maxHeight: .infinity)
                HStack {
                    Text(mirror.eta ?? " ")
                    Spacer()
                    Text(mirror.remaining ?? " ")
                }
                .font(.app(.subheadline, .semibold)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.65))
            }
            .foregroundStyle(.white)
            .padding(18)
        }
    }

    private var spoken: String {
        if asleep != nil { return "Dash not connected" }
        let parts = [mirror.icon.map { IconAppearance($0).title }, mirror.distance, mirror.road,
                     mirror.eta.map { "arrival \($0)" }, mirror.remaining.map { "\($0) remaining" }].compactMap { $0 }
        return parts.isEmpty ? "Dash ready" : "On the dash: " + parts.joined(separator: ", ")
    }
}
