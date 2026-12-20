import Foundation

/// Match the website's apple-app-site-association file. Never turn an
/// arbitrary incoming URL into an authenticated request in the reader.
nonisolated struct SiteSharedLink: Identifiable {
    enum Destination: Equatable {
        case page(String)
        case recaps, flyers, seasons, summary, players, tournaments
    }

    let id = UUID()
    let url: URL
    let destination: Destination

    var requiresSignIn: Bool {
        switch destination {
        case .summary, .players, .tournaments: true
        default: false
        }
    }

    init?(_ url: URL, origin: URL) {
        guard SiteWebAuthentication.isSameOrigin(url, as: origin),
              url.user == nil, url.password == nil,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              !parts.path.contains("//"), !parts.path.contains("\\"),
              !parts.path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }

        let path = parts.path.split(separator: "/").map(String.init)
        guard !path.contains("."), !path.contains("..") else { return nil }
        let section = path.first ?? ""
        let plain = parts.percentEncodedQuery == nil && parts.percentEncodedFragment == nil
        // Keep the actual URL, including opaque view/season tokens, repeated
        // filters, and fragments. Opening it must not change account defaults.
        self.url = url
        switch (section, path.count) {
        case ("", 0), ("stats", 1...3), ("vollis_stats", 1...2),
             ("other_stats", 1...2), ("volleyball_stats", 1...2),
             ("game_name_stats", 2...), ("single_game_stats", 2...3):
            destination = .page("Stats")
        case ("games", 1...2), ("vollis_games", 1...2), ("other_games", 1...3):
            destination = .page("Games")
        case ("player", 3), ("vollis_player", 3), ("other_player", 3),
             ("volleyball_player", 3), ("player_game_stats", 4):
            destination = .page(path.last ?? "Player")
        case ("recap", 2): destination = .page("AI Recap")
        case ("flyer", 2): destination = .page("Flyer")
        case ("season", 3) where path[1] == "s": destination = .page("Season")
        case ("seasons", 2) where path[1] != "new": destination = .page("Season")
        case ("ai-recaps", 1): destination = plain ? .recaps : .page("AI Recaps")
        case ("flyers", 1): destination = plain ? .flyers : .page("Flyers")
        case ("seasons", 1): destination = plain ? .seasons : .page("Seasons")
        case ("ai_summary", 1): destination = plain ? .summary : .page("AI Summary")
        case ("player_list", 1): destination = plain ? .players : .page("Players")
        case ("tournaments", 1): destination = plain ? .tournaments : .page("Tournaments")
        default: return nil
        }
    }
}
