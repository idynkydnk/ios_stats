import Foundation

@main
struct TournamentTests {
    static func main() throws {
        // Responses from the website using a separate database and synthetic players.
        struct Contract: Decodable {
            let directory: TournamentDirectory
            let initial, draft, finished: TournamentCard
        }
        let path = CommandLine.arguments.dropFirst().first ?? "tests/fixtures/tournament-contract.json"
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let sample = try decoder.decode(Contract.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let places = ["8th Street, Hermosa Beach", "Bayhead", "Forest Park"] + (1...40).map { "Club \($0)" }
        let data = try JSONSerialization.data(withJSONObject: ["events": [], "preset": [], "locations": places])
        let loaded = try decoder.decode(TournamentDirectory.self, from: data)
        precondition(loaded.locations == places)
        precondition(siteMatchingSuggestions(places, query: "") == places)
        for query in ["B", " b "] {
            let matches = siteMatchingSuggestions(places, query: query)
            precondition(matches == ["Bayhead", "8th Street, Hermosa Beach"] + Array(places.dropFirst(3)))
        }
        let card = sample.finished
        let start = sample.initial
        let game = start.openGames[0]
        let pool = String(game.title.suffix(1))
        let group = start.entryPlayers(pool: pool, previous: [])
        precondition(Set(group) == Set(game.left + game.right))
        precondition(start.entryPlayers(pool: "", previous: []).count == 8)
        precondition(Set(start.entryPlayers(pool: pool, previous: game.right.reversed())) == Set(game.left))
        precondition(sample.draft.openGames.isEmpty && card.openGames.isEmpty)
        precondition(sample.directory.events.first?.id == card.id)
        precondition(sample.initial.games.count == 6 && sample.initial.recapIDs == nil)
        precondition(sample.initial.games.allSatisfy { $0.a == nil && $0.b == nil })
        precondition(sample.draft.draft[0].choices.count == 7 && sample.draft.recapIDs == nil)
        precondition(card.recapIDs?.count == 10 && card.places[0].team == card.champions)
        precondition(card.pools.count == 2 && card.draft.count == 4)
        precondition(card.overall.allSatisfy { $0.wins + $0.losses == 5 })
        precondition(card.playoffs.allSatisfy { $0.wins + $0.losses == 2 })
        precondition(card.pot == 160 && card.prize == 80)
        precondition(card.schedule.contains("Championship") && card.schedule.contains("Third place"))
        let route = "/api/tournaments/draft/" + card.id
        precondition(SiteStatsRefreshPolicy.affectsStats(method: "POST", path: route))
        precondition(SiteStatsRefreshPolicy.affectsPlayerDetails(method: "POST", path: route))
        precondition(!SiteStatsRefreshPolicy.affectsStats(method: "GET", path: route))
        print("Tournament contract passed")
    }
}
