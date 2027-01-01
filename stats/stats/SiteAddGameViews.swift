import SwiftUI
import Combine

struct SiteAddDoublesView: View {
    var gameToEdit: DoublesGame?
    var header: AnyView? = nil
    var showsHistory = true
    var tournament: Binding<TournamentCard?>? = nil
    @State private var pool = ""
    var onSavingChanged: (Bool) -> Void = { _ in }
    var onDone: () -> Void

    enum Field: Hashable {
        case w1, w2, l1, l2, wScore, lScore, comment, location
    }

    @State private var winner1 = ""
    @State private var winner2 = ""
    @State private var loser1 = ""
    @State private var loser2 = ""
    @State private var winnerScore: Int?
    @State private var loserScore: Int?
    @State private var comments = ""
    @StateObject private var gameLocation = SiteGameLocation()
    @State private var gameTime = SiteGameTime()
    @State private var players: [String] = []
    @State private var playerSuggestionsRevision = UUID()
    @State private var error: String?
    @State private var banner: String?
    @State private var bannerIsError = false
    @State private var saving = false
    @State private var successTick = 0
    @Environment(\.gameSaveStatus) private var gameSaveStatus
    @State private var rematch: (String, String, String, String)?
    @State private var today: TodaysDoublesDashboard?
    @State private var todayRequest = UUID()
    @FocusState private var focused: Field?
    @ObservedObject private var network = NetworkMonitor.shared
    @ObservedObject private var queue = SiteOfflineQueue.shared
    @ObservedObject private var auth = SiteAuthManager.shared
    @ObservedObject private var localGames = SiteLocalGameStore.shared

    private var todayDivision: String {
        tournament?.wrappedValue?.division ?? UserDefaults.standard.string(forKey: "stats.doublesDivision") ?? "open"
    }

    private var displayedToday: TodaysDoublesDashboard? {
        let selection = SiteLocalSelection(section: .doubles, year: "All years", division: todayDivision)
        let missing = SiteLocalStats.missing(localGames.games, included: today?.syncedLocalGameIds).filter { selection.matches($0, today: true) }
        guard today != nil || !missing.isEmpty else { return nil }
        let savedToday = (today?.games ?? []).filter { siteIsToday($0.date) }
        let savedStats = savedToday.count == (today?.games.count ?? 0) ? (today?.stats ?? []) : []
        return TodaysDoublesDashboard(year: today?.year ?? "", stats: SiteLocalStats.rows(savedStats, adding: missing), games: siteGamesByTime(missing.reversed().compactMap { $0.doublesGame }, savedToday) { $0.gameDate })
    }

    private var winnerChips: [Int] { tournament == nil ? [21, 15, 22, 23, 16] : [21, 22, 23, 24, 25] }
    private var formHeader: AnyView? {
        guard let card = tournament?.wrappedValue else { return header }
        return AnyView(VStack(alignment: .leading, spacing: 8) {
            tournamentHeader(card)
        }.padding(.horizontal).padding(.top).id(SiteAddFormScrollAnchor.gameTabs))
    }

    private var winningChoices: [Int] {
        let scores = siteWinnerScores(value: winnerScore, defaults: winnerChips)
        return tournament == nil ? scores : scores.filter { $0 >= 21 }
    }

    private var losingChoices: [Int] {
        let scores = siteLoserScores(winner: winnerScore)
        guard tournament != nil, let winnerScore, winnerScore >= 21 else { return scores }
        return scores + [winnerScore - 1]
    }

    var body: some View {
        SiteAddFormScrollView(focused: focused, firstField: .w1, header: formHeader) {
            VStack(alignment: .leading, spacing: 14) {
                SiteContentCard(title: tournament?.wrappedValue?.name ?? "Doubles game") {
                    if let error {
                        SiteAddBanner(text: error, isError: true)
                    }

                    playerRow("Winner 1", text: $winner1, field: .w1, next: .w2)
                    playerRow("Winner 2", text: $winner2, field: .w2, next: .l1)
                    playerRow("Loser 1", text: $loser1, field: .l1, next: .l2)
                    playerRow("Loser 2", text: $loser2, field: .l2, next: .wScore)

                    SiteAddScoreRow(label: "Winners' score", value: $winnerScore, field: .wScore, focus: $focused, submit: .next, onSubmit: { advance(to: .lScore) }, onFocus: {})
                    if focused == .wScore {
                        SiteAddScoreChips(scores: winningChoices, selected: winnerScore) { s in
                            winnerScore = s
                            if gameToEdit == nil { advance(to: .lScore) }
                        }
                    }

                    SiteAddScoreRow(label: "Losers' score", value: $loserScore, field: .lScore, focus: $focused, submit: .done, onSubmit: { focused = nil }, onFocus: {})
                    if focused == .lScore {
                        SiteAddScoreChips(scores: losingChoices, selected: loserScore) { s in
                            loserScore = s
                            focused = nil
                        }
                    }

                    SiteAddCommentRow(text: $comments, field: .comment, focus: $focused)
                    if tournament == nil {
                        SiteGameLocationRow(location: gameLocation, isNew: gameToEdit == nil, field: Field.location, focus: $focused) {
                            Task { await save() }
                        }
                        SiteGameTimeRow(time: $gameTime, original: gameToEdit?.gameDate) { focused = nil }
                    }

                    HStack(spacing: 8) {
                        SiteAddActionButton(title: saving ? "Saving…" : (gameToEdit == nil ? "Save" : "Update"), filled: true, disabled: saving) {
                            Task { await save() }
                        }
                        if tournament == nil {
                            SiteAddActionButton(title: "Rematch", disabled: rematch == nil && today?.games.first == nil) {
                                applyRematch()
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        SiteAddActionButton(title: "Swap W/L") { swapSides() }
                        SiteAddActionButton(title: "Clear") { clearForm(focusFirst: true) }
                    }

                }
                .disabled(saving)

                if showsHistory, let today = displayedToday, !today.stats.isEmpty || !today.games.isEmpty {
                    todayBoard(today)
                }
            }
            .padding()
            .padding(.bottom, 40)
        }
        .sensoryFeedback(.success, trigger: successTick)
        .onChange(of: saving) { _, value in onSavingChanged(value) }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    focused = nil
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                }
                .accessibilityLabel("Hide keyboard")
            }
        }
        .task { await bootstrap() }
        .task(id: "\(auth.playerSuggestionsScope)-\(playerSuggestionsRevision)") {
            guard tournament == nil else { return }
            let client = PythonAnywhereClient.shared
            let key = client.doublesPlayersCacheKey
            players = client.cachedDoublesPlayers
            if let refreshed = try? await client.doublesPlayers(),
               !Task.isCancelled, key == client.doublesPlayersCacheKey {
                players = refreshed
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: SiteBrowseCache.didChange, object: SiteBrowseCache.playerSuggestions)
            .receive(on: RunLoop.main)) { _ in playerSuggestionsRevision = UUID() }
        .onChange(of: gameToEdit?.id) { _, _ in applyEdit() }
        .onAppear {
            if gameToEdit == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = .w1 }
            }
        }
    }

    @ViewBuilder
    private func tournamentHeader(_ card: TournamentCard) -> some View {
        Text(["\(card.stage) · \(card.played)/10", card.day, card.location]
            .filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.subheadline).foregroundStyle(.secondary)
        if !card.ready {
            Picker("Pool", selection: $pool) {
                Text("Auto").tag("")
                ForEach(["A", "B"], id: \.self) { letter in
                    if card.openGames.contains(where: { $0.title == "Pool " + letter }) {
                        Text("Pool " + letter).tag(letter)
                    }
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: pool) { _, selected in
                guard !selected.isEmpty else { return }
                let available = card.entryPlayers(pool: selected, previous: [])
                if [winner1, winner2, loser1, loser2].contains(where: { !$0.isEmpty && !available.contains($0) }) {
                    winner1 = ""; winner2 = ""; loser1 = ""; loser2 = ""
                    focused = .w1
                }
            }
        }
    }

    @ViewBuilder
    private func playerRow(_ label: String, text: Binding<String>, field: Field, next: Field) -> some View {
        SiteAddTextRow(label: label, text: text, field: field, focus: $focused, submit: .done, onSubmit: {
            focused = nil
        })
        if focused == field {
            SiteAddSuggestionList(names: suggestions(for: text.wrappedValue, field: field)) { name in
                text.wrappedValue = name
                if gameToEdit == nil { advance(to: next) }
            }
        }
    }

    @ViewBuilder
    private func todayBoard(_ dash: TodaysDoublesDashboard) -> some View {
        VStack(spacing: 20) {
            RankingTable(title: "Today's Stats", rows: dash.stats, showRating: true,
                         showPlusMinus: true, sortLikeToday: true,
                         year: String(Calendar.current.component(.year, from: Date())), section: .doubles)
                .padding(.horizontal, -16)
            if tournament == nil {
                todayGames(dash)
            }
        }
        .padding(.top, 12)
    }

    private func todayGames(_ dash: TodaysDoublesDashboard) -> some View {
        SiteExpandableSection(title: "Games", count: dash.games.count, subtitle: "Today") {
            if dash.games.isEmpty {
                Text("No doubles played today yet.").foregroundStyle(.secondary).padding()
            } else {
                ForEach(dash.games) { game in
                    VStack(alignment: .leading, spacing: 0) {
                        DoublesGameRow(game: game, year: String(Calendar.current.component(.year, from: Date())), section: .doubles)
                        SiteAddGameEditButton(game: .doubles(game), disabled: saving) {
                            await refreshToday()
                        }
                    }
                }
            }
        }
    }

    private func suggestions(for query: String, field: Field) -> [String] {
        let others: [String] = {
            switch field {
            case .w1: return [winner2, loser1, loser2]
            case .w2: return [winner1, loser1, loser2]
            case .l1: return [winner1, winner2, loser2]
            case .l2: return [winner1, winner2, loser1]
            default: return []
            }
        }()
        if let card = tournament?.wrappedValue, let index = [Field.w1, .w2, .l1, .l2].firstIndex(of: field) {
            let previous = Array([winner1, winner2, loser1, loser2].prefix(index))
            return siteFilterPlayers(card.entryPlayers(pool: pool, previous: previous), query: query, excluding: others)
        }
        return siteFilterPlayers(players, query: query, excluding: others)
    }

    private func advance(to field: Field) {
        focused = field
    }

    private func bootstrap() async {
        applyEdit()
        await refreshToday()
        if rematch == nil, let g = today?.games.first {
            rematch = (g.winner1 ?? "", g.winner2 ?? "", g.loser1 ?? "", g.loser2 ?? "")
        }
    }

    private func refreshToday() async {
        guard showsHistory else { return }
        let cache = SiteBrowseCache.shared
        let request = UUID()
        todayRequest = request
        let scope = auth.browseCacheScope
        let division = todayDivision
        let key = scope + "-doubles-add-today-" + division + "-" + SiteStatsFilters.day(Date())
        let generation = cache.generation
        if today == nil, let cached = await cache.loadAsync(TodaysDoublesDashboard.self, key: key)?.value,
           request == todayRequest, scope == auth.browseCacheScope { today = cached }
        guard network.isConnected, request == todayRequest, scope == auth.browseCacheScope else { return }
        if let result = try? await PythonAnywhereClient.shared.todaysDoublesDashboard(division: division),
           request == todayRequest, scope == auth.browseCacheScope {
            today = result
            await cache.saveAsync(result, key: key, generation: generation)
        }
    }

    private func applyEdit() {
        gameTime = SiteGameTime()
        guard let g = gameToEdit else { return }
        winner1 = g.winner1 ?? ""; winner2 = g.winner2 ?? ""
        loser1 = g.loser1 ?? ""; loser2 = g.loser2 ?? ""
        winnerScore = g.winnerScore; loserScore = g.loserScore
        comments = g.comment
        gameLocation.enter(g.location ?? "")
    }

    private func applyRematch() {
        let r = rematch ?? {
            guard let g = today?.games.first else { return nil }
            return (g.winner1 ?? "", g.winner2 ?? "", g.loser1 ?? "", g.loser2 ?? "")
        }()
        guard let r else { return }
        winner1 = r.0; winner2 = r.1; loser1 = r.2; loser2 = r.3
        winnerScore = nil; loserScore = nil; comments = ""
        focused = .wScore
    }

    private func swapSides() {
        swap(&winner1, &loser1)
        swap(&winner2, &loser2)
        swap(&winnerScore, &loserScore)
    }

    private func clearForm(focusFirst: Bool) {
        gameTime = SiteGameTime()
        winner1 = ""; winner2 = ""; loser1 = ""; loser2 = ""
        winnerScore = nil; loserScore = nil; comments = ""
        gameLocation.nextGame()
        error = nil
        if focusFirst { focused = .w1 }
    }

    private func save() async {
        guard !saving else { return }
        guard let ws = winnerScore, let ls = loserScore, ws > ls else {
            error = "Winner score must be greater than loser score."
            return
        }
        let names = [winner1, winner2, loser1, loser2].map { $0.trimmingCharacters(in: .whitespaces) }
        guard Set(names.map { $0.lowercased() }).count == 4, names.allSatisfy({ !$0.isEmpty }) else {
            error = "Four unique player names required."
            return
        }
        if tournament == nil && gameToEdit == nil && gameLocation.reviewBeforeSave() {
            focused = nil
            return
        }
        var savedGame: SiteSavedGameReceipt?
        saving = true
        banner = nil
        error = nil
        gameLocation.cancel()
        let cleanLocation = tournament?.wrappedValue?.location ?? SiteGameLocationLabel.shared.normalized(gameLocation.text)
        var fields: [String: Any] = [
            "winner1": names[0], "winner2": names[1],
            "loser1": names[2], "loser2": names[3],
            "winner_score": ws, "loser_score": ls,
            "comments": comments,
            "location": cleanLocation,
        ]
        gameTime.apply(to: &fields, editing: gameToEdit != nil, original: gameToEdit?.gameDate)
        focused = nil
        if gameToEdit == nil {
            savedGame = SiteSavedGameReceipt(title: "Doubles", status: "Saving…", isSaving: true,
                winners: "\(names[0]) & \(names[1])", losers: "\(names[2]) & \(names[3])",
                winnerScore: ws, loserScore: ls, location: cleanLocation, comment: comments,
                onAddAnother: { focused = .w1 })
        }
        if let savedGame { gameSaveStatus(savedGame) }
        do {
            if let tournament {
                guard let card = tournament.wrappedValue else { throw URLError(.cancelled) }
                let token = auth.token
                fields["action"] = "add"
                fields["pool"] = pool
                let result = try await PythonAnywhereClient.shared.updateTournament(card, fields: fields)
                guard auth.token == token else { throw URLError(.cancelled) }
                if let id = result.addedGameId, let game = result.games.first(where: { $0.gameId == id }) {
                    savedGame?.title = game.heading
                }
                if !result.openGames.contains(where: { $0.title == "Pool " + pool }) { pool = "" }
                tournament.wrappedValue = result
                banner = "\(result.stage) · \(result.played)/10"
            } else if !network.isConnected, let g = gameToEdit {
                queue.enqueue(method: "PUT", path: "/api/doubles/games/\(g.id)", body: fields)
                banner = "Saved offline — will sync"
            } else if let g = gameToEdit {
                _ = try await PythonAnywhereClient.shared.updateDoubles(id: g.id, fields: fields)
                banner = "Game saved"
            } else {
                try await PythonAnywhereClient.shared.createDoubles(fields)
                banner = "Saved on this phone — waiting to sync"
            }
        } catch {
            savedGame?.status = error.localizedDescription
            savedGame?.isSaving = false
            savedGame?.isError = true
            if let savedGame { gameSaveStatus(savedGame) }
            saving = false
            banner = nil
            self.error = error.localizedDescription
            return
        }
        siteRememberGameLocation(cleanLocation)
        saving = false
        rematch = (names[0], names[1], names[2], names[3])
        sitePromote(names, in: &players)
        savedGame?.status = banner ?? "Game saved"
        savedGame?.isSaving = false
        if let savedGame { gameSaveStatus(savedGame) }
        clearForm(focusFirst: false)
        bannerIsError = false
        successTick += 1
        if tournament != nil {
            await refreshToday()
            return
        }
        if gameToEdit != nil { onDone() }
        // Refresh failures must not undo the confirmed save or block the next entry.
        players = (try? await PythonAnywhereClient.shared.doublesPlayers()) ?? players
        await refreshToday()
    }
}

struct SiteAddVollisView: View {
    var gameToEdit: VollisGame?
    var header: AnyView? = nil
    var showsHistory = true
    var onSavingChanged: (Bool) -> Void = { _ in }
    var onDone: () -> Void

    enum Field: Hashable { case winner, loser, wScore, lScore, location }

    @State private var winner = ""
    @State private var loser = ""
    @State private var winnerScore: Int?
    @State private var loserScore: Int?
    @StateObject private var gameLocation = SiteGameLocation()
    @State private var gameTime = SiteGameTime()
    @State private var players: [String] = []
    @State private var playerSuggestionsRevision = UUID()
    @State private var todayGames: [VollisGame] = []
    @State private var includedToday: [String]? = nil
    private var displayedTodayGames: [VollisGame] {
        let selection = SiteLocalSelection(section: .vollis, year: "All years", game: "Vollis")
        let missing = SiteLocalStats.missing(localGames.games, included: includedToday).filter { selection.matches($0, today: true) }
        return siteGamesByTime(missing.reversed().compactMap { $0.vollisGame }, todayGames) { $0.gameDate }
    }
    @State private var error: String?
    @State private var banner: String?
    @State private var saving = false
    @State private var successTick = 0
    @Environment(\.gameSaveStatus) private var gameSaveStatus
    @FocusState private var focused: Field?
    @ObservedObject private var auth = SiteAuthManager.shared
    @ObservedObject private var localGames = SiteLocalGameStore.shared

    private let winnerChips = Array(11...21)

    var body: some View {
        SiteAddFormScrollView(focused: focused, firstField: .winner, header: header) {
            VStack(alignment: .leading, spacing: 14) {
                SiteContentCard(title: "Vollis game") {
                    if let error { SiteAddBanner(text: error, isError: true) }

                    SiteAddTextRow(label: "Winner", text: $winner, field: .winner, focus: $focused, submit: .done, onSubmit: {
                        focused = nil
                    })
                    if focused == .winner {
                        SiteAddSuggestionList(names: siteFilterPlayers(players, query: winner, excluding: [loser])) { name in
                            winner = name
                            if gameToEdit == nil { focused = .loser }
                        }
                    }

                    SiteAddTextRow(label: "Loser", text: $loser, field: .loser, focus: $focused, submit: .done, onSubmit: {
                        focused = nil
                    })
                    if focused == .loser {
                        SiteAddSuggestionList(names: siteFilterPlayers(players, query: loser, excluding: [winner])) { name in
                            loser = name
                            if gameToEdit == nil { focused = .wScore }
                        }
                    }

                    SiteAddScoreRow(label: "Winner's score", value: $winnerScore, field: .wScore, focus: $focused, onSubmit: { focused = .lScore })
                    if focused == .wScore {
                        SiteAddScoreChips(scores: siteWinnerScores(value: winnerScore, defaults: winnerChips), selected: winnerScore) { s in
                            winnerScore = s
                            if gameToEdit == nil { focused = .lScore }
                        }
                    }

                    SiteAddScoreRow(label: "Loser's score", value: $loserScore, field: .lScore, focus: $focused, submit: .next, onSubmit: { focused = .location })
                    if focused == .lScore {
                        SiteAddScoreChips(scores: siteLoserScores(winner: winnerScore ?? 11), selected: loserScore) { s in
                            loserScore = s
                            focused = nil
                        }
                    }

                    SiteGameLocationRow(location: gameLocation, isNew: gameToEdit == nil, field: Field.location, focus: $focused) {
                        Task { await save() }
                    }
                    SiteGameTimeRow(time: $gameTime, original: gameToEdit?.gameDate) { focused = nil }

                    HStack(spacing: 8) {
                        SiteAddActionButton(title: saving ? "Saving…" : (gameToEdit == nil ? "Save" : "Update"), filled: true, disabled: saving || !auth.isLoggedIn) {
                            Task { await save() }
                        }
                        SiteAddActionButton(title: "Clear") {
                            clearForm()
                        }
                    }

                }
                .disabled(saving)

                if showsHistory, !displayedTodayGames.isEmpty {
                    SiteExpandableSection(title: "Games", count: displayedTodayGames.count, subtitle: "Today") {
                        ForEach(displayedTodayGames) { g in
                            VStack(alignment: .leading, spacing: 0) {
                                VollisGameRow(game: g)
                                SiteAddGameEditButton(game: .vollis(g), disabled: saving) {
                                    await refreshToday()
                                }
                            }
                        }
                    }
                }
            }
            .padding()
            .padding(.bottom, 40)
        }
        .sensoryFeedback(.success, trigger: successTick)
        .onChange(of: saving) { _, value in onSavingChanged(value) }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    focused = nil
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                }
                .accessibilityLabel("Hide keyboard")
            }
        }
        .task { await load() }
        .task(id: "\(auth.playerSuggestionsScope)-\(playerSuggestionsRevision)") { await refreshPlayers() }
        .onReceive(NotificationCenter.default.publisher(for: SiteBrowseCache.didChange, object: SiteBrowseCache.playerSuggestions)
            .receive(on: RunLoop.main)) { _ in playerSuggestionsRevision = UUID() }
        .onChange(of: auth.statsViewRevision) { _, _ in
            Task { await refreshToday() }
        }
        .onAppear {
            if gameToEdit == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = .winner }
            }
        }
    }

    private func load() async {
        if let g = gameToEdit {
            winner = g.winner ?? ""; loser = g.loser ?? ""
            winnerScore = g.winnerScore; loserScore = g.loserScore
            gameLocation.enter(g.location ?? "")
        }
        await refreshToday()
    }

    private func refreshPlayers() async {
        let client = PythonAnywhereClient.shared
        let key = client.vollisPlayersCacheKey
        players = client.cachedVollisPlayers
        if let refreshed = try? await client.vollisPlayers(),
           !Task.isCancelled, key == client.vollisPlayersCacheKey {
            players = refreshed
        }
    }

    private func refreshToday() async {
        guard showsHistory else { return }
        let year = String(Calendar.current.component(.year, from: Date()))
        guard NetworkMonitor.shared.isConnected else { return }
        if let all = try? await PythonAnywhereClient.shared.vollisGames(year: year, preview: false) {
            todayGames = all.games.filter { siteIsToday($0.date) }
            includedToday = all.syncedLocalGameIds
        }
    }

    private func clearForm() {
        gameTime = SiteGameTime()
        winner = ""; loser = ""
        winnerScore = nil; loserScore = nil
        gameLocation.nextGame()
        error = nil
        focused = .winner
    }

    private func save() async {
        guard !saving else { return }
        let w = winner.trimmingCharacters(in: .whitespaces)
        let l = loser.trimmingCharacters(in: .whitespaces)
        guard let ws = winnerScore, let ls = loserScore, ws > ls, w != l, !w.isEmpty, !l.isEmpty else {
            error = "Check names and scores."
            return
        }
        if gameToEdit == nil && gameLocation.reviewBeforeSave() {
            focused = nil
            return
        }
        var savedGame: SiteSavedGameReceipt?
        saving = true
        banner = nil
        error = nil
        gameLocation.cancel()
        let cleanLocation = SiteGameLocationLabel.shared.normalized(gameLocation.text)
        var fields: [String: Any] = [
            "winner": w, "loser": l,
            "winner_score": ws, "loser_score": ls,
            "location": cleanLocation,
        ]
        gameTime.apply(to: &fields, editing: gameToEdit != nil, original: gameToEdit?.gameDate)
        focused = nil
        if gameToEdit == nil {
            savedGame = SiteSavedGameReceipt(title: "Vollis", status: "Saving…", isSaving: true, winners: w, losers: l,
                winnerScore: ws, loserScore: ls, location: cleanLocation,
                onAddAnother: { focused = .winner })
        }
        if let savedGame { gameSaveStatus(savedGame) }
        do {
            if let g = gameToEdit {
                try await PythonAnywhereClient.shared.updateVollis(id: g.id, fields: fields)
            } else {
                try await PythonAnywhereClient.shared.createVollis(fields)
            }
        } catch {
            savedGame?.status = error.localizedDescription
            savedGame?.isSaving = false
            savedGame?.isError = true
            if let savedGame { gameSaveStatus(savedGame) }
            saving = false
            self.error = error.localizedDescription
            return
        }
        siteRememberGameLocation(cleanLocation)
        saving = false
        banner = "Game saved"
        successTick += 1
        sitePromote([w, l], in: &players)
        savedGame?.status = "Saved on this phone — waiting to sync"
        savedGame?.isSaving = false
        if let savedGame { gameSaveStatus(savedGame) }
        clearForm()
        focused = nil
        if gameToEdit != nil { onDone() }
        await refreshPlayers()
        await refreshToday()
    }
}

struct SiteAddOtherView: View {
    var gameToEdit: OtherGame? = nil
    var oneOnOneOnly = false
    var header: AnyView? = nil
    var showsHistory = true
    var onSavingChanged: (Bool) -> Void = { _ in }
    var onDone: () -> Void = {}

    enum Field: Hashable {
        case gameName, gameType, winner(Int), loser(Int), winnerIndiv(Int), loserIndiv(Int), teamW, teamL, comment, location
    }

    @State private var gameType = ""
    @State private var gameName = ""
    @State private var didOpenEntry = false
    @State private var scoreType = "team"
    @State private var isTie = false
    @State private var winners: [String] = [""]
    @State private var losers: [String] = [""]
    @State private var winnerIndiv: [Int?] = [nil]
    @State private var loserIndiv: [Int?] = [nil]
    @State private var teamWinnerScore: Int?
    @State private var teamLoserScore: Int?
    @State private var comment = ""
    @StateObject private var gameLocation = SiteGameLocation()
    @State private var gameTime = SiteGameTime()
    @State private var knownNames: [String] = PythonAnywhereClient.shared.cachedOtherGameCatalog?.suggestedNames ?? []
    @State private var knownFormats: [String] = PythonAnywhereClient.shared.cachedOtherGameCatalog?.oneOnOneFormats ?? ["Vollis"]
    @State private var loadingGameNames = false
    @State private var gameNamesError: String?
    @State private var knownTypes: [String] = []
    @State private var entryDefaults: [String: PythonAnywhereClient.OtherGameEntryInfo] = [:]
    @State private var players: [String] = []
    @State private var playerGameName = ""
    @State private var playerSuggestionsRevision = UUID()
    @State private var winnerChips: [Int] = [21, 25, 15, 18, 20]
    @State private var loserChips: [Int] = [19, 23, 12, 16, 17]
    @State private var indivChips: [Int] = Array(0...10)
    @State private var error: String?
    @State private var banner: String?
    @State private var saving = false
    @State private var successTick = 0
    @Environment(\.gameSaveStatus) private var gameSaveStatus
    @State private var todayGames: [OtherGame] = []
    @State private var todayVollisGames: [VollisGame] = []
    @State private var includedOtherToday: [String]? = nil
    @State private var includedVollisToday: [String]? = nil
    private var displayedTodayGames: [OtherGame] {
        let missing = SiteLocalStats.missing(localGames.games, included: includedOtherToday).filter {
            $0.kind == "other" && $0.day == SiteStatsFilters.day(Date()) && (!oneOnOneOnly || $0.oneOnOne)
        }
        return siteGamesByTime(missing.reversed().compactMap { $0.otherGame }, todayGames) { $0.gameDate ?? $0.gameDateOnly }
    }
    private var displayedTodayVollis: [VollisGame] {
        let missing = SiteLocalStats.missing(localGames.games, included: includedVollisToday).filter {
            $0.kind == "vollis" && $0.day == SiteStatsFilters.day(Date())
        }
        return siteGamesByTime(missing.reversed().compactMap { $0.vollisGame }, todayVollisGames) { $0.gameDate }
    }
    @ObservedObject private var auth = SiteAuthManager.shared
    @ObservedObject private var localGames = SiteLocalGameStore.shared

    private var isVollis: Bool {
        gameToEdit == nil && gameName.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("Vollis") == .orderedSame
    }

    private var allowsTie: Bool {
        OtherGame.allowsTie(gameType: gameType, gameName: gameName, oneOnOne: oneOnOneOnly)
    }

    private var scoreEntry: SiteOtherScoreEntry {
        SiteOtherScoreEntry(gameName: gameName, scoreType: scoreType,
                            winnerCount: winners.count, loserCount: losers.count, isTie: isTie)
    }

    private var playerSuggestionsKey: String {
        guard !playerGameName.isEmpty else { return "" }
        let client = PythonAnywhereClient.shared
        return isVollis ? client.vollisPlayersCacheKey : client.otherGamePlayersCacheKey(gameName: playerGameName)
    }
    @FocusState private var focused: Field?

    private var gameNameSuggestions: [String] {
        if oneOnOneOnly {
            return siteFilterPlayers(knownFormats, query: gameName, excluding: [])
        }
        let query = gameName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return knownNames.filter { query.isEmpty || $0.lowercased().contains(query) }
    }

    var body: some View {
        SiteAddFormScrollView(focused: focused, firstField: .gameName, header: header) {
            VStack(alignment: .leading, spacing: 14) {
                SiteContentCard(title: oneOnOneOnly ? "1v1 volleyball" : "Other game") {
                    if let error { SiteAddBanner(text: error, isError: true) }

                    SiteAddTextRow(label: oneOnOneOnly ? "Volleyball format" : "Game name", text: $gameName, field: .gameName, focus: $focused, submit: .done, onSubmit: {
                        focused = nil
                        Task { await applyGameName(advanceFocus: false) }
                    })
                    .task {
                        // Apply focus once the field has joined the view hierarchy.
                        await Task.yield()
                        guard !Task.isCancelled, gameToEdit == nil else { return }
                        // A tab switch must not overwrite a draft or undo Clear.
                        if !didOpenEntry, !oneOnOneOnly, let setup = localGames.games.last?.todayOtherGameSetup {
                            applySetup(setup)
                        }
                        didOpenEntry = true
                        if oneOnOneOnly || gameName.isEmpty { focused = .gameName }
                    }
                    if focused == .gameName {
                        SiteAddSuggestionList(names: gameNameSuggestions) { name in
                            gameName = name
                            Task { await applyGameName() }
                        }
                    }
                    if loadingGameNames {
                        ProgressView("Loading game names…")
                    } else if let gameNamesError {
                        Text(gameNamesError).font(.footnote).foregroundStyle(.secondary)
                        Button("Retry loading game names") {
                            Task { await loadGameNames() }
                        }
                    }

                    if !isVollis && !oneOnOneOnly {
                        SiteAddTextRow(label: "Game type", text: $gameType, field: .gameType, focus: $focused, submit: .done, onSubmit: {
                            focused = nil
                        })
                        if focused == .gameType {
                            SiteAddSuggestionList(names: siteFilterPlayers(knownTypes, query: gameType, excluding: [])) { type in
                                gameType = type
                                focused = .winner(0)
                            }
                        }
                    }

                    if !isVollis && !oneOnOneOnly {
                        Picker("Scoring", selection: $scoreType) {
                            Text("Team").tag("team")
                            Text("Individual").tag("individual")
                            Text("None").tag("none")
                        }
                        .pickerStyle(.segmented)
                    }

                    if allowsTie {
                        Picker("Result", selection: $isTie) {
                            Text("Win / loss").tag(false)
                            Text("Tie").tag(true)
                        }
                        .pickerStyle(.segmented)
                        if isTie {
                            Text("Both sides tied. Enter equal scores, such as 1–1.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    Text(isTie ? "Side 1" : "Winners").font(.headline)
                    ForEach(winners.indices, id: \.self) { i in
                        playerSlot(side: .winner, index: i)
                    }
                    if !isVollis && !oneOnOneOnly {
                        Button(isTie ? "Add player to side 1" : "Add winner") { addSlot(winner: true) }
                            .font(.subheadline)
                    }

                    Text(isTie ? "Side 2" : "Losers").font(.headline)
                    ForEach(losers.indices, id: \.self) { i in
                        playerSlot(side: .loser, index: i)
                    }
                    if !isVollis && !oneOnOneOnly {
                        Button(isTie ? "Add player to side 2" : "Add loser") { addSlot(winner: false) }
                            .font(.subheadline)
                    }

                    if scoreEntry.scoresAfterPlayers {
                        if scoreType == "individual" {
                            sideScores(winner: $winnerIndiv[0], loser: $loserIndiv[0], defaults: indivChips)
                        } else {
                            sideScores(winner: $teamWinnerScore, loser: $teamLoserScore, defaults: winnerChips)
                        }
                    }

                    if !isVollis {
                        SiteAddCommentRow(text: $comment, field: .comment, focus: $focused)
                    }
                    SiteGameLocationRow(location: gameLocation, isNew: gameToEdit == nil, field: Field.location, focus: $focused) {
                        Task { await save() }
                    }
                    SiteGameTimeRow(time: $gameTime, original: gameToEdit?.gameDate ?? gameToEdit?.gameDateOnly) { focused = nil }

                    HStack(spacing: 8) {
                        SiteAddActionButton(title: saving ? "Saving…" : (gameToEdit == nil ? "Save" : "Update"), filled: true, disabled: saving) { Task { await save() } }
                        SiteAddActionButton(title: "Clear") {
                            clearForm()
                            focused = .gameName
                        }
                    }

                }
                .disabled(saving)

                if showsHistory, !displayedTodayVollis.isEmpty {
                    SiteExpandableSection(title: "Vollis games", count: displayedTodayVollis.count, subtitle: "Today") {
                        ForEach(displayedTodayVollis) { game in
                            VStack(alignment: .leading, spacing: 0) {
                                VollisGameRow(game: game)
                                SiteAddGameEditButton(game: .vollis(game), disabled: saving) {
                                    await refreshToday()
                                }
                            }
                        }
                    }
                }
                if showsHistory, !displayedTodayGames.isEmpty {
                    SiteContentCard(title: "Today's Games") {
                    ForEach(displayedTodayGames) { g in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.gameName ?? "").font(.subheadline.weight(.semibold))
                            if g.isTie { Text("Tie").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                            Text(g.displayWinners.joined(separator: " ")).foregroundStyle(g.isTie ? Color.primary : .green).font(.caption)
                            Text(g.displayLosers.joined(separator: " ")).foregroundStyle(g.isTie ? Color.primary : .red).font(.caption)
                        }
                        .padding(.vertical, 4)
                        SiteAddGameEditButton(game: .other(g), disabled: saving) {
                            await refreshToday()
                        }
                    }
                    }
                }
            }
            .padding()
            .padding(.bottom, 40)
        }
        .sensoryFeedback(.success, trigger: successTick)
        .onChange(of: saving) { _, value in onSavingChanged(value) }
        .onChange(of: allowsTie) { _, allowed in if !allowed { isTie = false } }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    focused = nil
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                }
                .accessibilityLabel("Hide keyboard")
            }
        }
        .onChange(of: gameName) { _, _ in
            if isVollis { configureVollis() }
            // Clearing the suggested name should also release its scoring and team sizes.
            if gameName.isEmpty, !playerGameName.isEmpty, gameToEdit == nil, !oneOnOneOnly,
               winners.allSatisfy(\.isEmpty), losers.allSatisfy(\.isEmpty),
               teamWinnerScore == nil, teamLoserScore == nil,
               winnerIndiv.allSatisfy({ $0 == nil }), loserIndiv.allSatisfy({ $0 == nil }) {
                applySetup(nil)
            }
            if gameName.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(playerGameName) != .orderedSame {
                playerGameName = ""
                players = oneOnOneOnly ? savedEntryPlayers() : []
                if oneOnOneOnly && !isVollis { winnerChips = [] }
            }
        }
        .onChange(of: focused) { previous, _ in
            if previous == .gameName, !gameName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               gameName.caseInsensitiveCompare(playerGameName) != .orderedSame {
                Task { await applyGameName(advanceFocus: false) }
            }
        }
        .task(id: "\(playerSuggestionsKey)-\(playerSuggestionsRevision)") { await refreshPlayers() }
        .task(id: "scores-\(playerSuggestionsKey)-\(playerSuggestionsRevision)") { await refreshScores() }
        .task(id: auth.playerSuggestionsScope) {
            guard oneOnOneOnly else { return }
            let scope = auth.playerSuggestionsScope
            if players.isEmpty { players = savedEntryPlayers() }
            if let names = try? await PythonAnywhereClient.shared.otherGamePlayers(gameName: ""),
               !Task.isCancelled, scope == auth.playerSuggestionsScope, players.isEmpty {
                players = names
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: SiteBrowseCache.didChange, object: SiteBrowseCache.playerSuggestions)
            .receive(on: RunLoop.main)) { _ in playerSuggestionsRevision = UUID() }
        .task(id: auth.playerSuggestionsScope) {
            let saved = PythonAnywhereClient.shared.cachedOtherGameCatalog
            knownNames = saved?.suggestedNames ?? []
            knownFormats = saved?.oneOnOneFormats ?? ["Vollis"]
            knownTypes = saved?.types ?? []
            entryDefaults = saved?.defaults ?? [:]
            await loadGameNames()
        }
        .task {
            applyEdit()
            if oneOnOneOnly { configureOneOnOne() }
            await refreshToday()
        }
    }

    private func applyEdit() {
        gameTime = SiteGameTime()
        guard let game = gameToEdit else { return }
        gameName = game.gameName ?? ""
        selectPlayerGame(gameName)
        gameType = game.gameType ?? ""
        winners = game.displayWinners.isEmpty ? [""] : game.displayWinners
        losers = game.displayLosers.isEmpty ? [""] : game.displayLosers
        winnerIndiv = winners.indices.map { index in
            game.winners?.indices.contains(index) == true ? game.winners?[index].score : nil
        }
        loserIndiv = losers.indices.map { index in
            game.losers?.indices.contains(index) == true ? game.losers?[index].score : nil
        }
        scoreType = game.editingScoreType
        isTie = game.isTie && allowsTie
        teamWinnerScore = game.winnerScore
        teamLoserScore = game.loserScore
        comment = game.comment ?? ""
        gameLocation.enter(game.location ?? "")
    }

    private func savedEntryPlayers() -> [String] {
        let client = PythonAnywhereClient.shared
        for names in [client.cachedOtherGamePlayers(gameName: ""), client.cachedVollisPlayers, client.cachedDoublesPlayers] {
            if !names.isEmpty { return names }
        }
        return []
    }

    private func selectPlayerGame(_ name: String) {
        playerGameName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let client = PythonAnywhereClient.shared
        players = isVollis ? client.cachedVollisPlayers : client.cachedOtherGamePlayers(gameName: playerGameName)
        if oneOnOneOnly && players.isEmpty { players = savedEntryPlayers() }
    }

    private func refreshScores() async {
        let name = playerGameName
        guard !name.isEmpty, !isVollis else { return }
        let key = playerSuggestionsKey
        let client = PythonAnywhereClient.shared
        if let saved = client.cachedOtherGameCommonScores(gameName: name, oneOnOne: oneOnOneOnly) {
            applyScores(saved)
        } else {
            winnerChips = oneOnOneOnly ? [] : [21, 25, 15, 18, 20]
            loserChips = oneOnOneOnly ? [] : [19, 23, 12, 16, 17]
            indivChips = Array(0...10)
        }
        if let scores = try? await client.otherGameCommonScores(gameName: name, oneOnOne: oneOnOneOnly),
           !Task.isCancelled, key == playerSuggestionsKey,
           gameName.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(name) == .orderedSame {
            applyScores(scores)
        }
    }

    private func applyScores(_ scores: PythonAnywhereClient.OtherGameCommonScores) {
        winnerChips = scores.winnerScores
        loserChips = scores.loserScores
        indivChips = scores.winnerIndividualScores
    }

    private func refreshPlayers() async {
        let name = playerGameName
        guard !name.isEmpty else { players = oneOnOneOnly ? savedEntryPlayers() : []; return }
        let key = playerSuggestionsKey
        let client = PythonAnywhereClient.shared
        selectPlayerGame(name)
        let refreshed = isVollis
            ? (try? await client.vollisPlayers())
            : (try? await client.otherGamePlayers(gameName: name))
        guard !Task.isCancelled, key == playerSuggestionsKey,
              gameName.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(name) == .orderedSame else { return }
        if let refreshed { players = refreshed }
    }

    private func refreshToday() async {
        guard showsHistory, NetworkMonitor.shared.isConnected else { return }
        let year = String(Calendar.current.component(.year, from: Date()))
        if let all = try? await PythonAnywhereClient.shared.otherGames(year: year, preview: false) {
            includedOtherToday = all.syncedLocalGameIds
            let formats = PythonAnywhereClient.shared.cachedOtherGameCatalog?.oneOnOneFormats ?? []
            todayGames = all.games.filter {
                siteIsToday(DoublesGame.parseDate($0.gameDateOnly ?? $0.gameDate) ?? .distantPast)
                    && (!oneOnOneOnly || (formats.contains($0.gameName ?? "")
                        && $0.displayWinners.count == 1 && $0.displayLosers.count == 1))
            }
        }
        if oneOnOneOnly || isVollis || !todayVollisGames.isEmpty,
           let all = try? await PythonAnywhereClient.shared.vollisGames(year: year, preview: false) {
            includedVollisToday = all.syncedLocalGameIds
            todayVollisGames = all.games.filter { siteIsToday($0.date) }
        }
    }

    private enum Side { case winner, loser }

    private func loadGameNames() async {
        loadingGameNames = true
        gameNamesError = nil
        do {
            let info = try await PythonAnywhereClient.shared.otherGameTypes()
            try Task.checkCancellation()
            knownNames = info.suggestedNames
            knownFormats = info.oneOnOneFormats ?? ["Vollis"]
            knownTypes = info.types
            entryDefaults = info.defaults
        } catch {
            guard !Task.isCancelled else { return }
            gameNamesError = "Previous game names could not load. You can still type a game name."
        }
        loadingGameNames = false
    }

    @ViewBuilder
    private func playerSlot(side: Side, index: Int) -> some View {
        let field: Field = side == .winner ? .winner(index) : .loser(index)
        let binding = Binding(
            get: { side == .winner ? winners[index] : losers[index] },
            set: { if side == .winner { winners[index] = $0 } else { losers[index] = $0 } }
        )
        let advanceOnReturn = scoreEntry.isPingPong && scoreEntry.scoresAfterPlayers
        let label = isTie ? "Side \(side == .winner ? 1 : 2) player \(index + 1)"
            : (side == .winner ? "Winner \(index + 1)" : "Loser \(index + 1)")
        SiteAddTextRow(label: label, text: binding, field: field, focus: $focused, submit: advanceOnReturn ? .next : .done, onSubmit: {
            if advanceOnReturn { advanceAfterPlayer(side: side, index: index) }
            else { focused = nil }
        })
        if focused == field {
            SiteAddSuggestionList(names: siteFilterPlayers(players, query: binding.wrappedValue, excluding: winners + losers)) { name in
                binding.wrappedValue = name
                advanceAfterPlayer(side: side, index: index)
            }
        }
        if scoreType == "individual" && !scoreEntry.scoresAfterPlayers {
            let scoreField: Field = side == .winner ? .winnerIndiv(index) : .loserIndiv(index)
            let scoreBind = Binding<Int?>(
                get: { side == .winner ? winnerIndiv[index] : loserIndiv[index] },
                set: { if side == .winner { winnerIndiv[index] = $0 } else { loserIndiv[index] = $0 } }
            )
            SiteAddScoreRow(label: "Score", value: scoreBind, field: scoreField, focus: $focused, onSubmit: {
                advanceAfterIndivScore(side: side, index: index)
            })
            if focused == scoreField {
                let scores = side == .winner
                    ? siteWinnerScores(value: scoreBind.wrappedValue, defaults: indivChips)
                    : indivChips
                SiteAddScoreChips(scores: scores, selected: scoreBind.wrappedValue) { s in
                    scoreBind.wrappedValue = s
                    advanceAfterIndivScore(side: side, index: index)
                }
            }
        }
    }

    private func advanceAfterPlayer(side: Side, index: Int) {
        if scoreType == "individual" && !scoreEntry.scoresAfterPlayers {
            focused = side == .winner ? .winnerIndiv(index) : .loserIndiv(index)
        } else if side == .winner, index + 1 < winners.count {
            focused = .winner(index + 1)
        } else if side == .winner {
            focused = .loser(0)
        } else if index + 1 < losers.count {
            focused = .loser(index + 1)
        } else if scoreEntry.scoresAfterPlayers {
            focused = .teamW
        } else {
            focused = .comment
        }
    }

    private func advanceAfterIndivScore(side: Side, index: Int) {
        if side == .winner, index + 1 < winners.count {
            focused = .winner(index + 1)
        } else if side == .winner {
            focused = .loser(0)
        } else if index + 1 < losers.count {
            focused = .loser(index + 1)
        } else {
            focused = .comment
        }
    }

    private func addSlot(winner: Bool) {
        if winner, winners.count < 15 {
            winners.append(""); winnerIndiv.append(nil)
        } else if !winner, losers.count < 15 {
            losers.append(""); loserIndiv.append(nil)
        }
    }

    private func resizeSlots(winnerCount: Int, loserCount: Int) {
        let w = max(1, min(winnerCount, 15))
        let l = max(1, min(loserCount, 15))
        while winners.count < w { winners.append(""); winnerIndiv.append(nil) }
        while winners.count > w { winners.removeLast(); winnerIndiv.removeLast() }
        while losers.count < l { losers.append(""); loserIndiv.append(nil) }
        while losers.count > l { losers.removeLast(); loserIndiv.removeLast() }
    }

    private func clearPlayers() {
        winners = Array(repeating: "", count: max(winners.count, 1))
        losers = Array(repeating: "", count: max(losers.count, 1))
        winnerIndiv = Array(repeating: nil, count: winners.count)
        loserIndiv = Array(repeating: nil, count: losers.count)
        teamWinnerScore = nil; teamLoserScore = nil; comment = ""
        isTie = false
    }

    private func applySetup(_ setup: SiteOtherGameSetup?) {
        gameName = setup?.name ?? ""
        gameType = setup?.gameType ?? (oneOnOneOnly ? "Volleyball" : "")
        scoreType = setup?.scoreType ?? "team"
        resizeSlots(winnerCount: setup?.winnerCount ?? 1, loserCount: setup?.loserCount ?? 1)
        if let setup, playerGameName != setup.name { selectPlayerGame(setup.name) }
    }

    private func clearForm(keeping setup: SiteOtherGameSetup? = nil) {
        gameTime = SiteGameTime()
        clearPlayers()
        applySetup(setup)
        gameLocation.nextGame()
        error = nil
    }

    @ViewBuilder
    private func sideScores(winner: Binding<Int?>, loser: Binding<Int?>, defaults: [Int]) -> some View {
        SiteAddScoreRow(label: isTie ? "Side 1 score" : "Winner score", value: winner, field: .teamW, focus: $focused, onSubmit: { focused = .teamL })
        if focused == .teamW {
            let scores = siteWinnerScores(value: winner.wrappedValue, defaults: scoreEntry.winnerChoices(defaults))
            SiteAddScoreChips(scores: scores, selected: winner.wrappedValue) { score in
                winner.wrappedValue = score
                focused = .teamL
            }
        }
        SiteAddScoreRow(label: isTie ? "Side 2 score" : "Loser score", value: loser, field: .teamL, focus: $focused, submit: .next, onSubmit: { focused = isVollis ? .location : .comment })
        if focused == .teamL {
            SiteAddScoreChips(scores: loserChoices(winner: winner.wrappedValue), selected: loser.wrappedValue) { score in
                loser.wrappedValue = score
                focused = isVollis ? .location : .comment
            }
        }
    }

    private func loserChoices(winner: Int?) -> [Int] {
        if isTie, let score = winner { return [score] + loserChips.filter { $0 != score } }
        if oneOnOneOnly {
            return winner.map { siteLoserScores(winner: $0) } ?? []
        }
        if gameType.lowercased().contains("volleyball"), let winner {
            return siteLoserScores(winner: winner)
        }
        return scoreEntry.loserChoices(winner: winner, defaults: loserChips)
    }

    private func configureOneOnOne() {
        isTie = false
        gameType = "Volleyball"
        scoreType = "team"
        resizeSlots(winnerCount: 1, loserCount: 1)
    }

    private func configureVollis() {
        isTie = false
        gameType = "Volleyball"
        scoreType = "team"
        resizeSlots(winnerCount: 1, loserCount: 1)
        winnerChips = Array(11...21)
    }

    private func applyGameName(advanceFocus: Bool = true) async {
        guard gameToEdit == nil else { return }
        let enteredName = gameName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = oneOnOneOnly
            ? knownFormats.first(where: { $0.caseInsensitiveCompare(enteredName) == .orderedSame }) ?? enteredName
            : enteredName
        guard !name.isEmpty else { return }
        let scope = auth.playerSuggestionsScope
        gameName = name
        // Populate the first player before waiting for game defaults or scores.
        // The keyed task refreshes this game's saved names independently.
        selectPlayerGame(name)
        if isVollis {
            gameName = "Vollis"
            configureVollis()
            if advanceFocus { focused = .winner(0) }
            let year = String(Calendar.current.component(.year, from: Date()))
            let games = (try? await PythonAnywhereClient.shared.vollisGames(year: year, preview: false))?.games ?? []
            guard !Task.isCancelled, isVollis, scope == auth.playerSuggestionsScope else { return }
            todayVollisGames = games.filter { siteIsToday($0.date) }
            return
        }
        todayVollisGames = []
        if oneOnOneOnly {
            configureOneOnOne()
            winnerChips = PythonAnywhereClient.shared.cachedOtherGameCommonScores(gameName: name, oneOnOne: true)?.winnerScores ?? []
            if advanceFocus { focused = .winner(0) }
            return
        }
        let key = name.lowercased()
        var defaults = entryDefaults[key]
        if defaults == nil, let info = try? await PythonAnywhereClient.shared.otherGameInfo(name: name) {
            defaults = PythonAnywhereClient.OtherGameEntryInfo(
                gameType: info["game_type"] as? String,
                scoreType: info["score_type"] as? String,
                winnerCount: PythonAnywhereClient.jsonIntPublic(info["winner_count"]),
                loserCount: PythonAnywhereClient.jsonIntPublic(info["loser_count"]))
        }
        guard !Task.isCancelled, scope == auth.playerSuggestionsScope,
              gameName.trimmingCharacters(in: .whitespacesAndNewlines) == name else { return }
        entryDefaults[key] = defaults
        if let info = defaults {
            if let t = info.gameType, !t.isEmpty { gameType = t }
            if let s = info.scoreType, !s.isEmpty { scoreType = s }
            resizeSlots(winnerCount: info.winnerCount ?? 1, loserCount: info.loserCount ?? 1)
            if info.gameType?.lowercased() == "coed" {
                scoreType = "team"
                resizeSlots(winnerCount: 2, loserCount: 2)
            }
        }
        if advanceFocus {
            focused = gameType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .gameType : .winner(0)
        }
    }

    private func save() async {
        guard !saving else { return }
        gameName = gameName.trimmingCharacters(in: .whitespacesAndNewlines)
        if oneOnOneOnly,
           let format = knownFormats.first(where: { $0.caseInsensitiveCompare(gameName) == .orderedSame }) {
            gameName = format
        }
        let w = winners.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let l = losers.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !gameName.trimmingCharacters(in: .whitespaces).isEmpty, !w.isEmpty, !l.isEmpty else {
            error = isTie ? "Game name and players on both sides are required." : (oneOnOneOnly ? "Volleyball format, winner, and loser are required." : "Game name, winners, and losers are required.")
            return
        }
        if oneOnOneOnly {
            guard winners.filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count == 1,
                  losers.filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count == 1,
                  w[0].caseInsensitiveCompare(l[0]) != .orderedSame else {
                error = "1v1 volleyball needs one player on each side."
                return
            }
        }
        if !allowsTie { isTie = false }
        let savingVollis = isVollis
        if savingVollis {
            guard w.count == 1, l.count == 1, w[0] != l[0],
                  let ws = teamWinnerScore, let ls = teamLoserScore, ws > ls else {
                error = "Vollis needs one winner, one different loser, and a higher winner's score."
                return
            }
            scoreType = "team"
        }
        if !isTie && allowsTie && scoreType == "team",
           let first = teamWinnerScore, let second = teamLoserScore, first == second {
            error = "These scores are tied. Choose Tie to save this result."
            return
        }
        if isTie && allowsTie && scoreType == "team" {
            guard let first = teamWinnerScore, let second = teamLoserScore, first == second else {
                error = "Enter equal scores for a tie, such as 1–1."
                return
            }
        }
        if isTie && allowsTie && scoreType == "individual" {
            let scores = winners.indices.filter { !winners[$0].trimmingCharacters(in: .whitespaces).isEmpty }.compactMap { winnerIndiv[$0] }
                + losers.indices.filter { !losers[$0].trimmingCharacters(in: .whitespaces).isEmpty }.compactMap { loserIndiv[$0] }
            guard Set(scores).count <= 1 else {
                error = "All entered scores must be equal for a tie."
                return
            }
        }
        if oneOnOneOnly { gameType = "Volleyball" }
        if gameType.isEmpty { gameType = isTie ? "Other" : (knownTypes.first ?? "Other") }
        if gameToEdit == nil && gameLocation.reviewBeforeSave() {
            focused = nil
            return
        }
        var savedGame: SiteSavedGameReceipt?
        saving = true
        banner = nil
        error = nil
        gameLocation.cancel()
        let cleanLocation = SiteGameLocationLabel.shared.normalized(gameLocation.text)
        var fields: [String: Any] = [
            "game_type": gameType, "game_name": gameName.trimmingCharacters(in: .whitespaces),
            "winners": w, "losers": l,
            "score_type": scoreType,
            "is_tie": isTie && allowsTie,
            "comment": comment,
            "location": cleanLocation,
        ]
        if oneOnOneOnly { fields["one_on_one"] = true }
        gameTime.apply(to: &fields, editing: gameToEdit != nil, original: gameToEdit?.gameDate ?? gameToEdit?.gameDateOnly)
        if scoreType == "team" {
            if let ws = teamWinnerScore { fields["winner_score"] = ws }
            if let ls = teamLoserScore { fields["loser_score"] = ls }
        } else if scoreType == "individual" {
            fields["winner_scores"] = winners.indices.filter { !winners[$0].trimmingCharacters(in: .whitespaces).isEmpty }
                .map { winnerIndiv[$0].map { "\($0)" } ?? "" }
            fields["loser_scores"] = losers.indices.filter { !losers[$0].trimmingCharacters(in: .whitespaces).isEmpty }
                .map { loserIndiv[$0].map { "\($0)" } ?? "" }
        }
        focused = nil
        func side(_ names: [String], _ scores: [Int?]) -> String {
            names.indices.compactMap { index in
                let name = names[index].trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return nil }
                if scoreType == "individual", scores.indices.contains(index), let score = scores[index] { return "\(name) (\(score))" }
                return name
            }.joined(separator: ", ")
        }
        if gameToEdit == nil {
            savedGame = SiteSavedGameReceipt(title: gameName, status: "Saving…", isSaving: true, winners: side(winners, winnerIndiv),
                losers: side(losers, loserIndiv),
                winnerScore: scoreType == "team" ? teamWinnerScore : nil,
                loserScore: scoreType == "team" ? teamLoserScore : nil,
                location: cleanLocation, comment: savingVollis ? "" : comment, isTie: isTie && allowsTie,
                onAddAnother: { focused = gameName.isEmpty ? .gameName : .winner(0) })
            if let savedGame { gameSaveStatus(savedGame) }
        }
        do {
            if let game = gameToEdit {
                try await PythonAnywhereClient.shared.updateOther(id: game.id, fields: fields)
            } else if savingVollis {
                let vollisFields: [String: Any] = [
                    "winner": w[0], "loser": l[0],
                    "winner_score": teamWinnerScore!, "loser_score": teamLoserScore!,
                    "game_date": fields["game_date"]!,
                    "entered_timezone": TimeZone.current.identifier,
                    "location": cleanLocation,
                ]
                try await PythonAnywhereClient.shared.createVollis(vollisFields)
            } else {
                try await PythonAnywhereClient.shared.createOther(fields)
            }
        } catch {
            savedGame?.status = error.localizedDescription
            savedGame?.isSaving = false
            savedGame?.isError = true
            if let savedGame { gameSaveStatus(savedGame) }
            saving = false
            self.error = error.localizedDescription
            return
        }
        if gameToEdit != nil {
            saving = false
            onDone()
            return
        }
        // Remember the players actually saved, excluding unused blank slots.
        // The next entry for this game should reflect this result, not the
        // defaults fetched when the form first opened.
        entryDefaults[gameName.trimmingCharacters(in: .whitespaces).lowercased()] =
            PythonAnywhereClient.OtherGameEntryInfo(
                gameType: gameType, scoreType: scoreType,
                winnerCount: w.count, loserCount: l.count)
        if oneOnOneOnly {
            if !knownFormats.contains(where: { $0.caseInsensitiveCompare(gameName) == .orderedSame }) {
                knownFormats.append(gameName)
            }
        } else if !savingVollis && !knownFormats.contains(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(gameName) == .orderedSame
        }) {
            sitePromote([gameName], in: &knownNames)
        }
        sitePromote([gameType], in: &knownTypes)
        PythonAnywhereClient.shared.rememberOtherGameCatalog(.init(
            names: knownNames, types: knownTypes, defaults: entryDefaults,
            oneOnOneFormats: oneOnOneOnly ? knownFormats : nil))
        siteRememberGameLocation(cleanLocation)
        saving = false
        banner = "Game saved"
        successTick += 1
        sitePromote(w + l, in: &players)
        savedGame?.status = "Saved on this phone — waiting to sync"
        savedGame?.isSaving = false
        if let savedGame { gameSaveStatus(savedGame) }
        clearForm(keeping: localGames.games.last?.todayOtherGameSetup)
        focused = nil
        await refreshToday()
    }
}

struct SiteSavedGameReceipt: Identifiable {
    let id = UUID()
    var title: String
    var status = "Game added"
    var isSaving = false
    var isError = false
    var winners: String
    var losers: String
    var winnerScore: Int?
    var loserScore: Int?
    var location: String
    var comment = ""
    var isTie = false
    var onAddAnother: () -> Void = {}

    var heading: String {
        if isSaving { return "Saving game…" }
        if isError { return "Save not confirmed" }
        return status.contains("waiting to sync") ? "Saved on this phone" : (status == "Saved offline — will sync" ? "Saved offline" : "Game added")
    }
}

struct SiteSavedGamePopup: View {
    @Environment(\.siteAppearance) private var appearance
    @AccessibilityFocusState private var headingFocused: Bool
    @State private var contentHeight: CGFloat = 0
    let game: SiteSavedGameReceipt
    var canAddAnother = true
    var onDismiss: () -> Void
    var onAddAnother: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.6)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { if !game.isSaving { onDismiss() } }
                    .accessibilityHidden(true)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            if game.isSaving { ProgressView() }
                            Text(game.heading)
                                .font(.title2.bold())
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityFocused($headingFocused)
                        }
                        Text(game.title).font(.headline)
                        if game.isTie { Text("Tie").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
                        side(game.isTie ? "Side 1" : "Winners", names: game.winners, score: game.winnerScore)
                        side(game.isTie ? "Side 2" : "Losers", names: game.losers, score: game.loserScore)
                        if !game.location.isEmpty {
                            Label(game.location, systemImage: "mappin.and.ellipse")
                                .foregroundStyle(.secondary)
                        }
                        if !game.comment.isEmpty {
                            Text(game.comment).foregroundStyle(.secondary)
                        }
                        if !game.isSaving {
                            Text(game.status)
                                .foregroundStyle(game.isError ? Color.red : Color.secondary)
                        }
                        VStack(spacing: 8) {
                            if !game.isError && canAddAnother {
                                SiteAddActionButton(title: "Add another game", filled: true,
                                                    disabled: game.isSaving, action: onAddAnother)
                            }
                            SiteAddActionButton(title: game.isError ? "Back to game" : "Done",
                                                disabled: game.isSaving, action: onDismiss)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: 420)
                .frame(height: min(contentHeight > 0 ? contentHeight : geometry.size.height - 48,
                                   max(0, geometry.size.height - 48)))
                .background(appearance.panel, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.15)))
                .padding(.horizontal, 24)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { if !game.isSaving { onDismiss() } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { headingFocused = true }
        .onChange(of: game.heading) { _, _ in headingFocused = true }
    }

    private func side(_ label: String, names: String, score: Int?) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.subheadline.bold())
                Text(names).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let score {
                Text(score, format: .number)
                    .font(.title3.bold())
                    .fixedSize()
            }
        }
        .padding(12)
        .background(appearance.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

private struct SiteAddGameEditButton: View {
    let game: SiteEditableGame
    var disabled: Bool
    var onDismiss: () async -> Void
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var showingEditor = false

    var body: some View {
        if auth.isLoggedIn && !auth.isPreviewing && game.canEdit {
            HStack {
                Spacer()
                Button {
                    showingEditor = true
                } label: {
                    Label("Edit", systemImage: "pencil")
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderless)
                .disabled(disabled)
            }
            .padding(.horizontal, 12)
            .sheet(isPresented: $showingEditor, onDismiss: {
                Task { await onDismiss() }
            }) {
                SiteAddGameEditor(game: game)
            }
        }
    }
}

struct SiteAddGameEditor: View {
    let game: SiteEditableGame
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Group {
                switch game {
                case .doubles(let game):
                    SiteAddDoublesView(gameToEdit: game, showsHistory: false,
                                       onSavingChanged: { saving = $0 }, onDone: { dismiss() })
                case .vollis(let game):
                    SiteAddVollisView(gameToEdit: game, showsHistory: false,
                                      onSavingChanged: { saving = $0 }, onDone: { dismiss() })
                case .other(let game):
                    SiteAddOtherView(gameToEdit: game, showsHistory: false,
                                     onSavingChanged: { saving = $0 }, onDone: { dismiss() })
                }
            }
            .navigationTitle("Edit game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }
}
