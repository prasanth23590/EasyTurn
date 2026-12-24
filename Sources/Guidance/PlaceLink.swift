import Foundation

/// A place shared from Google Maps, Waze or Apple Maps, as far as the link itself reveals it.
public enum PlaceLink: Equatable, Sendable {
    case place(GeoPoint, name: String?)
    /// Only a name or address: look it up. `near` is the neighbourhood, if the link gives it away.
    case search(String, near: GeoPoint? = nil)
    /// A short link. Follow its redirects, then parse the final address.
    case follow(URL)

    /// `text` is whatever the share sheet or clipboard gave: often a name, an address and a link.
    public static func parse(_ text: String) -> PlaceLink? {
        for word in text.split(whereSeparator: { $0.isWhitespace || $0 == "<" || $0 == ">" }) {
            let candidate = String(word).trimmingCharacters(in: CharacterSet(charactersIn: "()\"',"))
            guard candidate.contains(":"), let url = URL(string: candidate), let link = parse(url) else { continue }
            return link
        }
        if let p = coordinate(text) { return .place(p, name: nil) }
        return nil
    }

    public static func parse(_ url: URL) -> PlaceLink? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let host = (parts.host ?? "").lowercased(), path = parts.path
        var query: [String: String] = [:]
        for item in parts.queryItems ?? [] {
            query[item.name] = item.value?.replacingOccurrences(of: "+", with: " ")
        }
        func first(_ keys: String...) -> String? { keys.lazy.compactMap { query[$0] }.first { !$0.isEmpty } }

        if parts.scheme == "geo" {
            let raw = url.absoluteString.dropFirst(4)
            return coordinate(first("q") ?? "").map { .place($0, name: nil) }
                ?? coordinate(String(raw.prefix { $0 != "?" && $0 != ";" })).map { .place($0, name: nil) }
        }
        guard parts.scheme == "https" || parts.scheme == "http" else { return nil }

        // Google
        if host == "maps.app.goo.gl" || host == "goo.gl" || host == "g.co" { return .follow(url) }
        if host.hasPrefix("consent.google."), let next = query["continue"].flatMap(URL.init(string:)) { return parse(next) }
        if isGoogle(host), host.hasPrefix("maps.") || path.hasPrefix("/maps") || path == "/" || path.isEmpty {
            let segments = path.split(separator: "/").map(String.init)
            func readable(_ s: String) -> String {
                (s.removingPercentEncoding ?? s).replacingOccurrences(of: "+", with: " ")
            }
            var name: String?
            if let i = segments.firstIndex(of: "place"), i + 1 < segments.count { name = readable(segments[i + 1]) }
            if let i = segments.firstIndex(of: "search"), i + 1 < segments.count { name = readable(segments[i + 1]) }
            if let i = segments.firstIndex(of: "dir") {
                // /maps/dir/<from>/<to>/@view/data: the last stop is the destination.
                name = segments[(i + 1)...].last { !$0.hasPrefix("@") && !$0.hasPrefix("data=") }.map(readable)
            }
            if let n = name, coordinate(n) != nil || n.contains("\u{B0}") { name = nil }
            // The pin itself (!3d lat !4d lng), not the @view centre. The last pair is the destination.
            if let p = pin(url.absoluteString) { return .place(p, name: name) }
            if let value = first("daddr", "destination", "q", "query") {
                if let p = coordinate(value) { return .place(p, name: name) }
                return .search(value, near: PlaceID.area(in: url.absoluteString))
            }
            if let p = segments.lazy.reversed().compactMap({ coordinate(readable($0)) }).first(where: { _ in !path.contains("/@") || name == nil }) {
                return .place(p, name: name)
            }
            if let name { return .search(name, near: PlaceID.area(in: url.absoluteString)) }
            if let view = segments.first(where: { $0.hasPrefix("@") }), let p = coordinate(String(view.dropFirst())) {
                return .place(p, name: nil)
            }
            return nil
        }

        // Waze
        if host == "waze.com" || host.hasSuffix(".waze.com") {
            for key in ["ll", "to", "latlng"] {
                if let v = query[key], let p = coordinate(v.replacingOccurrences(of: "ll.", with: "")) {
                    return .place(p, name: first("q"))
                }
            }
            if let q = first("q") { return .search(q) }
            if let p = first("h").flatMap(geohash) { return .place(p, name: nil) }
            // waze.com/ul/h<geohash>
            if let code = path.split(separator: "/").last, code.first == "h", path.contains("/ul"),
               let p = geohash(String(code.dropFirst())) { return .place(p, name: nil) }
            return path.isEmpty || path == "/" ? nil : .follow(url)
        }

        // Apple
        if host == "maps.apple.com" {
            let name = first("name", "q")
            for key in ["coordinate", "ll", "daddr", "destination"] {
                if let v = query[key], let p = coordinate(v) { return .place(p, name: name) }
            }
            return first("daddr", "destination", "address", "q").map { .search($0) }
        }
        if host == "maps.apple" { return .follow(url) }
        return nil
    }

    static func isGoogle(_ host: String) -> Bool {
        host.range(of: #"^((www|maps)\.)?google\.[a-z]{2,3}(\.[a-z]{2})?$"#, options: .regularExpression) != nil
    }

    /// "18.94,72.82" (also "18.94, 72.82", "loc:18.94,72.82"), nothing else around it except further ",15z" fields.
    static func coordinate(_ text: String) -> GeoPoint? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "loc:", with: "")
        guard let r = t.range(of: #"^[-+]?\d{1,2}(\.\d+)?\s*,\s*[-+]?\d{1,3}(\.\d+)?(?=$|,)"#, options: .regularExpression)
        else { return nil }
        let n = t[r].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        return n.count == 2 ? valid(n[0], n[1]) : nil
    }

    private static func pin(_ link: String) -> GeoPoint? {
        let s = link.removingPercentEncoding ?? link
        // Directions links write stops as !1d<lng>!2d<lat>, places as !3d<lat>!4d<lng>.
        func last(_ pattern: String) -> [Double]? {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
            guard let m = re.matches(in: s, range: NSRange(s.startIndex..., in: s)).last else { return nil }
            return (1...2).compactMap { Range(m.range(at: $0), in: s).flatMap { Double(s[$0]) } }
        }
        if s.contains("/dir/"), let v = last(#"!1d(-?\d+\.\d+)!2d(-?\d+\.\d+)"#), v.count == 2 { return valid(v[1], v[0]) }
        if let v = last(#"!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)"#), v.count == 2 { return valid(v[0], v[1]) }
        return nil
    }

    private static func valid(_ lat: Double, _ lng: Double) -> GeoPoint? {
        abs(lat) <= 90 && abs(lng) <= 180 && !(lat == 0 && lng == 0) ? GeoPoint(lat, lng) : nil
    }

    static func geohash(_ code: String) -> GeoPoint? {
        let digits = Array("0123456789bcdefghjkmnpqrstuvwxyz")
        guard code.count >= 6 else { return nil }
        var lat = (-90.0, 90.0), lng = (-180.0, 180.0), even = true
        for ch in code.lowercased() {
            guard let v = digits.firstIndex(of: ch) else { return nil }
            for bit in stride(from: 4, through: 0, by: -1) {
                let high = v >> bit & 1 == 1
                if even {
                    let mid = (lng.0 + lng.1) / 2; if high { lng.0 = mid } else { lng.1 = mid }
                } else {
                    let mid = (lat.0 + lat.1) / 2; if high { lat.0 = mid } else { lat.1 = mid }
                }
                even.toggle()
            }
        }
        return GeoPoint((lat.0 + lat.1) / 2, (lng.0 + lng.1) / 2)
    }
}
