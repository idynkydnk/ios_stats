import Foundation

func siteWinnerScores(value: Int?, defaults: [Int]) -> [Int] {
    guard let value else { return defaults }
    let prefix = String(value)
    return Set(0...99).union(defaults)
        .filter { String($0).hasPrefix(prefix) }
        .sorted()
}

func siteLoserScores(winner: Int?) -> [Int] {
    let w = winner ?? 21
    let start = max(0, w - 2)
    return Array(stride(from: start, through: 0, by: -1))
}

/// Keep each game's saved scoring format even when the entry order differs.
struct SiteOtherScoreEntry {
    let gameName: String
    let scoreType: String
    let winnerCount: Int
    let loserCount: Int
    let isTie: Bool

    var isPingPong: Bool {
        !isTie && gameName.lowercased().filter { !$0.isWhitespace && $0 != "-" } == "pingpong"
    }

    var scoresAfterPlayers: Bool {
        scoreType == "team" || (isPingPong && scoreType == "individual" && winnerCount == 1 && loserCount == 1)
    }

    func winnerChoices(_ defaults: [Int]) -> [Int] {
        isPingPong ? [11] + defaults.filter { $0 != 11 } : defaults
    }

    func loserChoices(winner: Int?, defaults: [Int]) -> [Int] {
        guard isPingPong else { return defaults }
        return winner.map { siteLoserScores(winner: $0) } ?? []
    }
}
