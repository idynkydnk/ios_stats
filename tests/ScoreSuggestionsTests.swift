import Foundation

@main
struct ScoreSuggestionsTests {
    static func main() {
        func entry(_ name: String, _ type: String = "individual", winners: Int = 1, tie: Bool = false) -> SiteOtherScoreEntry {
            SiteOtherScoreEntry(gameName: name, scoreType: type, winnerCount: winners, loserCount: 1, isTie: tie)
        }
        for ping in [entry("Ping pong"), entry("  PING PONG ", "team"), entry("Ping-Pong")] {
            precondition(ping.scoresAfterPlayers)
            precondition(ping.winnerChoices([15, 11, 21]) == [11, 15, 21])
            precondition(ping.winnerChoices([]) == [11])
            precondition(ping.loserChoices(winner: nil, defaults: [21]).isEmpty)
            precondition(ping.loserChoices(winner: 11, defaults: [9, 8, 5, 10]) == [9,8,7,6,5,4,3,2,1,0])
            precondition(ping.loserChoices(winner: 15, defaults: []) == Array((0...13).reversed()))
            precondition(ping.loserChoices(winner: 2, defaults: []) == [0])
        }
        precondition(!entry("Ping pong", "none").scoresAfterPlayers)
        precondition(!entry("Ping pong", winners: 2).scoresAfterPlayers)
        precondition(!entry("Ping pong", tie: true).scoresAfterPlayers)
        let other = entry("Catan")
        precondition(!other.scoresAfterPlayers && other.winnerChoices([10]) == [10])
        precondition(other.loserChoices(winner: 11, defaults: [7, 8]) == [7, 8])
        precondition(entry("Sequence", "team").scoresAfterPlayers)
        precondition(siteWinnerScores(value: 1, defaults: [11]).contains(15))
        print("Ping pong entry order and score suggestions passed")
    }
}
