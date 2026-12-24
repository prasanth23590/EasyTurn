import Foundation
import BccuKit

/// Text as the dash can show it: printable ASCII, short fields.
public enum DashText {

    /// 10 m steps under 200 m, 50 m steps to 1 km, then 0.1 km, then whole km from 100 km. Rounds down, so the
    /// number never says there is more road left than there is.
    public static func distance(_ metres: Double) -> String {
        let m = max(0, metres)
        switch m {
        case ..<200: return "\(Int(m / 10) * 10) m"
        case ..<1000: return "\(Int(m / 50) * 50) m"
        case ..<100_000:
            let tenths = Int(m / 100)
            return "\(tenths / 10).\(tenths % 10) km"
        default: return "\(Int(m / 1000)) km"
        }
    }

    /// Arrival time on the 24-hour clock the dash uses.
    public static func arrival(in seconds: Double, now: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: now.addingTimeInterval(max(0, seconds)))
        let h = c.hour ?? 0, m = c.minute ?? 0
        return (h < 10 ? "0" : "") + "\(h):" + (m < 10 ? "0" : "") + "\(m)"
    }

    private static let short = [
        "Road": "Rd", "Street": "St", "Highway": "Hwy", "Avenue": "Ave", "Expressway": "Expy", "Junction": "Jn",
        "Boulevard": "Blvd", "Circle": "Cir", "International": "Intl", "National": "Natl", "Layout": "Lyt", "Cross": "Crs",
    ]

    /// ASCII, abbreviated only when it would not fit the dash's 32 characters. Never empty for non-empty input.
    public static func road(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2013}", with: "-")
        var s = BccuPayload.asciiClean(folded).trimmingCharacters(in: CharacterSet(charactersIn: " ,;-"))
        if !s.contains(where: { $0.isLetter || $0.isNumber }) { return "" }
        if s.count > BccuPayload.turnRoadMax {
            s = s.split(separator: " ").map { short[String($0)] ?? String($0) }.joined(separator: " ")
        }
        return s
    }
}
