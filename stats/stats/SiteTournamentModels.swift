import Foundation

struct TournamentDirectory: Decodable {
    struct Entry: Decodable, Identifiable {
        let id, name, day, location: String
        let played: Int
    }
    let events: [Entry]
    let preset: [String]
}

struct TournamentCard: Decodable, Identifiable {
    struct Match: Decodable, Identifiable {
        let key, title, comment: String
        let round, net: Int
        let gameId, a, b: Int?
        let left, right: [String]
        var id: String { key }
        var heading: String { "Round \(round) · Net \(net) · \(title)" }
    }
    struct Player: Decodable, Identifiable {
        let name: String
        let pool: String?
        let wins, losses, plus, against, diff: Int
        let drawn: Bool?
        var id: String { name }
    }
    struct Pool: Decodable, Identifiable {
        let name: String
        let net: Int
        let stats: [Player]
        var id: String { name }
    }
    struct Pick: Decodable, Identifiable {
        let number: Int
        let captain: String
        let partner: String?
        let choices: [String]
        var id: Int { number }
    }
    struct Place: Decodable, Identifiable {
        let rank, number: Int
        let team: [String]
        var id: Int { rank }
    }

    let id, name, location, day, stage, schedule: String
    let played, buyIn, prize, pot, version: Int
    let ready, complete, locked, revised: Bool
    let champions, players: [String]
    let division: String
    let pools: [Pool]
    let draft: [Pick]
    let games: [Match]
    let order, playoffs, overall: [Player]
    let places: [Place]

    var recapIDs: [String]? {
        let ids = games.compactMap(\.gameId)
        guard complete, ids.count == 10, Set(ids).count == 10 else { return nil }
        return ids.map(String.init)
    }
}
