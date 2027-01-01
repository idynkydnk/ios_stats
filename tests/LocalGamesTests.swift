import Foundation

enum SitePublicLink {
    static func absolute(_ value: String?) -> URL? { value.flatMap(URL.init(string:)) }
    static func recap(_ value: String) -> URL? { nil }
}

@main
struct LocalGamesTests {
    @MainActor static func main() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let years = try decoder.decode(YearsPayload.self, from: Data("""
        {"doubles":[],"vollis":[],"other":[],"locations":["Forest Park, Gainesville, Florida, USA"],
         "location_tree":[{"label":"Florida","value":"Florida, USA","children":[
             {"label":"Gainesville","value":"Gainesville, Florida, USA","children":[
                 {"label":"Forest Park","value":"Forest Park, Gainesville, Florida, USA","children":[]}]}]}]}
        """.utf8))
        let state = years.locationTree![0]
        let city = state.children[0]
        precondition(city.children[0].value == years.locations![0])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("games.json")
        let ledger = try SiteLocalGameLedger(url: file)
        let day = SiteStatsFilters.day(Date())
        let fields: [String: Any] = ["winner1": "A", "winner2": "B", "loser1": "C", "loser2": "D", "winner_score": 21, "loser_score": 15, "game_date": day + " 12:34:56", "division": "open", "location": "Beach"]
        let first = try ledger.add(owner: "alice", kind: "doubles", fields: fields)
        let second = try ledger.add(owner: "alice", kind: "doubles", fields: fields)
        precondition(first.id != second.id && first.localID != second.localID)
        precondition(first.fields["client_game_id"] as? String == first.id)
        precondition(first.doublesGame?.winner1 == "A")
        let restored = try SiteLocalGameLedger(url: file)
        precondition(restored.games.count == 2 && restored.games[0].id == first.id)
        // Reopening Add, switching formats, and syncing must keep the original save time.
        let saved = restored.games.last!
        let savedAt = saved.savedAt!
        precondition(saved.recentLocation(for: "alice", now: savedAt) == "Beach")
        precondition(saved.recentLocation(for: "alice", now: savedAt.addingTimeInterval(3600)) == "Beach")
        precondition(saved.recentLocation(for: "alice", now: savedAt.addingTimeInterval(7199)) == "Beach")
        precondition(saved.recentLocation(for: "alice", now: savedAt.addingTimeInterval(7200)) == nil)
        precondition(saved.recentLocation(for: "alice", now: savedAt.addingTimeInterval(-1)) == nil)
        precondition(saved.recentLocation(for: "bob", now: savedAt) == nil)
        var rejectedGame = saved
        rejectedGame.needsAttention = true
        precondition(rejectedGame.recentLocation(for: "alice", now: savedAt) == nil)
        var legacy = saved
        legacy.savedAt = nil
        let legacyData = try JSONEncoder().encode(legacy)
        let oldGame = try JSONDecoder().decode(SiteLocalGame.self, from: legacyData)
        precondition(oldGame.recentLocation(for: "alice") == nil)
        var skipped = saved
        skipped.body = Data(#"{"location":""}"#.utf8)
        precondition(skipped.recentLocation(for: "alice", now: savedAt) == "")
        var selection = SiteLocalSelection(section: .doubles, year: String(day.prefix(4)))
        var projected = SiteLocalStats.doubles(nil, games: restored.games, selection: selection)!
        precondition(projected.todayGameCount == 2)
        precondition(projected.stats.first { $0.name == "A" }?.wins == 2)
        precondition(projected.stats.first { $0.name == "C" }?.losses == 2)
        precondition(projected.todayStats.first { $0.name == "B" }?.plusMinus == 12)
        // A successful POST must not subtract from an old displayed snapshot.
        try restored.acknowledge(first.id, serverID: 70)
        precondition(restored.games[0].savedAt == first.savedAt)
        projected = SiteLocalStats.doubles(nil, games: restored.games, selection: selection)!
        precondition(projected.todayGameCount == 2)
        var base = DoublesStatsPayload(syncedLocalGameIds: [first.id], year: selection.year, displayYear: selection.year, showingPreviousYear: false, minimumGames: 1, allYears: [], stats: [RankingRow(name: "A", wins: 3, losses: 1, winPct: 0.75, rating: 25)], rareStats: [], todayStats: [RankingRow(name: "A", wins: 1, losses: 0, winPct: 1)], todayGameCount: 1)
        projected = SiteLocalStats.doubles(base, games: restored.games, selection: selection)!
        precondition(projected.todayGameCount == 2)
        let a = projected.stats.first { $0.name == "A" }!
        precondition(a.wins == 4 && a.losses == 1 && a.gamesCount == 5 && a.winPct == 0.8 && a.rating == 25 && a.provisional == true)
        base.syncedLocalGameIds = [first.id, second.id]
        base.stats[0].wins = 4
        projected = SiteLocalStats.doubles(base, games: restored.games, selection: selection)!
        precondition(projected.stats[0].wins == 4)
        // Receipt after deletion suppresses an old local copy as well.
        base.stats = []; base.todayStats = []; base.todayGameCount = 0
        precondition(SiteLocalStats.doubles(base, games: restored.games, selection: selection)!.stats.isEmpty)
        selection.division = "women"
        precondition(SiteLocalStats.doubles(nil, games: restored.games, selection: selection) == nil)
        selection.division = "open"; selection.filters.location = "Park"
        precondition(SiteLocalStats.doubles(nil, games: restored.games, selection: selection) == nil)
        selection.filters.location = "Beach, —, —, —"
        precondition(selection.matches(first))
        let parkFields = fields.merging(["location": city.children[0].value]) { _, value in value }
        let park = try ledger.add(owner: "alice", kind: "doubles", fields: parkFields)
        for scope in [state.value, city.value, city.children[0].value] {
            selection.filters.location = scope
            precondition(selection.matches(park))
            precondition(!selection.matches(first))
        }
        selection.filters = SiteStatsFilters(startDay: "2000-01-01", endDay: "2000-01-02")
        precondition(!selection.matches(first))
        selection.filters = SiteStatsFilters(); selection.search = "missing player"
        precondition(!selection.matches(first))
        let tie = try ledger.add(owner: "bob", kind: "other", fields: ["winners": ["P"], "losers": ["Q"], "is_tie": true, "game_type": "Board", "game_name": "Chess", "game_date": day + " 12:00:00"])
        let other = SiteLocalStats.other(nil, games: [tie], selection: SiteLocalSelection(section: .other, year: "All years"))!
        precondition(other.gameCards[0].stats.allSatisfy { $0.ties == 1 && $0.wins == 0 && $0.losses == 0 && $0.gamesCount == 1 })
        precondition(tie.otherGame?.displayWinners == ["P"])
        // A new individual result belongs on Stats immediately, without changing doubles.
        let ping = try ledger.add(owner: "alice", kind: "other", fields: [
            "game_name": "Ping pong", "game_date": day + " 12:30:00", "location": "Garage",
            "winners": ["A"], "losers": ["B"], "score_type": "individual",
            "winner_scores": ["11"], "loser_scores": ["9"]
        ])
        let home = SiteLocalSelection(section: .doubles, year: String(day.prefix(4)))
        let onlyPing = SiteLocalStats.doubles(nil, games: [ping], selection: home)!
        precondition(onlyPing.todayGameCount == 0 && onlyPing.todayStats.isEmpty && onlyPing.stats.isEmpty)
        let block = onlyPing.todayStatsByGame!.first!
        precondition(block.gameName == "Ping pong" && block.gameCount == 1)
        precondition(block.stats.first { $0.name == "A" }?.plusMinus == 2)
        precondition(block.stats.first { $0.name == "B" }?.plusMinus == -2)
        // A refreshed home response includes this receipt and its separate daily table.
        let homeResponse = """
        {"year":"2026","display_year":"2026","showing_previous_year":false,"minimum_games":1,
         "all_years":[],"stats":[],"rare_stats":[],"today_stats":[],"today_game_count":0,
         "synced_local_game_ids":["\(ping.id)"],"today_stats_by_game":[{"game_name":"Ping pong","game_count":1,
           "stats":[{"name":"A","wins":1,"losses":0,"win_pct":1,"plus_minus":2},
                    {"name":"B","wins":0,"losses":1,"win_pct":0,"plus_minus":-2}]}]}
        """
        let homeDecoder = JSONDecoder()
        homeDecoder.keyDecodingStrategy = .convertFromSnakeCase
        let synced = try homeDecoder.decode(DoublesStatsPayload.self, from: Data(homeResponse.utf8))
        let mixed = SiteLocalStats.doubles(synced, games: [first, ping], selection: home)!
        precondition(mixed.todayGameCount == 1 && mixed.todayStatsByGame?.first?.gameCount == 1)
        precondition(mixed.todayStats.first { $0.name == "A" }?.plusMinus == 6)
        let secondPing = try ledger.add(owner: "alice", kind: "other", fields: [
            "game_name": "Ping pong", "game_date": day, "winners": ["B"], "losers": ["A"],
            "winner_score": 11, "loser_score": 0
        ])
        let combined = SiteLocalStats.doubles(synced, games: [ping, secondPing], selection: home)!
        precondition(combined.todayStatsByGame?.count == 1 && combined.todayStatsByGame?.first?.gameCount == 2)
        precondition(combined.todayStatsByGame?.first?.stats.first { $0.name == "A" }?.plusMinus == -9)
        var otherAccount = onlyPing
        otherAccount.includesOwnStats = false
        otherAccount.todayStatsByGame = []
        precondition(SiteLocalStats.doubles(otherAccount, games: [ping], selection: home)?.todayStatsByGame?.isEmpty == true)
        var filteredHome = home
        filteredHome.filters.location = "Beach"
        precondition(SiteLocalStats.doubles(nil, games: [ping], selection: filteredHome) == nil)
        filteredHome.filters = SiteStatsFilters(startDay: "2000-01-01", endDay: "2000-01-02")
        precondition(SiteLocalStats.doubles(nil, games: [ping], selection: filteredHome) == nil)
        let old = try ledger.add(owner: "alice", kind: "other", fields: ["game_name": "Ping pong", "game_date": "2020-11-01"])
        precondition(SiteLocalStats.doubles(nil, games: [old], selection: home) == nil)
        let singles = try ledger.add(owner: "alice", kind: "other", fields: ["winners": ["A"], "losers": ["C"], "one_on_one": true, "game_name": "No jump", "game_type": "Volleyball", "game_date": day + " 12:00:00"])
        precondition(SiteLocalStats.doubles(nil, games: [singles], selection: home) == nil)
        let v = SiteLocalStats.vollis(nil, games: [singles], selection: SiteLocalSelection(section: .vollis, year: "All years", game: "No jump"))!
        precondition(v.stats.first { $0.name == "A" }?.wins == 1)
        precondition(singles.vollisGame?.winner == "A")
        precondition(SiteLocalStats.other(nil, games: [singles], selection: SiteLocalSelection(section: .other, year: "All years")) == nil)
        // Excluding owned stats must also exclude unsynced and previously synced
        // games on the phone, even though their receipts are absent from this view.
        var foreignDoubles = base
        foreignDoubles.syncedLocalGameIds = []
        foreignDoubles.includesOwnStats = false
        foreignDoubles.stats = []; foreignDoubles.todayStats = []; foreignDoubles.todayGameCount = 0
        let ownSelection = SiteLocalSelection(section: .doubles, year: "All years")
        let excluded = SiteLocalStats.doubles(foreignDoubles, games: restored.games, selection: ownSelection)!
        precondition(excluded.stats.isEmpty && excluded.todayStats.isEmpty && excluded.todayGameCount == 0)
        precondition(SiteLocalStats.missing(restored.games, included: [], includesOwnStats: false).isEmpty)
        precondition(SiteLocalStats.missing(restored.games, included: [], includesOwnStats: true).count == 2)
        var foreignVollis = v
        foreignVollis.includesOwnStats = false
        precondition(SiteLocalStats.vollis(foreignVollis, games: [singles], selection: SiteLocalSelection(section: .vollis, year: "All years", game: "No jump"))!.stats.first?.wins == v.stats.first?.wins)
        var foreignOther = other
        foreignOther.includesOwnStats = false
        precondition(SiteLocalStats.other(foreignOther, games: [tie], selection: SiteLocalSelection(section: .other, year: "All years"))!.gameCards[0].stats[0].ties == 1)
        let gamesPage = try decoder.decode(GamesListPayload<DoublesGame>.self, from: Data("{\"games\":[],\"includes_own_stats\":false}".utf8))
        precondition(gamesPage.includesOwnStats == false)
        let player = try decoder.decode(DoublesPlayerPayload.self, from: Data("{\"includes_own_stats\":false}".utf8))
        precondition(player.includesOwnStats == false)
        // The next Add form can reuse today's setup before sync and after a restart.
        let coedFields: [String: Any] = [
            "game_name": "Coed", "game_type": "Volleyball", "score_type": "team",
            "game_date": day + " 14:00:00", "winners": ["A", "B"], "losers": ["C", "D"],
            "winner_score": 21, "loser_score": 16, "comment": "Close game"
        ]
        let coed = try ledger.add(owner: "alice", kind: "other", fields: coedFields)
        let setup = ledger.games.last?.todayOtherGameSetup
        precondition(setup?.name == "Coed" && setup?.gameType == "Volleyball")
        precondition(setup?.scoreType == "team" && setup?.winnerCount == 2 && setup?.loserCount == 2)
        try ledger.acknowledge(coed.id, serverID: 81)
        let reopened = try SiteLocalGameLedger(url: file)
        precondition(reopened.games.last?.todayOtherGameSetup?.name == "Coed")
        var rejected = coed
        rejected.needsAttention = true
        precondition(rejected.todayOtherGameSetup == nil)
        for (key, value) in ["game_date": "2020-01-01", "one_on_one": true] as [String: Any] {
            var different = coedFields
            different[key] = value
            let game = try ledger.add(owner: "alice", kind: "other", fields: different)
            precondition(game.todayOtherGameSetup == nil)
        }
        precondition(first.todayOtherGameSetup == nil)
        // Disk failure leaves the in-memory ledger untouched and fails Save.
        let blocked = dir.appendingPathComponent("not-a-directory")
        try Data().write(to: blocked)
        let failing = try SiteLocalGameLedger(url: blocked.appendingPathComponent("games.json"))
        do { try failing.add(owner: "alice", kind: "doubles", fields: fields); fatalError("Accepted a failed disk write") } catch { precondition(failing.games.isEmpty) }
        try Data("corrupt".utf8).write(to: file)
        do { _ = try SiteLocalGameLedger(url: file); fatalError("Ignored corrupt saved games") } catch { }
        let preserved = try Data(contentsOf: file)
        precondition(preserved == Data("corrupt".utf8))
        print("Local save, restart, immediate stats, snapshot reconciliation, filters, ties, and disk-failure checks passed")
    }
}
