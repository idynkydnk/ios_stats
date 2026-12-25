import Foundation

/// A read-only selection that lives only inside the shared navigation stack.
nonisolated struct SiteSharedStats: Equatable {
    enum Family { case doubles, vollis, other, volleyball }
    enum Screen: Equatable { case standings, games, player(String) }

    let url: URL
    let screen: Screen
    let family: Family
    let year: String
    let game: String
    let search: String
    let offset: Int
    let filters: SiteStatsFilters
    let selection: [String: String]

    init(url: URL, screen: Screen, family: Family, year: String?, game: String = "", query: [String: String]) {
        self.url = url
        self.screen = screen
        self.family = family
        self.game = game
        filters = SiteStatsFilters(startDay: query["start_date"] ?? "", endDay: query["end_date"] ?? "",
                                   location: query["location"] ?? "", missingLocation: query["missing"] == "1")
        let defaultYear = family == .doubles ? String(Calendar(identifier: .gregorian).component(.year, from: Date())) : "All years"
        self.year = year == "All" || filters.hasDates ? "All years" : year ?? defaultYear
        search = screen == .games ? query["q"] ?? "" : ""
        let page = Int(query["page"] ?? "") ?? 1
        offset = screen == .games && family == .doubles && (2...Int.max / 50).contains(page) ? (page - 1) * 50 : 0

        // Forward only browsing inputs. Even an empty view must reach the
        // server for validation, never fall back to the recipient's data.
        var values = filters.query
        // Pass incomplete dates through so the server rejects a broken link.
        values["start_date"] = query["start_date"]
        values["end_date"] = query["end_date"]
        values["view"] = query["view"]
        switch family {
        case .doubles: values["division"] = query["division"] == "women" ? "women" : "open"
        case .vollis: values["format"] = game
        case .other:
            if !game.isEmpty { values["game_name"] = game }
            if let category = query["category"], !category.isEmpty, url.path.hasPrefix("/other_stats") {
                values["category"] = category
            }
        case .volleyball: values["game_type"] = "Volleyball"
        }
        selection = values
    }

    func apiQuery(_ page: [String: String]) -> [String: String] {
        var query = page.merging(selection) { _, selected in selected }
        query["shared_link"] = "1"
        if filters.hasDates { query["year"] = "All years" }
        return query
    }

    var caption: String {
        let title: String
        switch family {
        case .doubles: title = selection["division"] == "women" ? "Women’s doubles" : "Men’s doubles"
        case .vollis: title = game.isEmpty ? "1v1" : game
        case .other: title = selection["category"] ?? (game.isEmpty ? "Other games" : game)
        case .volleyball: title = "Volleyball"
        }
        return [title, filters.hasDates ? "" : year, filters.summary].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    func playerURL(name: String, year: String) -> URL? {
        if screen == .player(name), self.year == year { return url }
        let path: [String]
        switch family {
        case .doubles: path = ["player", year, name]
        case .vollis: path = ["vollis_player", year, name]
        case .volleyball: path = ["volleyball_player", year, name]
        case .other:
            if selection["category"] != nil { path = ["other_stats", year] }
            else { path = game.isEmpty ? ["other_player", year, name] : ["player_game_stats", year, game, name] }
        }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        let encoded = path.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        parts?.percentEncodedPath = "/" + encoded.joined(separator: "/") + "/"
        parts?.fragment = nil
        var items = selection.filter { !["game_name", "game_type"].contains($0.key) }
        if selection["category"] != nil { items["player"] = name }
        parts?.queryItems = items.isEmpty ? nil : items.sorted { $0.key < $1.key }.map(URLQueryItem.init)
        if let query = parts?.percentEncodedQuery {
            parts?.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%2B")
        }
        return parts?.url
    }
}

/// Match the website's apple-app-site-association file and pass only typed
/// destinations to the app. Never use an incoming path as an API endpoint.
nonisolated struct SiteSharedLink: Identifiable, Hashable {
    enum Destination: Equatable {
        case browse(SiteSharedStats)
        case recap(String), flyer(String)
        case season(id: String, shared: Bool, group: String?, player: String?)
        case recaps(Int), flyers, seasons, summary, players, tournaments, review2026, myReview2026
    }

    let id = UUID()
    let url: URL
    let destination: Destination

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Push linked results onto the recap’s stack. Article anchors, creator
    /// tools and downloads remain in the full recap page.
    static func recapResult(from page: URL, to target: URL, origin: URL) -> Self? {
        guard case .recap = Self(page, origin: origin)?.destination,
              let link = Self(target, origin: origin) else { return nil }
        switch link.destination {
        case .browse, .season: return link
        default: return nil
        }
    }

    var stats: SiteSharedStats? {
        if case .browse(let stats) = destination { return stats }
        return nil
    }

    var requiresSignIn: Bool {
        switch destination {
        case .summary, .players, .tournaments, .myReview2026: true
        default: false
        }
    }

    init?(_ url: URL, origin: URL) {
        guard SiteWebAuthentication.isSameOrigin(url, as: origin),
              url.user == nil, url.password == nil,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              !parts.path.contains("//"), !parts.path.contains("\\"),
              !parts.path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }

        let path = parts.path.split(separator: "/").map(String.init)
        guard !path.contains("."), !path.contains("..") else { return nil }
        let section = path.first ?? ""
        // Match Flask's form decoding (including '+' and the first duplicate).
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        var query: [String: String] = [:]
        for item in parts.queryItems ?? [] where query[item.name] == nil { query[item.name] = item.value ?? "" }
        let year = path.dropFirst().first
        let format = query["format"] ?? ""
        func browse(_ screen: SiteSharedStats.Screen, _ family: SiteSharedStats.Family,
                    _ year: String?, _ game: String = "") -> Destination {
            .browse(SiteSharedStats(url: url, screen: screen, family: family, year: year, game: game, query: query))
        }
        self.url = url
        switch (section, path.count) {
        case ("", 0), ("stats", 1...3): destination = browse(.standings, .doubles, year)
        case ("games", 1...2): destination = browse(.games, .doubles, year)
        case ("player", 3): destination = browse(.player(path[2]), .doubles, year)
        case ("vollis_stats", 1...2): destination = browse(.standings, .vollis, year, format)
        case ("vollis_games", 1...2): destination = browse(.games, .vollis, year, format)
        case ("vollis_player", 3): destination = browse(.player(path[2]), .vollis, year, format)
        case ("other_stats", 1...2):
            if let category = query["category"], !category.isEmpty, let name = query["player"], !name.isEmpty {
                destination = browse(.player(name), .other, year)
            } else {
                destination = browse(.standings, .other, year)
            }
        case ("other_games", 1...3): destination = browse(.games, .other, year, path.count == 3 ? path[2] : "")
        case ("other_player", 3): destination = browse(.player(path[2]), .other, year)
        case ("volleyball_stats", 1...2): destination = browse(.standings, .volleyball, year)
        case ("volleyball_player", 3): destination = browse(.player(path[2]), .volleyball, year)
        case ("game_name_stats", 2...), ("single_game_stats", 2...3):
            let game = path.count == 2 ? path[1] : path.dropFirst().dropLast().joined(separator: "/")
            destination = browse(.standings, .other, path.count == 2 ? nil : path.last, game)
        case ("player_game_stats", 4): destination = browse(.player(path[3]), .other, year, path[2])
        case ("recap", 2): destination = .recap(path[1])
        case ("flyer", 2): destination = .flyer(path[1])
        case ("season", 3) where path[1] == "s":
            destination = .season(id: path[2], shared: true, group: query["group"], player: query["player"])
        case ("seasons", 2) where path[1] != "new":
            destination = .season(id: path[1], shared: false, group: query["group"], player: query["player"])
        case ("ai-recaps", 1): destination = .recaps(min(Int.max / 50, max(1, Int(query["page"] ?? "") ?? 1)))
        case ("flyers", 1): destination = .flyers
        case ("seasons", 1): destination = .seasons
        case ("2026-in-review", 1): destination = .review2026
        case ("2026-in-review", 2) where ["gainesville", "california", "the-oasis"].contains(path[1]):
            destination = .review2026
        case ("2026-in-review", 2) where path[1] == "mine" && query["view"] == nil:
            destination = .myReview2026
        case ("ai_summary", 1): destination = .summary
        case ("player_list", 1): destination = .players
        case ("tournaments", 1): destination = .tournaments
        default: return nil
        }
    }
}
