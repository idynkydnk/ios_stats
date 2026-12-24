import Foundation

/// Same catalog and location order as the website. Available offline for saved games.
nonisolated struct SiteGameLocationLabel: Decodable {
    struct Venue: Decodable {
        let place: String
        let town: String
        let state: String
        let aliases: [String]
        let bounds: [Double]?

        var label: String { [place, town, state, "USA"].joined(separator: ", ") }
    }

    let venues: [Venue]
    let states: [String: String]
    static let shared: SiteGameLocationLabel = {
        guard let url = Bundle.main.url(forResource: "game_locations", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Self.self, from: data) else {
            return Self(venues: [], states: [:])
        }
        return catalog
    }()

    func nearby(latitude: Double, longitude: Double, accuracy: Double) -> String? {
        guard (0...50).contains(accuracy) else { return nil }
        return venues.first { venue in
            guard let b = venue.bounds, b.count == 4 else { return false }
            return (b[0]...b[2]).contains(latitude) && (b[1]...b[3]).contains(longitude)
        }?.label
    }

    private func stateName(_ value: String) -> String? {
        states[value.uppercased()] ?? states.values.first { $0.caseInsensitiveCompare(value) == .orderedSame }
    }

    private func isUS(_ value: String) -> Bool {
        ["us", "usa", "united states", "united states of america"].contains(value.lowercased().replacingOccurrences(of: ".", with: ""))
    }

    func normalized(_ raw: String, historical: Bool = true) -> String {
        var parts = raw.components(separatedBy: ",").map {
            let text = $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return ["—", "-"].contains(text) ? "" : text
        }
        guard parts.contains(where: { !$0.isEmpty }) else { return "" }
        if parts.count > 4 {
            parts = [parts.dropLast(3).joined(separator: " / ")] + parts.suffix(3)
        }
        if parts.count < 4, let last = parts.last, let state = stateName(last) {
            parts = Array(repeating: "", count: 3 - parts.count) + parts + ["USA"]
            if historical && parts[0].isEmpty && state == "Florida" {
                switch parts[1].lowercased() {
                case "clearwater": parts[0] = "Clearwater Beach"
                case "dunedin": parts[0] = "The Oasis"
                default: break
                }
            }
        } else if parts.count < 4, let last = parts.last, isUS(last) {
            parts = Array(repeating: "", count: 4 - parts.count) + parts
        }
        while parts.count < 4 { parts.append("") }
        if isUS(parts[3]) || (parts[3].isEmpty && stateName(parts[2]) != nil) {
            parts[3] = "USA"
            parts[2] = stateName(parts[2]) ?? parts[2]
            if ["st. pete", "st pete", "st petersburg"].contains(parts[1].lowercased()) {
                parts[1] = "St. Petersburg"
            }
            if parts[1].lowercased() == "clearwater beach" && parts[2] == "Florida" {
                if parts[0].isEmpty { parts[0] = "Clearwater Beach" }
                parts[1] = "Clearwater"
            }
        }
        for venue in venues where ([venue.place] + venue.aliases).contains(where: { $0.caseInsensitiveCompare(parts[0]) == .orderedSame }) {
            if zip(parts.dropFirst(), [venue.town, venue.state, "USA"]).allSatisfy({
                $0.0.isEmpty || $0.0.caseInsensitiveCompare($0.1) == .orderedSame
            }) { return venue.label }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func matches(_ location: String, scope: String) -> Bool {
        let value = normalized(location).lowercased()
        let selected = normalized(scope, historical: false).lowercased()
        return value == selected || value.hasSuffix(", " + selected)
    }

    func detected(areas: [String], town: String?, state: String?, country: String?, accuracy: Double) -> String? {
        guard let town, !town.isEmpty, let country, !country.isEmpty else { return nil }
        // A placemark's name can be a home address. Only suggest recreational points of interest.
        let place = accuracy <= 50 ? areas.first { name in
            if venues.contains(where: { venue in
                venue.town.caseInsensitiveCompare(town) == .orderedSame &&
                    venue.state == stateName(state ?? "") && isUS(country) &&
                    ([venue.place] + venue.aliases).contains { $0.caseInsensitiveCompare(name) == .orderedSame }
            }) { return true }
            let words = name.lowercased().split { !$0.isLetter }
            return !Set(words).isDisjoint(with: ["beach", "park", "courts", "court", "gym", "volleyball", "stadium", "sports"])
                && name.first?.isNumber != true
        } : nil
        let label = [place ?? "", town, state ?? "", country]
            .map { $0.replacingOccurrences(of: ",", with: " ") }.joined(separator: ", ")
        let result = normalized(label)
        return result.count <= 160 ? result : nil
    }
}
