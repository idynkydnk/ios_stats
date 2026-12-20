import Foundation

@main
struct SharedLinkTests {
    static func main() {
        let origin = URL(string: "https://idynkydnk.pythonanywhere.com")!
        let cases: [(String, SiteSharedLink.Destination)] = [
            ("/", .page("Stats")),
            ("/stats", .page("Stats")),
            ("/stats/2026/2026-12-18/", .page("Stats")),
            ("/stats/All%20years/?view=.token.a&division=women&start_date=2026-01-01&end_date=2026-02-01&location=A%20%26%20B#standings", .page("Stats")),
            ("/games/2026/?page=4&view=signed&missing=1", .page("Games")),
            ("/player/2026/Jos%C3%A9%20Jr./?view=abc", .page("José Jr.")),
            ("/vollis_player/2026/Lee/?format=Ping%20pong", .page("Lee")),
            ("/vollis_stats/?format=Pickleball", .page("Stats")),
            ("/vollis_games/2026/?format=Vollis", .page("Games")),
            ("/other_games/All%20years/Hearts/?a=1&a=2", .page("Games")),
            ("/other_stats/2026/", .page("Stats")),
            ("/other_player/2026/Lee/", .page("Lee")),
            ("/volleyball_stats/2026/", .page("Stats")),
            ("/volleyball_player/2026/Lee", .page("Lee")),
            ("/game_name_stats/Hearts/2026/", .page("Stats")),
            ("/single_game_stats/Chess/", .page("Stats")),
            ("/player_game_stats/2026/Chess/Lee/", .page("Lee")),
            ("/recap/abc_-123/?published=1&v=11", .page("AI Recap")),
            ("/flyer/123-xy", .page("Flyer")),
            ("/season/s/z_123/?group=doubles%3Aopen&player=Alex&preview=3", .page("Season")),
            ("/seasons/abc/", .page("Season")),
            ("/ai-recaps/", .recaps), ("/ai-recaps/?page=4", .page("AI Recaps")),
            ("/flyers/", .flyers), ("/seasons/", .seasons),
            ("/player_list/", .players), ("/ai_summary/", .summary), ("/tournaments/", .tournaments)
        ]
        for (path, expected) in cases {
            let url = URL(string: origin.absoluteString + path)!
            guard let link = SiteSharedLink(url, origin: origin) else { fatalError(path) }
            precondition(link.destination == expected, path)
            precondition(link.url.absoluteString == url.absoluteString, path)
            precondition(link.requiresSignIn == [.players, .summary, .tournaments].contains(expected))
            precondition(SiteSharedLink(url, origin: origin)?.id != link.id)
        }
        let blocked = [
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
        print("Passed \(cases.count) shared destinations and \(blocked.count) excluded URLs.")
    }
}
