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
        precondition(catalog.nearby(latitude: 29.6365275, longitude: -82.39134, accuracy: 10) == park)
        precondition(catalog.nearby(latitude: 29.63618, longitude: -82.39129, accuracy: 10) == park)
        precondition(catalog.nearby(latitude: 29.6365275, longitude: -82.39134, accuracy: 500) == nil)
        precondition(catalog.nearby(latitude: 29.65, longitude: -82.34, accuracy: 5) == nil)
        precondition(catalog.matches("Clearwater Beach", scope: "Clearwater, Florida, USA"))
        precondition(catalog.matches(beach, scope: "Florida, USA"))
        precondition(catalog.matches(park, scope: "Gainesville, Florida, USA"))
        precondition(!catalog.matches(park, scope: "ville, Florida, USA"))
        precondition(!catalog.matches(park, scope: "Clearwater, Florida, USA"))
        precondition(catalog.detected(areas: ["Frenchy's Rockaway Grill"], town: "Clearwater", state: "FL", country: "US", accuracy: 8) == beach)
        precondition(catalog.detected(areas: [], town: "Clearwater", state: "FL", country: "US", accuracy: 8) == "Clearwater, Florida, USA")
        precondition(catalog.nearby(latitude: 27.98346, longitude: -82.82822, accuracy: 10) == beach)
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
