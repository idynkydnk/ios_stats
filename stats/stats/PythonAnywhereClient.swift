import Foundation
import Combine
import OSLog

final class PythonAnywhereClient {
    static let shared = PythonAnywhereClient()

    let baseURL = URL(string: "https://idynkydnk.pythonanywhere.com")!
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private let session: URLSession
    private let browsingSession: URLSession
    private let getRequests = SiteGETRequests()
    private let yearsCache = SiteReadCache<YearsPayload>(cache: .navigation)
    private let commonScoreCache = SiteReadCache<OtherGameCommonScores>(cache: .navigation)
    private let catalogCache = SiteReadCache<OtherGameCatalog>(cache: .navigation)

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 60
        session = URLSession(configuration: config)
        let browsingConfig = URLSessionConfiguration.ephemeral
        browsingConfig.httpShouldSetCookies = false
        browsingConfig.urlCache = nil
        browsingConfig.timeoutIntervalForRequest = 15
        browsingConfig.timeoutIntervalForResource = 25
        browsingConfig.waitsForConnectivity = false
        browsingSession = URLSession(configuration: browsingConfig)
        decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
    }

    private var token: String? { SiteAuthManager.shared.token }

    func login(username: String, password: String, registering: Bool = false) async throws -> (MePayload, String) {
        struct Body: Encodable { var username: String; var password: String }
        let response: AuthResponse = try await post(registering ? "/api/auth/register" : "/api/auth/login", body: Body(username: username, password: password), authed: false)
        return try await verifiedSession(response.token)
    }

    func emailSession(_ token: String) async throws -> (MePayload, String) {
        try await verifiedSession(token)
    }

    private struct AuthResponse: Decodable { var token: String }

    private func verifiedSession(_ token: String) async throws -> (MePayload, String) {
        var req = request("/api/me", method: "GET", authed: false)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let me: MePayload = try await decode(req)
        guard me.loggedIn, me.isPrivate != nil else {
            throw SiteAPIError.message("The server needs the accounts update before you can sign in.")
        }
        return (me, token)
    }

    func googleClientID() async throws -> String {
        struct Config: Decodable { var googleIosClientId: String }
        let value: Config = try await decode(request("/api/auth/config", method: "GET", authed: false))
        return value.googleIosClientId
    }

    func googleLogin(idToken: String) async throws -> (MePayload, String) {
        struct Body: Encodable { var idToken: String }
        let response: AuthResponse = try await post("/api/auth/google", body: Body(idToken: idToken), authed: false)
        return try await verifiedSession(response.token)
    }

    func statsShareToken() async throws -> String {
        struct Share: Decodable { var view: String }
        let auth = SiteAuthManager.shared
        let response: Share = try await get("/api/account/stats-share", query: [
            "preview": auth.isPreviewing || !auth.isLoggedIn ? "1" : "0",
            "owned": auth.browseSelectedStats ? "0" : "1"
        ])
        return response.view
    }

    func seasons() async throws -> SiteSeasonsPayload {
        try await getPublic("/api/seasons")
    }

    func season(id: String, player: String? = nil, group: String? = nil, shared: Bool = false) async throws -> SiteSeasonPayload {
        var query: [String: String] = [:]
        if let player { query["player"] = player }
        if let group { query["group"] = group }
        let path = shared ? "/api/seasons/shared/" : "/api/seasons/"
        return try await getPublic(path + Self.pathSegment(id), query: query)
    }

    func saveSeason(_ draft: SiteSeasonDraft, id: String? = nil) async throws -> SiteSeasonPayload {
        if let id { return try await putJSON("/api/seasons/\(id)", json: draft.fields) }
        return try await postJSON("/api/seasons", json: draft.fields)
    }

    func deleteSeason(id: String) async throws {
        try await delete("/api/seasons/\(id)")
    }

    func shareSeason(id: String, enabled: Bool) async throws -> SiteSeason {
        struct Response: Decodable { var season: SiteSeason }
        var req = request("/api/seasons/\(id)/share", method: enabled ? "POST" : "DELETE")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let value: Response = try await decode(req)
        return value.season
    }

    func statsSources() async throws -> StatsSourcesPayload {
        try await get("/api/account/stats-sources")
    }

    func setStatsSource(owner: String, enabled: Bool) async throws -> StatsSourcesPayload {
        try await putJSON("/api/account/stats-sources", json: ["owner": owner, "enabled": enabled])
    }

    func selectOnlyStatsSource(owner: String) async throws -> StatsSourcesPayload {
        try await putJSON("/api/account/stats-sources", json: ["owner": owner, "enabled": true, "only": true])
    }

    func setStatsSharing(_ enabled: Bool) async throws -> StatsSourcesPayload {
        try await putJSON("/api/account/stats-sharing", json: ["share_stats": enabled])
    }

    func deleteAccount() async throws -> SiteAccountDeletionResult {
        let result: SiteAccountDeletionResult = try await decode(request("/api/account", method: "DELETE"))
        guard result.ok else { throw SiteAPIError.message("Your account could not be deleted. Please try again.") }
        return result
    }

    func setStarterStats(visible: Bool) async throws {
        struct Preference: Decodable { var showStarterStats: Bool }
        let _: Preference = try await putJSON("/api/account/starter-stats", json: ["show_starter_stats": visible])
    }

    func appleChallenge() async throws -> String {
        struct Empty: Encodable {}
        struct Challenge: Decodable { var nonce: String }
        let response: Challenge = try await post("/api/auth/apple/challenge", body: Empty(), authed: false)
        return response.nonce
    }

    func setDisplayName(_ name: String) async throws -> String {
        struct Profile: Decodable { var displayName: String }
        let profile: Profile = try await putJSON("/api/account/display-name", json: ["display_name": name])
        return profile.displayName
    }

    func appleLogin(idToken: String, nonce: String, authorizationCode: String, fullName: String? = nil) async throws -> (MePayload, String) {
        struct Body: Encodable { var idToken: String; var nonce: String; var authorizationCode: String; var fullName: String? }
        let response: AuthResponse = try await post("/api/auth/apple", body: Body(idToken: idToken, nonce: nonce,
            authorizationCode: authorizationCode, fullName: fullName), authed: false)
        return try await verifiedSession(response.token)
    }

    func aiConsent() async throws -> SiteAIConsent {
        try await get("/api/privacy/ai-consent")
    }

    func setAIConsent(version: String, granted: Bool) async throws -> SiteAIConsent {
        try await putJSON("/api/privacy/ai-consent", json: ["version": version, "granted": granted])
    }

    private func requireAIConsent() async throws {
        let ownerToken = token
        let permission = try await aiConsent()
        try Task.checkCancellation()
        guard ownerToken != nil, ownerToken == token else {
            throw SiteAPIError.message("Your account changed. Please try again from the account you want to use.")
        }
        guard permission.granted else {
            throw SiteAPIError.message("AI sharing is turned off for your account. Turn it on here or in More → Privacy and safety to continue.")
        }
    }

    func reportContent(kind: String, shareId: String, reason: String) async throws {
        struct Body: Encodable { var kind: String; var id: String; var reason: String }
        struct Response: Decodable { var success: Bool }
        var req = request("/api/content/report", method: "POST", authed: token != nil)
        req.setValue(nil, forHTTPHeaderField: "X-Stats-Account-Required")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try encoder.encode(Body(kind: kind, id: shareId, reason: reason))
        let response: Response = try await decode(req)
        guard response.success else { throw SiteAPIError.message("Your report could not be sent. Please try again.") }
    }

    func blockedUsers() async throws -> SiteBlockedUsers {
        try await get("/api/content/blocked-users")
    }

    func setBlockedUser(_ username: String, blocked: Bool) async throws -> SiteBlockedUsers {
        var req = request("/api/content/blocked-users", method: blocked ? "POST" : "DELETE", authed: true)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["username": username])
        let response: SiteBlockedUsers = try await decode(req)
        // Blocking also changes which shared stats sources the server permits.
        // Discard snapshots and replace visible stats before fetching again.
        await MainActor.run { SiteAuthManager.shared.statsSourcesChanged() }
        return response
    }

    func logout() async throws {
        struct Empty: Encodable {}
        struct Ok: Decodable { var ok: Bool? }
        _ = try? await post("/api/auth/logout", body: Empty(), authed: true) as Ok
    }

    func me() async throws -> MePayload { try await get("/api/me") }

    func years() async throws -> YearsPayload {
        let req = request("/api/years", method: "GET", query: ["one_on_one": "1"], authed: token != nil)
        return try await yearsCache.load(key: metadataKey(req)) { try await self.decode(req) }
    }

    func locationChoices(query: [String: String]) async throws -> SiteLocationChoices {
        try await get("/api/years", query: query)
    }

    func doublesStats(year: String, shared: SiteSharedStats? = nil) async throws -> DoublesStatsPayload {
        var query = ["year": year]
        if shared == nil { query["include_other_today"] = "1" }
        return try await get("/api/doubles/stats", query: query, shared: shared)
    }

    func firstGamesPage(_ selection: SiteGamesSelection) async throws -> SiteGamesSnapshot {
        let year = selection.year == "All" ? "All years" : selection.year
        switch selection.section {
        case .doubles:
            let page = try await doublesGames(year: year, offset: 0, search: selection.search)
            return SiteGamesSnapshot(syncedLocalGameIds: page.syncedLocalGameIds, includesOwnStats: page.includesOwnStats, doubles: page.games, nextOffset: page.nextOffset, total: page.total)
        case .vollis:
            let page = try await oneOnOneGames(year: year, format: selection.otherGame, offset: 0, search: selection.search)
            return SiteGamesSnapshot(syncedLocalGameIds: page.syncedLocalGameIds, includesOwnStats: page.includesOwnStats, vollis: page.games, nextOffset: page.nextOffset, total: page.total)
        case .other:
            let page = try await otherGames(year: year, gameName: selection.otherGame.isEmpty ? nil : selection.otherGame,
                                           offset: 0, search: selection.search)
            return SiteGamesSnapshot(syncedLocalGameIds: page.syncedLocalGameIds, includesOwnStats: page.includesOwnStats, other: page.games, nextOffset: page.nextOffset, total: page.total)
        }
    }

    func doublesGames(year: String? = nil, since: String? = nil, offset: Int? = nil, search: String = "", shared: SiteSharedStats? = nil) async throws -> GamesListPayload<DoublesGame> {
        var q: [String: String] = [:]
        if let year { q["year"] = year }
        if let since { q["since"] = since }
        if let offset { q["limit"] = "50"; q["offset"] = String(offset); q["q"] = search }
        return try await get("/api/doubles/games", query: q, shared: shared)
    }

    func createDoubles(_ fields: [String: Any]) async throws {
        var fields = fields
        fields["division"] = UserDefaults.standard.string(forKey: "stats.doublesDivision") ?? (SiteAuthManager.shared.username?.lowercased() == "jen" ? "women" : "open")
        try SiteLocalGameStore.shared.save(kind: "doubles", fields: fields)
    }

    func updateDoubles(id: Int, fields: [String: Any]) async throws -> DoublesGame {
        try await putJSON("/api/doubles/games/\(id)", json: fields)
    }

    func deleteDoubles(id: Int) async throws {
        try await delete("/api/doubles/games/\(id)")
    }

    func doublesPlayer(name: String, year: String, gameOffset: Int = 0, shared: SiteSharedStats? = nil) async throws -> DoublesPlayerPayload {
        let encoded = Self.pathSegment(name)
        return try await get("/api/doubles/players/\(encoded)", query: ["year": year, "game_limit": "30", "game_offset": String(gameOffset)], shared: shared)
    }

    func oneOnOneStats(year: String, format: String, shared: SiteSharedStats? = nil) async throws -> VollisStatsPayload {
        try await get("/api/vollis/stats", query: ["year": year, "one_on_one": "1", "format": format], shared: shared)
    }

    func oneOnOneGames(year: String, format: String, offset: Int = 0, search: String = "", shared: SiteSharedStats? = nil) async throws -> GamesListPayload<VollisGame> {
        try await get("/api/vollis/games", query: ["year": year, "one_on_one": "1", "format": format,
                                                "limit": "50", "offset": String(offset), "q": search], shared: shared)
    }

    func vollisStats(year: String) async throws -> VollisStatsPayload {
        try await get("/api/vollis/stats", query: ["year": year])
    }

    func vollisGames(year: String? = nil, preview: Bool? = nil, offset: Int? = nil, search: String = "") async throws -> GamesListPayload<VollisGame> {
        var q: [String: String] = [:]
        if let year { q["year"] = year }
        if let offset { q["limit"] = "50"; q["offset"] = String(offset); q["q"] = search }
        return try await get("/api/vollis/games", query: q, preview: preview)
    }

    func createVollis(_ fields: [String: Any]) async throws {
        try SiteLocalGameStore.shared.save(kind: "vollis", fields: fields)
    }

    func updateVollis(id: Int, fields: [String: Any]) async throws {
        struct Msg: Decodable { var winner: String? }
        let _: VollisGame = try await putJSON("/api/vollis/games/\(id)", json: fields)
    }

    func deleteVollis(id: Int) async throws { try await delete("/api/vollis/games/\(id)") }

    func vollisPlayer(name: String, year: String, format: String = "", shared: SiteSharedStats? = nil) async throws -> DoublesPlayerPayload {
        let encoded = Self.pathSegment(name)
        return try await get("/api/vollis/players/\(encoded)", query: ["year": year, "one_on_one": "1", "format": format], shared: shared)
    }

    func otherPlayer(name: String, year: String, shared: SiteSharedStats? = nil) async throws -> DoublesPlayerPayload {
        let encoded = Self.pathSegment(name)
        return try await get("/api/other/players/\(encoded)", query: ["year": year], shared: shared)
    }

    func otherStats(year: String, shared: SiteSharedStats? = nil) async throws -> OtherStatsPayload {
        try await get("/api/other/stats", query: ["year": year, "include_volleyball": "1", "one_on_one": "1"], shared: shared)
    }

    func otherGames(year: String? = nil, gameName: String? = nil, preview: Bool? = nil, offset: Int? = nil, search: String = "", shared: SiteSharedStats? = nil) async throws -> GamesListPayload<OtherGame> {
        var q: [String: String] = [:]
        if let year { q["year"] = year }
        if let gameName { q["game_name"] = gameName }
        if let offset { q["limit"] = "50"; q["offset"] = String(offset); q["q"] = search }
        return try await get("/api/other/games", query: q, preview: preview, shared: shared)
    }

    func createOther(_ fields: [String: Any]) async throws {
        try SiteLocalGameStore.shared.save(kind: "other", fields: fields)
    }

    func updateOther(id: Int, fields: [String: Any]) async throws {
        struct Msg: Decodable { var message: String? }
        let _: Msg = try await putJSON("/api/other/games/\(id)", json: fields)
    }

    func deleteOther(id: Int) async throws { try await delete("/api/other/games/\(id)") }

    func otherNavigationGroups() async throws -> (groups: [String: [String]], defaultYears: [String: String], vollisDefaultYear: String, formats: [String]) {
        let payload = try await loadOtherGameCatalog(preview: nil)
        var groups: [String: [String]] = ["Volleyball": ["No jump"]]
        for name in payload.names {
            if (payload.oneOnOneFormats ?? []).contains(name) { continue }
            let category = (payload.typeForName ?? [:])[name].flatMap { $0.isEmpty ? nil : $0 } ?? "Other games"
            if !(groups[category] ?? []).contains(name) { groups[category, default: []].append(name) }
        }
        return (groups, payload.defaultYears ?? [:], payload.vollisDefaultYear ?? "All years", payload.oneOnOneFormats ?? ["Vollis"])
    }

    func volleyballStats(year: String, shared: SiteSharedStats? = nil) async throws -> OtherStatsPayload {
        struct VB: Codable {
            var year: String
            var allYears: [String]
            var gameCards: [SiteGameCard]
        }
        let vb: VB = try await get("/api/volleyball/stats", query: ["year": year], shared: shared)
        return OtherStatsPayload(
            year: vb.year, displayYear: vb.year, showingPreviousYear: false,
            minimumGames: nil, allYears: vb.allYears, stats: [], rareStats: [],
            gameCards: vb.gameCards, todayStatsByGame: [], todayGames: []
        )
    }

    func otherGameInfo(name: String) async throws -> [String: Any] {
        try await getJSON("/api/other_game_info/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)")
    }

    func players() async throws -> [SitePlayer] {
        struct Wrap: Codable { var players: [SitePlayer] }
        let w: Wrap = try await get("/api/players")
        return w.players
    }

    func player(named name: String) async throws -> SitePlayer? {
        let needle = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        // A profile request downloads one player. Older servers return 404;
        // keep the previous roster lookup only for that compatibility case.
        let req = request("/api/player-profile", method: "GET", query: ["name": needle], authed: token != nil)
        let (data, response) = try await transport(req, session: browsingSession)
        if (response as? HTTPURLResponse)?.statusCode == 404 {
            return try await players().first {
                $0.name.compare(needle, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
        }
        try throwIfNeeded(data, response)
        nonisolated struct Profile: Decodable { var player: SitePlayer? }
        return try await Task.detached(priority: .userInitiated) {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(Profile.self, from: data).player
        }.value
    }

    func addPlayer(fullName: String, email: String? = nil) async throws {
        struct Resp: Decodable { var success: Bool?; var error: String? }
        var payload: [String: Any] = ["full_name": fullName]
        if let email, !email.isEmpty { payload["email"] = email }
        let r: Resp = try await postJSON("/api/add_player", json: payload)
        if r.success == false { throw SiteAPIError.message(r.error ?? "Could not add player") }
    }

    func updatePlayerInfo(_ fields: [String: Any]) async throws {
        struct Resp: Decodable { var success: Bool?; var error: String? }
        let r: Resp = try await postJSON("/api/update_player_info", json: fields)
        if r.success == false { throw SiteAPIError.message(r.error ?? "Update failed") }
    }

    func renamePlayer(oldName: String, newName: String) async throws {
        struct Resp: Decodable { var success: Bool?; var error: String? }
        let r: Resp = try await postJSON("/api/rename_player", json: ["old_name": oldName, "new_name": newName])
        if r.success == false { throw SiteAPIError.message(r.error ?? "Rename failed") }
    }

    private struct PetLibrary: Decodable { let pets: [SitePet] }

    func petCharacters() async throws -> [SitePet] {
        let library: PetLibrary = try await get("/api/pets", preview: false)
        return library.pets
    }

    func petPicture(id: String) async throws -> Data {
        try await getRaw("/api/pets/\(id)/picture")
    }

    func createPet(name: String, photo: Data, playerName: String? = nil) async throws -> [SitePet] {
        try await requireAIConsent()
        let library: PetLibrary = try await upload("/api/pets", imageData: photo, filename: "pet.jpg",
                                                   name: name, playerName: playerName)
        return library.pets
    }

    func linkPet(id: String, playerName: String?) async throws -> [SitePet] {
        let player: Any = playerName.map { $0 as Any } ?? NSNull()
        let library: PetLibrary = try await putJSON("/api/pets/\(id)/player", json: ["player_name": player])
        return library.pets
    }

    func remakePet(id: String) async throws -> [SitePet] {
        try await requireAIConsent()
        let library: PetLibrary = try await postJSON("/api/pets/\(id)/generate", json: [String: String]())
        return library.pets
    }

    func deletePet(id: String) async throws {
        try await delete("/api/pets/\(id)")
    }

    func uploadPlayerPhoto(name: String, imageData: Data, filename: String) async throws -> String {
        try await requireAIConsent()
        struct Msg: Decodable { var success: Bool; var photoUrl: String?; var error: String? }
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let r: Msg = try await upload("/api/player_photo/\(encoded)/", imageData: imageData, filename: filename)
        guard r.success, let photoUrl = r.photoUrl, !photoUrl.isEmpty else {
            throw SiteAPIError.message(r.error ?? "Could not confirm the photo was saved. Please try again.")
        }
        return photoUrl
    }

    func uploadPlayerAIImage(name: String, imageData: Data, filename: String) async throws -> String {
        try await requireAIConsent()
        struct Resp: Decodable {
            var success: Bool?
            var aiImageUrl: String?
            var error: String?
        }
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let r: Resp = try await upload("/api/player_ai_image/\(encoded)/", imageData: imageData, filename: filename)
        if r.success == false { throw SiteAPIError.message(r.error ?? "Upload failed") }
        guard let url = r.aiImageUrl, !url.isEmpty else {
            throw SiteAPIError.message(r.error ?? "Upload failed")
        }
        return url
    }

    func playerAIImage(name: String) async throws -> (imageUrl: String?, versions: [PlayerAIImageVersion], canDelete: Bool) {
        struct Resp: Decodable {
            var success: Bool?
            var aiImageUrl: String?
            var versions: [PlayerAIImageVersion]?
            var canDelete: Bool?
            var error: String?
        }
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let r: Resp = try await get("/api/player_ai_image/\(encoded)/")
        if r.success == false { throw SiteAPIError.message(r.error ?? "Could not load AI character") }
        return (r.aiImageUrl, r.versions ?? [], r.canDelete == true)
    }

    func restorePlayerAIImage(name: String, path: String) async throws -> (imageUrl: String?, versions: [PlayerAIImageVersion]) {
        try await mutatePlayerAIImage(name: name, json: ["restore_path": path])
    }

    func deletePlayerAIImageVersion(name: String, path: String) async throws -> (imageUrl: String?, versions: [PlayerAIImageVersion]) {
        try await mutatePlayerAIImage(name: name, json: ["delete_path": path])
    }

    func removePlayerAIImage(name: String) async throws -> (imageUrl: String?, versions: [PlayerAIImageVersion]) {
        try await mutatePlayerAIImage(name: name, json: ["remove": "1"])
    }

    private func mutatePlayerAIImage(name: String, json: [String: String]) async throws -> (imageUrl: String?, versions: [PlayerAIImageVersion]) {
        struct Resp: Decodable {
            var success: Bool?
            var aiImageUrl: String?
            var versions: [PlayerAIImageVersion]?
            var error: String?
        }
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let r: Resp = try await postJSON("/api/player_ai_image/\(encoded)/", json: json)
        if r.success == false { throw SiteAPIError.message(r.error ?? "Could not update AI character") }
        return (r.aiImageUrl, r.versions ?? [])
    }

    func searchPlayers(q: String) async throws -> [[String: Any]] {
        let raw = try await getRaw("/api/search_all_players", query: ["q": q])
        let obj = try JSONSerialization.jsonObject(with: raw)
        if let rows = obj as? [[String: Any]] { return rows }
        if let dict = obj as? [String: Any], let rows = dict["players"] as? [[String: Any]] { return rows }
        return []
    }

    nonisolated struct OtherGameEntryInfo: Codable, Sendable {
        var gameType: String?
        var scoreType: String?
        var winnerCount: Int?
        var loserCount: Int?
    }

    nonisolated struct OtherGameCatalog: Codable, Sendable {
        var names: [String]
        var types: [String]
        var defaults: [String: OtherGameEntryInfo]
        var typeForName: [String: String]? = nil
        var defaultYears: [String: String]? = nil
        var vollisDefaultYear: String? = nil
        var oneOnOneFormats: [String]? = nil

        @MainActor var suggestedNames: [String] {
            let formats = Set((["Vollis"] + (oneOnOneFormats ?? [])).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            })
            // The server sends names in most-recently-played order.
            return names.filter {
                !formats.contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            }
        }
    }

    private func metadataKey(_ req: URLRequest) -> String {
        SiteGETRequests.key(req, revision: String(SiteAuthManager.shared.statsViewRevision))
    }

    @MainActor
    var otherCatalogCacheKey: String {
        metadataKey(request("/api/other/game-types", method: "GET", authed: token != nil, preview: false))
    }

    @MainActor
    var cachedOtherGameCatalog: OtherGameCatalog? {
        SiteBrowseCache.navigation.load(OtherGameCatalog.self, key: otherCatalogCacheKey)?.value
    }

    @MainActor
    func rememberOtherGameCatalog(_ catalog: OtherGameCatalog) {
        // A just-saved entry can update form defaults immediately. Keep the
        // navigation metadata if already present, but require a server refresh.
        let cache = SiteBrowseCache.navigation
        var value = catalog
        if let previous = cachedOtherGameCatalog {
            value.typeForName = previous.typeForName
            value.defaultYears = previous.defaultYears
            value.vollisDefaultYear = previous.vollisDefaultYear
            value.oneOnOneFormats = catalog.oneOnOneFormats ?? previous.oneOnOneFormats
        }
        cache.save(value, key: otherCatalogCacheKey, generation: cache.generation)
        cache.markStale()
    }

    @MainActor
    func otherGameTypes() async throws -> OtherGameCatalog {
        try await loadOtherGameCatalog(preview: false)
    }

    @MainActor
    private func loadOtherGameCatalog(preview: Bool?) async throws -> OtherGameCatalog {
        let req = request("/api/other/game-types", method: "GET", authed: token != nil, preview: preview)
        return try await catalogCache.load(key: metadataKey(req), maxAge: 60) {
            struct Wrap: Decodable {
                var gameNames: [String]?
                var gameTypes: [String]?
                var entryDefaults: [String: OtherGameEntryInfo]?
                var typeForName: [String: String]?
                var defaultYears: [String: String]?
                var vollisDefaultYear: String?
                var oneOnOneFormats: [String]?
            }
            let w: Wrap = try await self.decode(req)
            return OtherGameCatalog(names: w.gameNames ?? [], types: w.gameTypes ?? [], defaults: w.entryDefaults ?? [:],
                typeForName: w.typeForName, defaultYears: w.defaultYears, vollisDefaultYear: w.vollisDefaultYear, oneOnOneFormats: w.oneOnOneFormats)
        }
    }

    @MainActor
    private func pendingPlayerNames(kind: String, gameName: String = "") -> [String] {
        guard SiteAuthManager.shared.isLoggedIn, !SiteAuthManager.shared.isPreviewing else { return [] }
        return SiteLocalGameStore.shared.pending.reversed().filter {
            $0.owner == SiteAuthManager.shared.username && $0.kind == kind && (kind != "other" || gameName.isEmpty ||
                $0.gameName.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(gameName) == .orderedSame)
        }.flatMap { $0.winners + $0.losers }
    }

    @MainActor
    private func loadPlayers(key: String, kind: String, gameName: String = "", path: String) async throws -> [String] {
        let pending = pendingPlayerNames(kind: kind, gameName: gameName)
        let names = try await SitePlayerSuggestionCache.shared.load(key: key) {
            try await self.nameList(path)
        }
        // Include saves made during the request, and games acknowledged while it ran.
        return SitePlayerSuggestionCache.promoting(
            pendingPlayerNames(kind: kind, gameName: gameName) + pending, in: names)
    }

    @MainActor
    func rememberPlayers(in game: SiteLocalGame) {
        let key = game.kind == "doubles" ? doublesPlayersCacheKey :
            game.kind == "vollis" ? vollisPlayersCacheKey : otherGamePlayersCacheKey(gameName: game.gameName)
        SitePlayerSuggestionCache.shared.remember(game.winners + game.losers, key: key)
    }

    @MainActor
    var doublesPlayersCacheKey: String {
        "\(SiteAuthManager.shared.playerSuggestionsScope)-doubles-players"
    }

    @MainActor
    var cachedDoublesPlayers: [String] {
        SitePlayerSuggestionCache.promoting(pendingPlayerNames(kind: "doubles"), in: SitePlayerSuggestionCache.shared.saved(key: doublesPlayersCacheKey))
    }

    @MainActor
    func doublesPlayers() async throws -> [String] {
        try await loadPlayers(key: doublesPlayersCacheKey, kind: "doubles", path: "/api/doubles_players")
    }

    @MainActor
    var vollisPlayersCacheKey: String {
        "\(SiteAuthManager.shared.playerSuggestionsScope)-vollis-players"
    }

    @MainActor
    var cachedVollisPlayers: [String] {
        SitePlayerSuggestionCache.promoting(pendingPlayerNames(kind: "vollis"), in: SitePlayerSuggestionCache.shared.saved(key: vollisPlayersCacheKey))
    }

    @MainActor
    func vollisPlayers() async throws -> [String] {
        try await loadPlayers(key: vollisPlayersCacheKey, kind: "vollis", path: "/api/vollis_players")
    }

    @MainActor
    func otherGamePlayersCacheKey(gameName: String) -> String {
        let name = gameName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let fields = [SiteAuthManager.shared.playerSuggestionsScope, "other", name, "players"]
        return (try? JSONEncoder().encode(fields).base64EncodedString()) ?? ""
    }

    @MainActor
    func cachedOtherGamePlayers(gameName: String) -> [String] {
        SitePlayerSuggestionCache.promoting(pendingPlayerNames(kind: "other", gameName: gameName), in: SitePlayerSuggestionCache.shared.saved(key: otherGamePlayersCacheKey(gameName: gameName)))
    }

    @MainActor
    func otherGamePlayers(gameName: String) async throws -> [String] {
        let name = gameName.trimmingCharacters(in: .whitespacesAndNewlines)
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return try await loadPlayers(key: otherGamePlayersCacheKey(gameName: name), kind: "other", gameName: name,
            path: name.isEmpty ? "/api/other_game_players" : "/api/other_game_players/\(encoded)")
    }

    nonisolated struct OtherGameCommonScores: Codable, Sendable {
        var winnerScores: [Int] = []
        var loserScores: [Int] = []
        var winnerIndividualScores: [Int] = []
        var loserIndividualScores: [Int] = []
    }

    private func commonScoresRequest(gameName: String, oneOnOne: Bool) -> URLRequest {
        let name = gameName.trimmingCharacters(in: .whitespacesAndNewlines)
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return request("/api/other_game_common_scores/\(encoded)", method: "GET",
                       query: oneOnOne ? ["one_on_one": "1"] : [:],
                       authed: token != nil, preview: false)
    }

    @MainActor
    func cachedOtherGameCommonScores(gameName: String, oneOnOne: Bool) -> OtherGameCommonScores? {
        let req = commonScoresRequest(gameName: gameName, oneOnOne: oneOnOne)
        return SiteBrowseCache.navigation.load(OtherGameCommonScores.self, key: metadataKey(req))?.value
    }

    @MainActor
    func otherGameCommonScores(gameName: String, oneOnOne: Bool = false) async throws -> OtherGameCommonScores {
        let req = commonScoresRequest(gameName: gameName, oneOnOne: oneOnOne)
        return try await commonScoreCache.load(key: metadataKey(req), maxAge: 60) {
            try await self.decode(req)
        }
    }

    func todaysDoublesDashboard(division: String? = nil) async throws -> TodaysDoublesDashboard {
        let json = try await getJSON("/api/todays_doubles_dashboard", query: division.map { ["division": $0] } ?? [:])
        let year = json["year"] as? String ?? ""
        var stats: [RankingRow] = []
        if let rows = json["stats"] as? [Any] {
            for row in rows {
                let arr = row as? [Any] ?? []
                let name = arr.first as? String ?? ""
                let wins = arr.count > 1 ? (Self.jsonInt(arr[1]) ?? 0) : 0
                let losses = arr.count > 2 ? (Self.jsonInt(arr[2]) ?? 0) : 0
                let pct = arr.count > 3 ? (Self.jsonDouble(arr[3]) ?? 0) : 0
                let pm = arr.count > 4 ? Self.jsonInt(arr[4]) : nil
                let rating = arr.count > 5 ? Self.jsonDouble(arr[5]) : nil
                if !name.isEmpty {
                    stats.append(RankingRow(name: name, wins: wins, losses: losses, winPct: pct, rating: rating, plusMinus: pm))
                }
            }
        }
        var games: [DoublesGame] = []
        if let rows = json["games"] as? [Any] {
            for row in rows {
                guard let g = row as? [String: Any] else { continue }
                games.append(DoublesGame(
                    id: Self.jsonInt(g["id"]) ?? 0,
                    canEdit: g["can_edit"] as? Bool,
                    gameDate: g["when"] as? String ?? g["game_date"] as? String,
                    winner1: g["winner1"] as? String,
                    winner2: g["winner2"] as? String,
                    winnerScore: Self.jsonInt(g["winner_score"]),
                    loser1: g["loser1"] as? String,
                    loser2: g["loser2"] as? String,
                    loserScore: Self.jsonInt(g["loser_score"]),
                    updatedAt: nil,
                    comments: g["comment"] as? String ?? g["comments"] as? String,
                    enteredTimezone: nil,
                    updatedBy: nil,
                    location: g["location"] as? String
                ))
            }
        }
        return TodaysDoublesDashboard(syncedLocalGameIds: json["synced_local_game_ids"] as? [String], year: year, stats: stats, games: games)
    }

    private func nameList(_ path: String) async throws -> [String] {
        // Use the timed, bounded read path for suggestions too. Performance
        // categories identify the endpoint without logging player or game names.
        let result: PlayerNameList = try await get(path)
        return result.names
    }

    private struct PlayerNameList: Decodable {
        let names: [String]

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let strings = try? container.decode([String].self) {
                names = strings
            } else {
                struct Player: Decodable { var name: String?; var fullName: String? }
                let players = try container.decode([Player].self)
                names = players.compactMap { $0.name ?? $0.fullName }
            }
        }
    }

    static func jsonIntPublic(_ v: Any?) -> Int? { jsonInt(v) }

    private static func jsonInt(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(d) }
        if let s = v as? String { return Int(s) }
        if let n = v as? NSNumber { return n.intValue }
        return nil
    }

    private static func jsonDouble(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let s = v as? String { return Double(s) }
        if let n = v as? NSNumber { return n.doubleValue }
        return nil
    }

    func tournamentDirectory() async throws -> TournamentDirectory {
        try await get("/api/tournaments/draft")
    }

    func createTournament(_ fields: [String: Any]) async throws -> TournamentCard {
        try await postJSON("/api/tournaments/draft", json: fields)
    }

    func tournamentCard(id: String) async throws -> TournamentCard {
        try await get("/api/tournaments/draft/\(id)")
    }

    func updateTournament(_ card: TournamentCard, fields: [String: Any]) async throws -> TournamentCard {
        var body = fields
        body["version"] = card.version
        return try await postJSON("/api/tournaments/draft/\(card.id)", json: body)
    }

    func tournaments() async throws -> [Tournament] {
        struct Wrap: Codable { var tournaments: [Tournament] }
        let w: Wrap = try await get("/api/tournaments")
        return w.tournaments
    }

    func addTournament(_ fields: [String: String]) async throws {
        struct T: Codable { var id: Int? }
        let _: T = try await postJSON("/api/tournaments", json: fields)
    }

    func generateAISummary(
        gameType: String,
        gameIds: [String],
        promptStyle: String = "combined",
        customPrompt: String = "",
        imageMode: String = "image",
        imageDetails: String = ""
    ) async throws -> Int {
        try await requireAIConsent()
        struct Resp: Decodable { var success: Bool?; var jobId: Int?; var error: String? }
        let r: Resp = try await postJSON("/api/ai/summary", json: [
            "game_type": gameType,
            "game_ids": gameIds,
            "prompt_style": promptStyle,
            "custom_prompt": customPrompt,
            "image_mode": imageMode,
            "image_details": imageDetails,
        ])
        if let id = r.jobId { return id }
        throw SiteAPIError.message(r.error ?? "Could not queue recap")
    }

    func aiRoster(gameType: String, gameIds: [String]) async throws -> [SitePlayer] {
        struct Wrap: Codable { var players: [SitePlayer] }
        let w: Wrap = try await postJSON("/api/ai/roster", json: [
            "game_type": gameType,
            "game_ids": gameIds,
        ])
        return w.players
    }

    func aiRoster(players: [String]) async throws -> [SitePlayer] {
        struct Wrap: Codable { var players: [SitePlayer] }
        let w: Wrap = try await postJSON("/api/ai/roster", json: [
            "players": players,
        ])
        return w.players
    }

    func savePlayerAIImageTraits(name: String, phrases: [String]) async throws -> [String] {
        try await requireAIConsent()
        struct Resp: Decodable {
            var success: Bool?
            var phrases: [String]?
            var error: String?
        }
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let r: Resp = try await postJSON("/api/player_ai_image_traits/\(encoded)/", json: ["phrases": phrases])
        if r.success == false { throw SiteAPIError.message(r.error ?? "Could not save signature look") }
        return r.phrases ?? phrases
    }

    func generatePlayerAIImage(name: String) async throws -> (jobId: Int?, imageUrl: String?) {
        try await requireAIConsent()
        struct Resp: Decodable {
            var success: Bool?
            var jobId: Int?
            var aiImageUrl: String?
            var error: String?
        }
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let r: Resp = try await postJSON("/api/player_ai_image/\(encoded)/", json: [String: String]())
        if r.success == false { throw SiteAPIError.message(r.error ?? "Could not create AI character") }
        if r.jobId == nil && (r.aiImageUrl ?? "").isEmpty {
            throw SiteAPIError.message(r.error ?? "Could not create AI character")
        }
        return (r.jobId, r.aiImageUrl)
    }

    func subscribeToRecapEmails(email: String) async throws -> String {
        struct Body: Encodable { var email: String }
        struct Response: Decodable { var message: String }
        var req = request("/api/ai/recaps/subscribe", method: "POST", authed: false)
        req.setValue(nil, forHTTPHeaderField: "X-Stats-Account-Required")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try encoder.encode(Body(email: email))
        let response: Response = try await decode(req)
        return response.message
    }

    func publication(kind: String, id: String) async throws -> SiteSharedPublication {
        try await getPublic("/api/shared/\(Self.pathSegment(kind))/\(Self.pathSegment(id))")
    }

    func recaps(page: Int = 1) async throws -> RecapPage {
        var req = request("/api/ai/recaps", method: "GET", query: ["page": String(page)])
        // Published recaps are also available without an account.
        if token == nil { req.setValue(nil, forHTTPHeaderField: "X-Stats-Account-Required") }
        return try await decode(req)
    }

    func flyers() async throws -> [FlyerItem] {
        struct Wrap: Codable { var flyers: [FlyerItem]; var total: Int? }
        var items: [FlyerItem] = []
        var page = 1
        while true {
            let result: Wrap = try await getPublic("/api/flyers", query: ["page": String(page)])
            let existing = Set(items.map(\.id))
            let added = result.flyers.filter { !existing.contains($0.id) }
            items.append(contentsOf: added)
            if added.isEmpty || items.count >= (result.total ?? items.count) { break }
            page += 1
        }
        return items
    }

    func setAIFavorite(kind: String, shareId: String, pinned: Bool) async throws {
        struct Response: Decodable { var ok: Bool }
        let encoded = shareId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? shareId
        let _: Response = try await postJSON("/api/ai-library/\(kind)/\(encoded)/pin", json: ["pinned": pinned])
    }

    func deleteFlyer(shareId: String) async throws {
        let encoded = shareId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? shareId
        try await delete("/api/flyers/\(encoded)")
    }

    func aiItemDetails(kind: String, shareId: String) async throws -> AIItemEditPayload {
        try await get("/api/ai-library/\(kind)/\(shareId)")
    }

    func saveAIItem(kind: String, shareId: String, fields: [String: String]) async throws {
        try await requireAIConsent()
        struct Response: Decodable { var message: String }
        let _: Response = try await putJSON("/api/ai-library/\(kind)/\(shareId)", json: fields)
    }

    func deleteAIItem(kind: String, shareId: String) async throws {
        try await delete("/api/ai-library/\(kind)/\(shareId)")
    }

    func remakeAIItem(kind: String, shareId: String, summary: Bool, prompt: String) async throws -> String {
        try await requireAIConsent()
        struct Response: Decodable { var message: String }
        let action = summary ? "remake-summary" : "remake-image"
        var req = request("/\(kind)/\(shareId)/\(action)/", method: "POST")
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [summary ? "custom_prompt" : "scene_prompt": prompt])
        let response: Response = try await decode(req)
        return response.message
    }

    func createFlyer(_ fields: [String: Any]) async throws -> Int {
        try await requireAIConsent()
        struct Resp: Decodable { var success: Bool?; var jobId: Int?; var error: String? }
        let r: Resp = try await postJSON("/api/flyers", json: fields)
        if let id = r.jobId { return id }
        throw SiteAPIError.message(r.error ?? "Could not queue flyer")
    }

    func aiJob(id: Int) async throws -> [String: Any] {
        try await getJSON("/api/ai/jobs/\(id)")
    }

    func recentAIGames(gameType: String) async throws -> (games: [[String: Any]], selectAllIDs: Set<String>) {
        let json = try await getJSON("/api/ai_summary_game_search/", query: ["game_type": gameType])
        return (json["games"] as? [[String: Any]] ?? [],
                Set(json["select_all_ids"] as? [String] ?? []))
    }

    func searchAIGames(q: String, gameType: String) async throws -> [[String: Any]] {
        let json = try await getJSON("/api/ai_summary_game_search/", query: ["q": q, "game_type": gameType])
        return json["games"] as? [[String: Any]] ?? []
    }

    private struct AdminOk: Decodable {
        var ok: Bool?
        var error: String?
        var message: String?
        var filename: String?
        var username: String?
        var to: String?
    }

    func adminOverview() async throws -> AdminOverview {
        try await get("/api/admin/overview")
    }

    func adminActivity(page: Int = 1, query: String? = nil, username: String? = nil, action: String? = nil) async throws -> AdminActivityPage {
        var q: [String: String] = ["page": String(page), "per_page": "40"]
        if let query, !query.isEmpty { q["q"] = query }
        if let username, !username.isEmpty { q["username"] = username }
        if let action, !action.isEmpty { q["action"] = action }
        return try await get("/api/admin/activity", query: q)
    }

    func adminActivityEntry(id: Int) async throws -> AdminActivityEntry {
        struct Wrap: Decodable { var entry: AdminActivityEntry }
        let w: Wrap = try await get("/api/admin/activity/\(id)")
        return w.entry
    }

    func adminUndo(id: Int) async throws -> String {
        let r: AdminOk = try await postJSON("/api/admin/undo/\(id)", json: [String: String]())
        if r.ok == false { throw SiteAPIError.message(r.error ?? "Undo failed") }
        return r.message ?? "Undone"
    }

    func adminAddUser(username: String, password: String, isAdmin: Bool) async throws {
        let r: AdminOk = try await postJSON("/api/admin/users", json: [
            "username": username,
            "password": password,
            "is_admin": isAdmin,
        ])
        if r.ok == false { throw SiteAPIError.message(r.error ?? "Could not create user") }
    }

    func adminResetPassword(username: String, password: String) async throws {
        let r: AdminOk = try await postJSON("/api/admin/users/reset_password", json: [
            "username": username,
            "password": password,
        ])
        if r.ok == false { throw SiteAPIError.message(r.error ?? "Could not reset password") }
    }

    func adminToggleActive(username: String, active: Bool) async throws {
        let r: AdminOk = try await postJSON("/api/admin/users/toggle_active", json: [
            "username": username,
            "active": active,
        ])
        if r.ok == false { throw SiteAPIError.message(r.error ?? "Could not update user") }
    }

    func adminBackup() async throws -> String {
        let r: AdminOk = try await postJSON("/api/admin/backup", json: [String: String]())
        if r.ok == false { throw SiteAPIError.message(r.error ?? "Backup failed") }
        return r.filename ?? "Backup saved"
    }

    func adminClearCache() async throws {
        let r: AdminOk = try await postJSON("/api/admin/clear_cache", json: [String: String]())
        if r.ok == false { throw SiteAPIError.message(r.error ?? "Could not clear cache") }
    }

    func adminTestEmail() async throws -> String {
        let r: AdminOk = try await postJSON("/api/admin/test_email", json: [String: String]())
        if let err = r.error { throw SiteAPIError.message(err) }
        if let to = r.to { return "Test email sent to \(to)" }
        return "Test email sent"
    }

    func siteUpdates() async throws -> SiteUpdatesPayload {
        try await get("/api/admin/site-updates")
    }

    func sendSiteUpdate(shas: [String], extraNotes: String, usernames: [String], playerNames: [String: String], subject: String, body: String) async throws -> String {
        struct Resp: Decodable {
            var success: Bool?
            var sent: Int?
            var error: String?
            var errors: [String]?
            var usernames: [String]?
        }
        let r: Resp = try await postJSON("/api/admin/site-updates", json: [
            "shas": shas,
            "extra_notes": extraNotes,
            "usernames": usernames,
            "player_names": playerNames,
            "subject": subject,
            "body": body,
        ])
        if r.success == false {
            throw SiteAPIError.message(r.error ?? "Could not send that update")
        }
        let names = (r.usernames ?? []).joined(separator: ", ")
        let sent = r.sent ?? 0
        if let failures = r.errors, !failures.isEmpty {
            return "Sent \(sent), but some failed: \(failures.joined(separator: "; "))"
        }
        return "Sent to \(sent) user(s)\(names.isEmpty ? "" : ": \(names)")"
    }

    func setSiteUserPlayer(username: String, playerName: String) async throws {
        struct Resp: Decodable { var ok: Bool? }
        let _: Resp = try await postJSON("/api/admin/users/player", json: [
            "username": username,
            "player_name": playerName,
        ])
    }

    // MARK: - HTTP

    private static func pathSegment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? ""
    }

    private func url(_ path: String, query: [String: String] = [:]) -> URL {
        var comps = URLComponents(url: baseURL.appendingPathComponent(path.hasPrefix("/") ? String(path.dropFirst()) : path), resolvingAgainstBaseURL: false)!
        // appendingPathComponent strips empty; keep original path
        comps = URLComponents(string: baseURL.absoluteString + (path.hasPrefix("/") ? path : "/" + path))!
        if !query.isEmpty {
            comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        return comps.url!
    }

    private func request(_ path: String, method: String, query: [String: String] = [:], authed: Bool = true, preview: Bool? = nil, shared: SiteSharedStats? = nil) -> URLRequest {
        var query = query
        if let shared {
            query = shared.apiQuery(query)
        } else {
            if preview != false { query = SiteAuthManager.shared.statsFilters.apiQuery(path: path, method: method, query: query) }
            if method == "GET" && (path.hasPrefix("/api/doubles/") || path == "/api/todays_doubles_dashboard") {
                query["division"] = query["division"] ?? UserDefaults.standard.string(forKey: "stats.doublesDivision") ?? "open"
            }
        }
        var req = URLRequest(url: url(path, query: query))
        req.httpMethod = method
        // If the queue worker is offline, the server generates the pet during this request.
        if method == "POST", path.hasPrefix("/api/pets") { req.timeoutInterval = 300 }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("1", forHTTPHeaderField: "X-Stats-Account-Required")
        if method == "GET", shared == nil { req.setValue("1", forHTTPHeaderField: "X-Stats-Local-Snapshot") }
        // Add keeps game history owned, but player suggestions use enabled sources.
        let isPlayerSuggestion = path == "/api/doubles_players"
            || path == "/api/vollis_players"
            || path.hasPrefix("/api/other_game_players/")
        if method == "GET", authed, SiteAuthManager.shared.isLoggedIn,
           (SiteAuthManager.shared.browseSelectedStats || isPlayerSuggestion), preview != false {
            req.setValue("1", forHTTPHeaderField: "X-Stats-Combined")
        } else if method == "GET", authed, SiteAuthManager.shared.isLoggedIn {
            req.setValue("1", forHTTPHeaderField: "X-Stats-Owned")
        }
        let previewPaths = ["/api/account/stats-share", "/api/years", "/api/doubles/", "/api/vollis/", "/api/other/", "/api/volleyball/stats"]
        if preview ?? (token == nil || SiteAuthManager.shared.isPreviewing),
           previewPaths.contains(where: { $0.hasSuffix("/") ? path.hasPrefix($0) : path == $0 }) {
            req.setValue("1", forHTTPHeaderField: "X-Stats-Preview")
        }
        if authed, let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:], preview: Bool? = nil, shared: SiteSharedStats? = nil) async throws -> T {
        let req = request(path, method: "GET", query: query, authed: token != nil, preview: preview, shared: shared)
        return try await decode(req)
    }

    private func getPublic<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        var req = request(path, method: "GET", query: query, preview: false)
        if token == nil { req.setValue(nil, forHTTPHeaderField: "X-Stats-Account-Required") }
        return try await decode(req)
    }

    private func getRaw(_ path: String, query: [String: String] = [:]) async throws -> Data {
        let req = request(path, method: "GET", query: query, authed: token != nil)
        let (data, resp) = try await transport(req, session: session)
        try throwIfNeeded(data, resp)
        return data
    }

    private func getJSON(_ path: String, query: [String: String] = [:]) async throws -> [String: Any] {
        let data = try await getRaw(path, query: query)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func post<T: Decodable, B: Encodable>(_ path: String, body: B, authed: Bool) async throws -> T {
        var req = request(path, method: "POST", authed: authed)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try encoder.encode(body)
        return try await decode(req)
    }

    func recentGameLocations() async throws -> [String] {
        guard token != nil else { return [] }
        struct Recent: Decodable { let locations: [String] }
        var req = request("/api/game-location/recent", method: "GET", preview: false)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 3
        let (data, response) = try await session.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return try decoder.decode(Recent.self, from: data).locations
    }

    /// A short read-only lookup. Never include a location in a URL or offline write queue.
    func nearbyVenue(cell: String) async throws -> String? {
        guard token != nil else { return nil }
        struct Match: Decodable { let place: String? }
        var req = request("/api/game-location/nearby", method: "POST", preview: false)
        req.timeoutInterval = 2.5
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try encoder.encode(["cell": cell])
        let (data, response) = try await session.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try decoder.decode(Match.self, from: data).place
    }

    func requireLocalGameSync() async throws {
        struct Capability: Decodable { var version: Int }
        let capability: Capability = try await get("/api/mobile-sync")
        guard capability.version >= 1 else {
            throw SiteAPIError.message("Games are saved on this phone. Waiting for the website’s sync update.")
        }
    }

    func syncLocalGame(_ game: SiteLocalGame) async throws -> Int {
        var req = request("/api/\(game.kind)/games", method: "POST", authed: true)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = game.body
        req.timeoutInterval = 20
        let (data, response) = try await session.data(for: req)
        try throwIfNeeded(data, response)
        struct Receipt: Decodable { var id: Int; var clientGameId: String; var synced: Bool }
        let receipt = try decoder.decode(Receipt.self, from: data)
        guard receipt.synced, receipt.clientGameId == game.id, receipt.id > 0 else {
            throw SiteAPIError.message("Your game is saved on this phone. Waiting for confirmation from the website.")
        }
        return receipt.id
    }

    private func postJSON<T: Decodable>(_ path: String, json: Any) async throws -> T {
        var req = request(path, method: "POST", authed: true)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: json)
        return try await decode(req)
    }

    private func putJSON<T: Decodable>(_ path: String, json: Any) async throws -> T {
        var req = request(path, method: "PUT", authed: true)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: json)
        return try await decode(req)
    }

    private func delete(_ path: String) async throws {
        let req = request(path, method: "DELETE", authed: true)
        let started = Date()
        defer { SitePerformance.record(SitePerformance.category(req), since: started) }
        let (data, resp) = try await transport(req, session: session)
        try throwIfNeeded(data, resp)
        await recordSuccessfulMutation(req)
    }

    private func upload<T: Decodable>(_ path: String, imageData: Data, filename: String,
                                      name: String? = nil, playerName: String? = nil) async throws -> T {
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = request(path, method: "POST", authed: true)
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        if let name {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"name\"\r\n\r\n\(name)\r\n".utf8))
        }
        if let playerName {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"player_name\"\r\n\r\n\(playerName)\r\n".utf8))
        }
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"photo\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(imageData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body
        return try await decode(req)
    }

    private func transport(_ request: URLRequest, session: URLSession) async throws -> (Data, URLResponse) {
        guard request.httpMethod == "GET" else { return try await session.data(for: request) }
        // Mutations/source changes must not join requests for an older revision.
        let revision = [SiteBrowseCache.shared.generation, SiteBrowseCache.playerSuggestions.generation, SiteBrowseCache.playerDetails.generation,
                        SiteBrowseCache.navigation.generation].map(\.uuidString).joined(separator: ":")
        return try await getRequests.load(key: SiteGETRequests.key(request, revision: revision)) {
            try await session.data(for: request)
        }
    }

    private func decode<T: Decodable>(_ req: URLRequest) async throws -> T {
        let started = Date()
        let category = SitePerformance.category(req)
        defer { SitePerformance.record("request-" + category, since: started) }
        let browsingPaths = ["/api/years", "/api/doubles/", "/api/vollis/", "/api/other/", "/api/volleyball/stats",
                             "/api/doubles_players", "/api/vollis_players", "/api/other_game_players/"]
        let isBrowsing = req.httpMethod == "GET" && browsingPaths.contains {
            $0.hasSuffix("/") ? (req.url?.path.hasPrefix($0) ?? false) : req.url?.path == $0
        }
        let activeSession = isBrowsing ? browsingSession : session
        var boundedRequest = req
        if isBrowsing { boundedRequest.timeoutInterval = 15 }
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await transport(boundedRequest, session: activeSession)
        } catch let error as URLError where isBrowsing && error.code == .timedOut {
            throw SiteAPIError.message("Loading took too long. Pull down to try again.")
        }
        SitePerformance.record("network-" + category, since: started)
        if let timing = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Server-Timing") {
            SitePerformance.logger.info("server category=\(category, privacy: .public) timing=\(timing, privacy: .public)")
        }
        try throwIfNeeded(data, resp)
        await recordSuccessfulMutation(req)
        let decodingStarted = Date()
        defer { SitePerformance.record("decode-" + category, since: decodingStarted) }
        do {
            return try await Task.detached(priority: .userInitiated) {
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                return try decoder.decode(T.self, from: data)
            }.value
        } catch {
            throw SiteAPIError.message("Could not read server response. \(error.localizedDescription)")
        }
    }

    private func recordSuccessfulMutation(_ request: URLRequest) async {
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path ?? ""
        let section = path.split(separator: "/").dropFirst().first.map(String.init)
        let sport = (section == "doubles" || section == "tournaments") ? "doubles" : nil // 1v1 combines Vollis and other volleyball games.
        await Task.detached(priority: .userInitiated) {
            if SiteStatsRefreshPolicy.affectsPlayerSuggestions(method: method, path: path) {
                let parts = path.split(separator: "/")
                let isGameMutation = parts.count >= 3 && parts[0] == "api"
                    && ["doubles", "vollis", "other"].contains(String(parts[1])) && parts[2] == "games"
                if isGameMutation {
                    // Keep the last choices visible while game changes refresh their order.
                    SiteBrowseCache.playerSuggestions.markStale()
                } else {
                    // Renames, player changes, and explicit cache resets must not show old identities.
                    SiteBrowseCache.playerSuggestions.invalidate()
                }
                SiteBrowseCache.navigation.markStale()
            }
            if SiteStatsRefreshPolicy.affectsPlayerDetails(method: method, path: path) {
                SiteBrowseCache.playerDetails.markStale(section: sport)
            }
            if SiteStatsRefreshPolicy.affectsStats(method: method, path: path) {
                SiteBrowseCache.shared.markStale(section: sport)
            }
            if ["POST", "PUT", "DELETE"].contains(method) && (path.contains("/ai/") || path.contains("/ai-library/") || path.contains("/flyers")) {
                SiteBrowseCache.library.markStale()
            }
        }.value
    }

    private func throwIfNeeded(_ data: Data, _ resp: URLResponse) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        if http.statusCode == 401 {
            // Sign-in endpoints also return 401 when Google/Apple verification
            // fails. Keep that explanation instead of asking an already
            // signing-in user to log in again.
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let message = (object["error"] as? String) ?? (object["message"] as? String),
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               message != "Authentication required" {
                throw SiteAPIError.http(401, message)
            }
            throw SiteAPIError.unauthorized
        }
        if (200..<300).contains(http.statusCode) { return }
        if http.statusCode >= 500 {
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let message = object["error"] as? String, !message.isEmpty {
                throw SiteAPIError.message(message)
            }
            throw SiteAPIError.message("Stats is temporarily unavailable. Please try again in a moment. If you were saving a game, check your games before adding it again.")
        }
        if http.statusCode == 404 {
            throw SiteAPIError.message("This item or feature is unavailable. Refresh and try again, or contact support from More → Privacy and safety → Support.")
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let msg = (obj["error"] as? String) ?? (obj["message"] as? String) ?? ""
            throw SiteAPIError.http(http.statusCode, msg)
        }
        throw SiteAPIError.http(http.statusCode, "That request couldn't be completed. Please try again.")
    }
}

final class SiteOfflineQueue: ObservableObject {
    static let shared = SiteOfflineQueue()
    private let key = "com.kt.stats.pa.offline_queue"
    private var flushing = false
    @Published private(set) var syncError: String?
    private var storedItems: [OfflineMutation] = []
    @Published var items: [OfflineMutation] = []

    private init() { load() }

    func clear() {
        items = []
    }

    func selectAccount(_ username: String) {
        items = storedItems.filter { $0.ownerUsername == username }
    }

    func removeAccount(_ username: String) {
        storedItems.removeAll { $0.ownerUsername == username }
        items = []
        save()
    }

    func enqueue(method: String, path: String, body: [String: Any]?) {
        guard let owner = SiteAuthManager.shared.username else { return }
        let data = body.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
        let item = OfflineMutation(id: UUID().uuidString, method: method, path: path, body: data, ownerUsername: owner)
        storedItems.append(item)
        items.append(item)
        save()
    }

    func flush() async {
        guard !flushing else { return }
        flushing = true
        defer { flushing = false }
        let ownerToken = SiteAuthManager.shared.token
        guard ownerToken != nil, !SiteAuthManager.shared.isPreviewing else { return }
        let pending = items
        for item in pending {
            guard SiteAuthManager.shared.token == ownerToken else { return }
            guard item.ownerUsername == SiteAuthManager.shared.username else { continue }
            // A legacy POST may already have reached the server without a
            // response. It has no server receipt, so never blindly replay it.
            if item.method == "POST" {
                syncError = "An older offline game needs review. Check the website before adding it again."
                continue
            }
            do {
                var json: Any = [String: Any]()
                if let body = item.body {
                    json = (try? JSONSerialization.jsonObject(with: body)) ?? [:]
                }
                switch item.method {
                case "POST":
                    struct Msg: Decodable { var message: String? }
                    let _: Msg = try await PythonAnywhereClient.shared.postJSONPublic(item.path, json: json)
                case "PUT":
                    struct Msg: Decodable { var message: String? }
                    let _: Msg = try await PythonAnywhereClient.shared.putJSONPublic(item.path, json: json)
                case "DELETE":
                    try await PythonAnywhereClient.shared.deletePublic(item.path)
                default:
                    break
                }
                await MainActor.run {
                    storedItems.removeAll { $0.id == item.id }
                    items.removeAll { $0.id == item.id }
                    save()
                }
            } catch {
                break
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(storedItems) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([OfflineMutation].self, from: data) else { return }
        let previousOwner = UserDefaults.standard.string(forKey: "com.kt.stats.pa.username")
        storedItems = decoded.map { item in
            var owned = item
            if owned.ownerUsername == nil { owned.ownerUsername = previousOwner }
            return owned
        }
        if let previousOwner { selectAccount(previousOwner) }
    }
}

extension PythonAnywhereClient {
    func postJSONPublic<T: Decodable>(_ path: String, json: Any) async throws -> T {
        try await postJSON(path, json: json)
    }
    func putJSONPublic<T: Decodable>(_ path: String, json: Any) async throws -> T {
        try await putJSON(path, json: json)
    }
    func deletePublic(_ path: String) async throws {
        try await delete(path)
    }
}

nonisolated enum SitePerformance {
    static let logger = Logger(subsystem: "stats.performance", category: "loading")
    static func category(_ request: URLRequest) -> String {
        let parts = request.url?.path.split(separator: "/").map(String.init) ?? []
        var label = Array(parts.prefix(2))
        if parts.count >= 3, ["doubles", "vollis", "other", "volleyball"].contains(parts[1]),
           ["stats", "games", "players"].contains(parts[2]) { label.append(parts[2]) }
        return (request.httpMethod ?? "GET") + "-" + label.joined(separator: "/")
    }

    static func record(_ action: String, since start: Date) {
        let milliseconds = Date().timeIntervalSince(start) * 1000
        logger.info("action=\(action, privacy: .public) milliseconds=\(milliseconds, privacy: .public)")
    }
}
