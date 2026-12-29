import Foundation

struct TournamentDirectory: Decodable {
    struct Entry: Decodable, Identifiable {
        let id, name, day, location: String
        let played: Int
    }
    let events: [Entry]
    let preset: [String]
    let locations: [String]?
}

struct TournamentCard: Decodable, Identifiable {
    struct Match: Decodable, Identifiable {
        let key, title, comment: String
        let round, net: Int
        let gameId, a, b: Int?
        let left, right: [String]
        var id: String { key }
        var heading: String {
            switch key {
            case "semi1", "semi2": return "Semis · \(title) · Net \(net)"
            case "title": return "Finals · Net \(net)"
            case "third": return "Bronze Medal Match · Net \(net)"
            default: return "\(title) · Round \(round) · Net \(net)"
            }
        }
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
    let shareUrl: String?
    let played, buyIn, prize, pot, version: Int
    let ready, complete, locked, revised: Bool
    let champions, players: [String]
    let division: String
    let pools: [Pool]
    let draft: [Pick]
    let games: [Match]
    let addedGameId: Int?
    let order, playoffs, overall: [Player]
    let places: [Place]

    var openGames: [Match] { games.filter { $0.gameId == nil } }
    var semifinals: [Match] { games.filter { $0.round == 4 } }
    var finals: [Match] {
        // The championship stays first even when it moves to the second net.
        ["title", "third"].compactMap { key in games.first { $0.key == key } }
    }
    var phase: Int {
        if !finals.isEmpty { return 3 }
        if !semifinals.isEmpty { return 2 }
        return ready ? 1 : 0
    }

    func teamNumber(_ players: [String]) -> Int? {
        draft.first { $0.captain == players.first }?.number
    }

    func entryPlayers(pool: String, previous: [String]) -> [String] {
        var seen = Set<String>()
        var choices: [String] = []
        for game in openGames where pool.isEmpty || game.title == "Pool " + pool {
            for (winners, losers) in [(game.left, game.right), (game.right, game.left)] {
                let fits = previous.enumerated().allSatisfy { index, name in
                    let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    return typed.isEmpty || (index < 2 ? winners : losers).contains {
                        $0.caseInsensitiveCompare(typed) == .orderedSame
                    }
                }
                guard fits else { continue }
                for name in previous.count < 2 ? winners : losers where seen.insert(name).inserted {
                    choices.append(name)
                }
            }
        }
        return choices
    }

    var recapIDs: [String]? {
        let ids = games.compactMap(\.gameId)
        guard complete, ids.count == 10, Set(ids).count == 10 else { return nil }
        return ids.map(String.init)
    }
}
