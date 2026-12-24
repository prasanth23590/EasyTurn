import SwiftUI
import BccuKit

/// What each dash icon code is expected to look like, in words and as a drawing.
struct IconAppearance {
    enum Form: Equatable {
        case turn(Double)                      // degrees from straight ahead, negative = left
        case uturn(left: Bool)
        case fork(Double)                      // take the branch at this angle, the other is faint
        case join(left: Bool)                  // merge from this side
        case leave(left: Bool)                 // leave the road on this side
        case roundabout(travel: Double, clockwise: Bool)
        case symbol(String)
    }
    let title: String
    let form: Form

    init(_ icon: TurnIcon) {
        let code = Int(icon.rawValue)
        // 16 sections of 22.5 degrees. 26...41 = right-hand traffic (counterclockwise), 42...57 = left-hand.
        if (26...57).contains(code) {
            let clockwise = code >= 42
            let section = code - (clockwise ? 41 : 25)
            let travel = Double(section) * 22.5
            title = "Roundabout Exit, \(travel.formatted(.number.precision(.fractionLength(0...1))))°"
            form = .roundabout(travel: travel, clockwise: clockwise)
            return
        }
        switch code {
        case 2: (title, form) = ("Straight Ahead", .turn(0))
        case 3: (title, form) = ("U-Turn Right", .uturn(left: false))
        case 4: (title, form) = ("U-Turn Left", .uturn(left: true))
        case 5: (title, form) = ("Keep Right", .fork(32))
        case 6: (title, form) = ("Slight Right", .turn(45))
        case 7: (title, form) = ("Turn Right", .turn(90))
        case 8: (title, form) = ("Sharp Right", .turn(135))
        case 9: (title, form) = ("Keep Middle", .fork(0))
        case 10: (title, form) = ("Keep Left", .fork(-32))
        case 11: (title, form) = ("Slight Left", .turn(-45))
        case 12: (title, form) = ("Turn Left", .turn(-90))
        case 13: (title, form) = ("Sharp Left", .turn(-135))
        case 14: (title, form) = ("Join Highway, Right Lane", .join(left: false))
        case 15: (title, form) = ("Join Highway, Left Lane", .join(left: true))
        case 16: (title, form) = ("Exit Highway Right", .leave(left: false))
        case 17: (title, form) = ("Exit Highway Left", .leave(left: true))
        case 18: (title, form) = ("Highway, Keep Right", .fork(32))
        case 19: (title, form) = ("Highway, Keep Left", .fork(-32))
        case 20: (title, form) = ("Start", .symbol("flag.fill"))
        case 21: (title, form) = ("Destination", .symbol("flag.checkered"))
        case 22: (title, form) = ("Ferry", .symbol("ferry.fill"))
        case 23: (title, form) = ("Pass Station", .symbol("tram.fill"))
        case 24: (title, form) = ("Head To", .symbol("location.north.fill"))
        case 25: (title, form) = ("Change Line", .symbol("arrow.left.arrow.right"))
        default: (title, form) = ("No Icon", .symbol("questionmark"))
        }
    }
}

/// One family of maneuver arrows drawn from geometry, so every angle and roundabout exit is distinct.
struct TurnGlyph: View {
    let icon: TurnIcon

    var body: some View {
        let look = IconAppearance(icon)
        Group {
            if case .symbol(let name) = look.form {
                Image(systemName: name).resizable().scaledToFit().fontWeight(.semibold).padding(6)
            } else {
                Canvas { context, size in
                    Self.draw(look.form, in: &context, size: size)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(look.title)
    }

    private static func draw(_ form: IconAppearance.Form, in context: inout GraphicsContext, size: CGSize) {
        let u = min(size.width, size.height) / 100
        let ink = GraphicsContext.Shading.foreground
        var scale = 1.0 // roundabouts pack more in, so they use a lighter weight
        var line: StrokeStyle { StrokeStyle(lineWidth: 11 * scale * u, lineCap: .round, lineJoin: .round) }
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * u, y: y * u) }

        func stroke(_ path: Path, faint: Bool = false) {
            var c = context
            if faint { c.opacity = 0.3 }
            c.stroke(path, with: ink, style: line)
        }
        /// Solid arrowhead whose base is centred on `at`. `angle` is clockwise from up.
        func head(_ at: CGPoint, _ angle: Double) {
            var tip = Path()
            tip.move(to: CGPoint(x: 0, y: -21 * u))
            tip.addLine(to: CGPoint(x: 17 * u, y: 3 * u))
            tip.addLine(to: CGPoint(x: -17 * u, y: 3 * u))
            tip.closeSubpath()
            let moved = tip.applying(CGAffineTransform(scaleX: scale, y: scale))
                .applying(CGAffineTransform(rotationAngle: angle * .pi / 180))
                .applying(CGAffineTransform(translationX: at.x, y: at.y))
            context.fill(moved, with: ink)
            context.stroke(moved, with: ink, style: StrokeStyle(lineWidth: 4 * u, lineJoin: .round))
        }
        func along(_ from: CGPoint, _ angle: Double, _ length: Double) -> CGPoint {
            CGPoint(x: from.x + sin(angle * .pi / 180) * length * u, y: from.y - cos(angle * .pi / 180) * length * u)
        }
        func path(_ points: CGPoint...) -> Path {
            var path = Path(); path.addLines(points); return path
        }

        switch form {
        case .turn(let angle):
            let side = angle == 0 ? 0.0 : (angle > 0 ? -1 : 1)
            let sharpness = abs(angle)
            // Offsets keep each arrow optically centred in its square.
            let x = 50 + side * (sharpness > 45 ? 25 : 17)
            let bend = angle == 0 ? p(50, 60) : p(x, sharpness > 90 ? 24 : sharpness > 45 ? 38 : 50)
            let end = along(bend, angle, angle == 0 ? 28 : 34)
            var route = Path()
            route.move(to: p(x, 88))
            route.addArc(tangent1End: bend, tangent2End: end, radius: (angle == 0 ? 0 : 8) * u)
            route.addLine(to: end)
            stroke(route); head(end, angle)

        case .uturn(let left):
            func x(_ v: Double) -> Double { left ? 100 - v : v }
            var route = Path()
            route.move(to: p(x(30), 92))
            route.addLine(to: p(x(30), 38))
            route.addArc(center: p(50, 38), radius: 20 * u, startAngle: .degrees(left ? 0 : 180),
                         endAngle: .degrees(left ? 180 : 0), clockwise: left)
            route.addLine(to: p(x(70), 60))
            stroke(route); head(p(x(70), 60), 180)

        case .fork(let angle):
            let split = p(50, 62)
            for other in [-32.0, 0, 32] where other != angle && (angle == 0 || other == -angle) {
                stroke(path(split, along(split, other, 46)), faint: true)
            }
            let end = along(split, angle, 32)
            stroke(path(p(50, 92), split, end)); head(end, angle)

        case .join(let left):
            func x(_ v: Double) -> Double { left ? 100 - v : v }
            stroke(path(p(x(42), 92), p(x(42), 60)), faint: true)
            var route = Path()
            route.move(to: p(x(78), 92))
            route.addCurve(to: p(x(42), 48), control1: p(x(78), 68), control2: p(x(42), 72))
            route.addLine(to: p(x(42), 34))
            stroke(route); head(p(x(42), 34), 0)

        case .leave(let left):
            func x(_ v: Double) -> Double { left ? 100 - v : v }
            stroke(path(p(x(34), 66), p(x(34), 12)), faint: true)
            let end = p(x(68), 36)
            var route = Path()
            route.move(to: p(x(34), 92))
            route.addLine(to: p(x(34), 74))
            route.addQuadCurve(to: end, control: p(x(36), 56))
            stroke(route); head(end, left ? -48 : 48)

        case .roundabout(let travel, let clockwise):
            // Enter from the bottom; travel is measured around the ring from there.
            scale = 0.78
            let centre = p(50, 50), radius = 20.0
            func on(_ degrees: Double, _ r: Double) -> CGPoint {
                let a = degrees * .pi / 180, s = clockwise ? -1.0 : 1
                return CGPoint(x: centre.x + s * sin(a) * r * u, y: centre.y + cos(a) * r * u)
            }
            stroke(Path(ellipseIn: CGRect(x: centre.x - radius * u, y: centre.y - radius * u,
                                          width: 2 * radius * u, height: 2 * radius * u)), faint: true)
            var route = Path()
            route.move(to: p(50, 95))
            for step in 0...48 { route.addLine(to: on(travel * Double(step) / 48, radius)) }
            route.addLine(to: on(travel, radius + 13))
            stroke(route)
            head(on(travel, radius + 14), clockwise ? 180 + travel : 180 - travel)

        case .symbol:
            break
        }
    }
}
