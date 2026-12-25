import Foundation

@main
struct SharedLinkTests {
    static func main() {
        let origin = URL(string: "https://idynkydnk.pythonanywhere.com")!
        func link(_ path: String) -> SiteSharedLink {
            let url = URL(string: origin.absoluteString + path)!
            guard let item = SiteSharedLink(url, origin: origin) else { fatalError(path) }
            precondition(item.url.absoluteString == url.absoluteString, path)
            precondition(SiteSharedLink(url, origin: origin)?.id != item.id)
            return item
        }
        let browse: [(String, SiteSharedStats.Screen, SiteSharedStats.Family, String)] = [
            ("/", .standings, .doubles, ""),
            ("/stats", .standings, .doubles, ""),
            ("/stats/2026/2026-12-18/", .standings, .doubles, ""),
            ("/stats/All%20years/?view=.token.a&division=women&start_date=2026-01-01&end_date=2026-02-01&location=A%20%26%20B#standings", .standings, .doubles, ""),
            ("/games/2026/?page=4&view=signed&missing=1", .games, .doubles, ""),
            ("/player/2026/Jos%C3%A9%20Jr./?view=abc", .player("José Jr."), .doubles, ""),
            ("/vollis_player/2026/Lee/?format=Ping%20pong", .player("Lee"), .vollis, "Ping pong"),
            ("/vollis_stats/?format=Pickleball", .standings, .vollis, "Pickleball"),
            ("/vollis_games/2026/?format=Vollis", .games, .vollis, "Vollis"),
            ("/other_games/All%20years/Hearts/?a=1&a=2", .games, .other, "Hearts"),
            ("/other_stats/2026/", .standings, .other, ""),
            ("/other_stats/2026/?category=Basketball&view=abc", .standings, .other, ""),
            ("/other_stats/2026/?category=Basketball&player=Lee&view=abc", .player("Lee"), .other, ""),
            ("/other_player/2026/Lee/", .player("Lee"), .other, ""),
            ("/volleyball_stats/2026/", .standings, .volleyball, ""),
            ("/volleyball_player/2026/Lee", .player("Lee"), .volleyball, ""),
            ("/game_name_stats/Hearts/2026/", .standings, .other, "Hearts"),
            ("/single_game_stats/Chess/", .standings, .other, "Chess"),
            ("/player_game_stats/2026/Chess/Lee/", .player("Lee"), .other, "Chess")
        ]
        for (path, screen, family, game) in browse {
            let item = link(path)
            guard let selection = item.stats else { fatalError(path) }
            precondition(!item.requiresSignIn && selection.screen == screen && selection.family == family && selection.game == game, path)
            let url = selection.playerURL(name: "Zoë & Ann + A", year: selection.year)!
            let child = SiteSharedLink(url, origin: origin)!.stats!
            precondition(child.screen == .player("Zoë & Ann + A"), path)
            precondition(child.year == selection.year && child.family == family && child.selection == selection.selection, path)
        }
        let player = link("/player/2026/Kyle%20Thomson/?division=women&view=.a.b&view=wrong&location=Gym+A%2BB&start_date=2026-01-01&end_date=2026-01-31&owned=1&since=bad").stats!
        precondition(player.year == "All years")
        precondition(player.selection == ["division":"women", "view":".a.b", "location":"Gym A+B", "start_date":"2026-01-01", "end_date":"2026-01-31"])
        precondition(player.playerURL(name: "Kyle Thomson", year: player.year) == player.url)
        let next = SiteSharedLink(player.playerURL(name: "Ann", year: player.year)!, origin: origin)!.stats!
        precondition(next.selection == player.selection)
        let page = next.apiQuery(["year":"2026", "game_limit":"30", "game_offset":"60"])
        precondition(page["year"] == "All years" && page["game_offset"] == "60" && page["game_limit"] == "30")
        precondition(page["shared_link"] == "1" && page["view"] == ".a.b" && page["division"] == "women")
        precondition(page["since"] == nil && page["owned"] == nil)
        let games = link("/games/2025/?page=4&q=Ann+Lee&view=&missing=1").stats!
        precondition(games.search == "Ann Lee" && games.offset == 150 && games.year == "2025")
        precondition(games.selection == ["view":"", "division":"open", "missing":"1"])
        precondition(link("/games/2025/?page=9223372036854775807").stats!.offset == 0)
        precondition(link("/player/2025/Kyle?start_date=bad").stats!.selection["start_date"] == "bad")
        let cases: [(String, SiteSharedLink.Destination)] = [
            ("/2026-in-review/?view=signed", .review2026),
            ("/2026-in-review/gainesville/", .review2026),
            ("/2026-in-review/california?view=signed", .review2026),
            ("/2026-in-review/the-oasis/", .review2026),
            ("/2026-in-review/mine/", .myReview2026),
            ("/recap/abc_-123/?published=1&v=11", .recap("abc_-123")),
            ("/flyer/123-xy", .flyer("123-xy")),
            ("/season/s/z_123/?group=doubles%3Aopen&player=Alex+Jones&preview=3", .season(id: "z_123", shared: true, group: "doubles:open", player: "Alex Jones")),
            ("/seasons/abc/", .season(id: "abc", shared: false, group: nil, player: nil)),
            ("/ai-recaps/", .recaps(1)), ("/ai-recaps/?page=4", .recaps(4)),
            ("/flyers/", .flyers), ("/seasons/", .seasons),
            ("/player_list/", .players), ("/ai_summary/", .summary), ("/tournaments/", .tournaments)
        ]
        for (path, expected) in cases {
            let item = link(path)
            precondition(item.destination == expected, path)
            precondition(item.requiresSignIn == [.players, .summary, .tournaments, .myReview2026].contains(expected))
        }
        let article = link("/recap/abc_-123/?m=picture&t=11#games")
        precondition(article.destination == .recap("abc_-123") && !article.requiresSignIn)
        let playerLink = link("/player/2026/Jos%C3%A9%20Jr./?view=signed&division=women&location=Beach+Park")
        let seasonLink = link("/season/s/token/?group=doubles%3Aopen&player=Alex+Jones")
        for target in [playerLink, seasonLink, link("/stats/2026/?view=signed"), link("/games/2026/?page=4")] {
            let result = SiteSharedLink.recapResult(from: article.url, to: target.url, origin: origin)
            precondition(result?.destination == target.destination && result?.url == target.url)
        }
        for path in ["/recap/abc_-123/#player-stats", "/recap/abc_-123/#games", "/recap/abc_-123/#season-stats",
                     "/recap/abc_-123/?published=1", "/recap/abc_-123/instagram.zip", "/flyer/abc/", "/login"] {
            let target = URL(string: origin.absoluteString + path)!
            precondition(SiteSharedLink.recapResult(from: article.url, to: target, origin: origin) == nil, path)
        }
        let foreign = URL(string: "https://example.org/player/2026/Alex/")!
        precondition(SiteSharedLink.recapResult(from: article.url, to: foreign, origin: origin) == nil)
        precondition(SiteSharedLink.recapResult(from: foreign, to: playerLink.url, origin: origin) == nil)
        precondition(SiteSharedLink.recapResult(from: link("/flyer/abc/").url, to: playerLink.url, origin: origin) == nil)

        let blocked = [
            "/2026-in-review/edit/",
            "/2026-in-review/florida/", "/2026-in-review/gainesville/edit/",
            "/2026-in-review/mine/alice/", "/2026-in-review/mine/?view=signed",
            "/login", "/logout", "/admin/", "/api/doubles/stats", "/edit/2/",
            "/delete/9/", "/links", "/static/image.png", "/recap/", "/recap/x/og.jpg",
            "/recap/id/instagram.zip", "/flyer/id/download.jpg", "/season/s/x/image.png",
            "/seasons/new/", "/seasons/id/delete/", "/season/id", "/ai_summary/job/1/",
            "/recap/%2E%2E/", "/recap/id%2Fdownload", "/player/x/", "/stats//2026/",
            "/player/2026/a%5Cb/", "/recap/foo%00/", "/opt_out_ai_emails?token=abc"
        ].map { origin.absoluteString + $0 } + [
            "http://idynkydnk.pythonanywhere.com/recap/id/",
            "https://idynkydnk.pythonanywhere.com:444/recap/id/",
            "https://idynkydnk.pythonanywhere.com.example.org/recap/id/",
            "https://user@idynkydnk.pythonanywhere.com/recap/id/",
            "https://idynkydnk.pythonanywhere.com@example.org/recap/id/",
            "stats://recap/id", "file:///stats/2026/", "com.googleusercontent.apps.test:/oauth"
        ]
        for raw in blocked {
            precondition(SiteSharedLink(URL(string: raw)!, origin: origin) == nil, raw)
        }
        print("Passed \(browse.count + cases.count) shared destinations and \(blocked.count) excluded URLs.")
    }
}
