import Foundation

@main
struct GameLocationTests {
    static func main() throws {
        let catalog = try JSONDecoder().decode(SiteGameLocationLabel.self,
            from: Data(contentsOf: URL(fileURLWithPath: "stats/stats/game_locations.json")))
        let park = "Forest Park, Gainesville, Florida, USA"
        let beach = "Frenchy's Rockaway Grill, Clearwater, Florida, USA"
        for (raw, label) in [
            ("", ""), ("forest park", park), ("Abby Wambach Park, Gainesville, FL, US", park),
            ("Clearwater, Florida", beach), ("Clearwater Beach, Florida", beach),
            ("—, Clearwater, FL, USA", "Clearwater, Florida, USA"),
            ("Dunedin, Florida", "The Oasis, Dunedin, Florida, USA"),
            ("Clearwater Beach", beach), ("Clearwater Beach, Clearwater, Florida, United States", beach),
            ("—, —, New Jersey, United States", "New Jersey, USA"),
            ("The Oasis", "The Oasis, Dunedin, Florida, USA"),
            ("Forest Park, Portland, OR, USA", "Forest Park, Portland, Oregon, USA"),
            ("St. Pete, Florida", "St. Petersburg, Florida, USA"),
            ("New Jersey", "New Jersey, USA"),
            ("Bayhead Action Park, Largo, FL", "Bayhead, Largo, Florida, USA"),
            ("Club, East, London, England, United Kingdom", "Club / East, London, England, United Kingdom")
        ] {
            precondition(catalog.normalized(raw) == label, raw)
            precondition(catalog.normalized(label) == label, label)
        }
        precondition(catalog.nearby(latitude: 29.6365275, longitude: -82.39134, accuracy: 10)?.label == park)
        precondition(catalog.nearby(latitude: 29.63618, longitude: -82.39129, accuracy: 10)?.label == park)
        precondition(catalog.nearby(latitude: 29.6365275, longitude: -82.39134, accuracy: 500) == nil)
        precondition(catalog.nearby(latitude: 29.65, longitude: -82.34, accuracy: 5) == nil)
        for v in catalog.venues {
            guard let b = v.bounds else { continue }
            let lon = (b[1] + b[3]) / 2
            precondition(catalog.nearby(latitude: (b[0]+b[2])/2, longitude: lon, accuracy: 10)?.label == v.label)
            precondition(catalog.nearby(latitude: b[2]+0.0003, longitude: lon, accuracy: 10)?.label == v.label)
            precondition(catalog.nearby(latitude: b[2]+0.001, longitude: lon, accuracy: 10)?.label != v.label)
        }
        let close = SiteGameLocationLabel.Venue(place: "Close", town: "Test", state: "Florida", aliases: [],
                                                bounds: [29.649,-82.34,29.6498,-82.33], lookupArea: nil, neighborhood: nil)
        let far = SiteGameLocationLabel.Venue(place: "Far", town: "Test", state: "Florida", aliases: [],
                                              bounds: [29.6505,-82.34,29.651,-82.33], lookupArea: nil, neighborhood: nil)
        let both = SiteGameLocationLabel(venues: [far,close], states: [:])
        precondition(both.nearby(latitude: 29.65, longitude: -82.34, accuracy: 5)?.label == close.label)
        let oasis = catalog.venues.first { $0.place == "The Oasis" }!
        let box = oasis.neighborhood!
        precondition(oasis.lookupArea == nil && oasis.bounds == nil)
        let x = (box[1] + box[3]) / 2
        let y = (box[0] + box[2]) / 2
        for accuracy in [9.0, 100.0] {
            precondition(catalog.nearby(latitude: y, longitude: x, accuracy: accuracy)?.label == oasis.label)
            precondition(catalog.lookupCell(latitude: y, longitude: x, accuracy: accuracy) == nil)
        }
        precondition(catalog.nearby(latitude: box[0], longitude: box[1], accuracy: 10)?.label == oasis.label)
        precondition(catalog.nearby(latitude: box[2], longitude: x, accuracy: 10) == nil)
        precondition(catalog.nearby(latitude: y, longitude: box[3], accuracy: 10) == nil)
        precondition(catalog.nearby(latitude: y, longitude: x, accuracy: 151) == nil)
        let area = SiteGameLocationLabel.Venue(place: "Area", town: "Test", state: "Florida", aliases: [],
                                               bounds: nil, lookupArea: nil, neighborhood: [29.64,-82.35,29.66,-82.33])
        let overlap = SiteGameLocationLabel(venues: [area, close], states: [:])
        precondition(overlap.nearby(latitude: 29.65, longitude: -82.34, accuracy: 5)?.label == close.label)
        precondition(catalog.lookupCell(latitude: 29.65, longitude: -82.34, accuracy: 5) ==
                     "ad8aa1bf40807272de94d3d5e9ddd08ebb7d51f8e32a8bc88436dacca3467b1e")
        precondition(catalog.lookupCell(latitude: 29.65, longitude: -82.34, accuracy: 90) == nil)
        precondition(catalog.lookupCell(latitude: 33.86, longitude: -118.4, accuracy: 5) == nil)
        precondition(catalog.privateLabel("The Oasis", latitude: 29.65, longitude: -82.34) == nil)
        precondition(catalog.privateLabel("Dan’s House", latitude: 29.65, longitude: -82.34) ==
                     "Dan’s House, Gainesville, Florida, USA")
        precondition(catalog.normalized("Dan's House, Gainesville") == "Dan’s House, Gainesville, Florida, USA")
        precondition(catalog.matches("Clearwater Beach", scope: "Clearwater, Florida, USA"))
        precondition(catalog.matches(beach, scope: "Florida, USA"))
        precondition(catalog.matches(park, scope: "Gainesville, Florida, USA"))
        precondition(!catalog.matches(park, scope: "ville, Florida, USA"))
        precondition(!catalog.matches(park, scope: "Clearwater, Florida, USA"))
        precondition(catalog.detected(areas: ["Frenchy's Rockaway Grill"], town: "Clearwater", state: "FL", country: "US", accuracy: 8) == beach)
        precondition(catalog.detected(areas: [], town: "Clearwater", state: "FL", country: "US", accuracy: 8) == "Clearwater, Florida, USA")
        precondition(catalog.nearby(latitude: 27.98346, longitude: -82.82822, accuracy: 10)?.label == beach)
        let areas = ["Abby Wambach Park"]
        precondition(catalog.detected(areas: areas, town: "Gainesville", state: "FL", country: "US", accuracy: 10) == park)
        for area in ["123 Park Road", "Private Residence", "Hardware Store"] {
            precondition(catalog.detected(areas: [area], town: "Gainesville", state: "FL", country: "US", accuracy: 10)
                         == "Gainesville, Florida, USA")
        }
        precondition(catalog.detected(areas: areas, town: nil, state: nil, country: nil, accuracy: 8) == nil)
        print("Game formatting, public court detection, and safe fallback tests passed.")
    }
}
