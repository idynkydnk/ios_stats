import Foundation

@main
struct GameLocationTests {
    static func main() throws {
        let catalog = try JSONDecoder().decode(SiteGameLocationLabel.self,
            from: Data(contentsOf: URL(fileURLWithPath: "stats/stats/game_locations.json")))
        let park = "Forest Park, Gainesville, Florida, USA"
        let uvs = "University Village South, Gainesville, Florida, USA"
        let town = "Gainesville, Florida, USA"
        let swanson = "Swanson Beach Volleyball Complex, San Luis Obispo, California, USA"
        precondition(catalog.nearby(latitude: 35.29836, longitude: -120.65835, accuracy: 10)?.label == swanson)
        precondition(catalog.nearby(latitude: 35.29724, longitude: -120.65957, accuracy: 10) == nil)
        precondition(catalog.nearby(latitude: 35.29836, longitude: -120.65835, accuracy: 51) == nil)
        precondition(catalog.needsVenue(town))
        precondition(catalog.needsVenue(""))
        precondition(catalog.needsVenue("Gainesville"))
        precondition(!catalog.needsVenue(uvs))
        precondition(!catalog.needsVenue("UVS"))
        precondition(catalog.normalized("UVS Sand Volleyball Courts") == uvs)
        precondition(catalog.normalized("University Village South Sand Volleyball Courts") == uvs)
        precondition(catalog.nearby(latitude: 29.63794, longitude: -82.36998, accuracy: 10)?.label == uvs)
        precondition(catalog.nearby(latitude: 29.63794, longitude: -82.36998, accuracy: 100) == nil)
        precondition(catalog.venueChoices(for: "", recent: []) == [])
        precondition(catalog.venueChoices(for: "", recent: [town]) == [park, uvs])
        precondition(catalog.venueChoices(for: "Gainesville", recent: []) == [park, uvs])
        precondition(catalog.venueChoices(for: "", recent: ["Gainesville"]) == [park, uvs])
        precondition(catalog.venueChoices(for: "Gainesville, FL", recent: []) == [park, uvs])
        precondition(catalog.venueChoices(for: "Gainesville, GA", recent: []) == [])
        precondition(catalog.venueChoices(for: town, recent: ["TK", uvs, "UVS", town]) == [uvs, park])
        precondition(catalog.venueChoices(for: uvs, recent: [town]) == [park])
        let beach = "Frenchy's Rockaway Grill, Clearwater, Florida, USA"
        let crest = "Crest Lake Park, Clearwater, Florida, USA"
        let chris = "Chris’ Beachside Bar, St. Pete Beach, Florida, USA"
        precondition(catalog.normalized("Crest Lake") == crest)
        precondition(catalog.normalized("Chris' Bar") == chris)
        precondition(catalog.nearby(latitude: 27.72020, longitude: -82.74110, accuracy: 12)?.label == chris)
        precondition(catalog.nearby(latitude: 27.96522, longitude: -82.77330, accuracy: 12)?.label == crest)
        precondition(catalog.nearby(latitude: 27.96501, longitude: -82.77373, accuracy: 12)?.label == crest)
        let tk = "TK, Hermosa Beach, California, USA"
        let eighth = "8th Street, Hermosa Beach, California, USA"
        let oldEighth = "8th Street Courts, Hermosa Beach, California, USA"
        precondition(catalog.matches(eighth, scope: oldEighth))
        precondition(catalog.matches(oldEighth, scope: eighth))
        let choices = catalog.venueChoices(for: "Hermosa Beach, CA", recent: [oldEighth, eighth])
        precondition(choices.first == eighth && !choices.contains(oldEighth))
        let kelly = "Kelly Courts, Hermosa Beach, California, USA"
        let marine = "Marine Ave, Manhattan Beach, California, USA"
        let wecksteins = "Wecksteins’ House, Redondo Beach, California, USA"
        for (raw, label) in [
            ("", ""), ("forest park", park), ("Abby Wambach Park, Gainesville, FL, US", park),
            ("Clearwater, Florida", beach), ("Clearwater Beach, Florida", beach),
            ("—, Clearwater, FL, USA", "Clearwater, Florida, USA"),
            ("Dunedin, Florida", "The Oasis, Dunedin, Florida, USA"),
            ("Clearwater Beach", beach), ("Clearwater Beach, Clearwater, Florida, United States", beach),
            ("—, —, New Jersey, United States", "New Jersey, USA"),
            ("The Oasis", "The Oasis, Dunedin, Florida, USA"),
            ("tk", tk), ("1st Street, Hermosa Beach, CA", tk),
            ("8th Street", eighth), ("8th Street Courts", eighth), (oldEighth, eighth),
            ("8th Street Courts, Manhattan Beach, CA", "8th Street Courts, Manhattan Beach, California, USA"),
            ("Kelly", kelly), ("Kelly Courts — Basketball Courts", kelly), ("Kelly Courts, Hermosa Beach, CA", kelly),
            ("Marine Avenue Courts", marine), ("Marine Ave, Manhattan Beach", marine),
            ("Wecksteins' House", wecksteins), ("Wecksteins House, Redondo Beach, CA", wecksteins),
            ("Redondo Beach, CA", "Redondo Beach, California, USA"),
            ("1st Street, Manhattan Beach, CA", "1st Street, Manhattan Beach, California, USA"),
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
        for (lat, lon, label) in [
            (33.84122, -118.33932, "South Bay Table Tennis, Torrance, California, USA"),
            (33.85380, -118.39881, tk), (33.85414, -118.39912, tk),
            (33.85910, -118.40110, eighth),
            (33.86202, -118.39504, kelly),
            (33.86210, -118.40209, "Hermosa Beach Pier, Hermosa Beach, California, USA"),
            (33.88350, -118.41200, "Manhattan Beach Pier, Manhattan Beach, California, USA"),
            (33.89162, -118.41645, marine), (33.89302, -118.41695, marine)
        ] {
            precondition(catalog.nearby(latitude: lat, longitude: lon, accuracy: 12)?.label == label)
        }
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
        let redondo = catalog.venues.first { $0.label == wecksteins }!
        precondition(redondo.bounds == nil && redondo.lookupArea == nil)
        let region = redondo.neighborhood!
        let lat = (region[0] + region[2]) / 2
        let lon = (region[1] + region[3]) / 2
        precondition(catalog.nearby(latitude: lat, longitude: lon, accuracy: 100)?.label == wecksteins)
        precondition(catalog.lookupCell(latitude: lat, longitude: lon, accuracy: 10) == nil)
        precondition(catalog.nearby(latitude: lat, longitude: region[3], accuracy: 10) == nil)
        precondition(catalog.nearby(latitude: lat, longitude: lon, accuracy: 151) == nil)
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
