import SwiftUI

struct SiteTournamentsView: View {
    @ObservedObject private var auth = SiteAuthManager.shared

    var body: some View {
        TournamentHome().id(auth.token)
    }
}

private struct TournamentHome: View {
    @State private var directory: TournamentDirectory?
    @State private var locations: [String] = []
    @State private var error: String?
    @State private var creating = false
    @State private var createdID: String?

    var body: some View {
        List {
            SiteListSection("Beach doubles") {
                Button { creating = true } label: {
                    Label("Create tournament", systemImage: "plus.circle.fill")
                }.disabled(directory == nil)
                Text("8 players · 2 nets · 5 games each\nRotate partners, draft teams and play for the title. Every game goes into doubles stats.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let error {
                Text(error).foregroundStyle(.red)
                Button("Try again") { Task { await load() } }
            } else if directory == nil { ProgressView("Loading tournaments…") }
            if let directory, !directory.events.isEmpty {
                SiteListSection("Your scorecards") {
                    ForEach(directory.events) { entry in
                        NavigationLink { TournamentScorecard(id: entry.id, locations: locations) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.name).font(.headline)
                                Text([entry.day, entry.location].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(entry.played == 10 ? "Complete" : "\(entry.played) of 10 played")
                                    .font(.subheadline).foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
            NavigationLink { TournamentFinishLog() } label: {
                Label("Past finishes", systemImage: "medal")
            }
        }
        .navigationTitle("Tournaments")
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $creating) {
            NavigationStack {
                TournamentSetup(preset: directory?.preset ?? [], locations: locations) { id in
                    creating = false
                    createdID = id
                }
            }
        }
        .navigationDestination(item: $createdID) { id in TournamentScorecard(id: id, locations: locations) }
    }

    private func load() async {
        do {
            let result = try await PythonAnywhereClient.shared.tournamentDirectory()
            if let labels = result.locations {
                locations = labels
            } else {
                // Older servers supply game locations separately.
                let saved = try? await PythonAnywhereClient.shared.years()
                let catalog = SiteGameLocationLabel.shared
                let places = catalog.venues.map(\.label) + (saved?.locations ?? []) + result.events.map(\.location)
                var seen = Set<String>()
                locations = places.map { catalog.normalized($0) }
                    .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
                    .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            }
            if !Task.isCancelled { directory = result; error = nil }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

private struct TournamentSetup: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var location = SiteGameLocation()
    @State private var name = "Beach doubles"
    @State private var day = Date()
    @State private var division = UserDefaults.standard.string(forKey: "stats.doublesDivision") ?? "open"
    @State private var cost = "20"
    @State private var balanced = false
    @State private var players: [String]
    @State private var suggestions: [String] = []
    @FocusState private var focus: Int?
    @State private var saving = false
    @State private var error: String?
    let locations: [String]
    let onCreate: (String) -> Void

    init(preset: [String], locations: [String], repeating previous: TournamentCard? = nil, onCreate: @escaping (String) -> Void) {
        self.locations = locations
        _players = State(initialValue: preset.count == 8 ? preset : Array(repeating: "", count: 8))
        if let previous {
            _name = State(initialValue: previous.name)
            _cost = State(initialValue: String(previous.buyIn))
            _division = State(initialValue: previous.division)
            _location = StateObject(wrappedValue: Self.previousLocation(previous.location))
        }
        self.onCreate = onCreate
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SiteContentCard(title: "Partner draft · All games to 21") {
                    TextField("Tournament name", text: $name).textFieldStyle(.roundedBorder)
                    DatePicker("Date", selection: $day, displayedComponents: .date)
                    Picker("Division", selection: $division) {
                        Text("Men’s Doubles").tag("open")
                        Text("Women’s Doubles").tag("women")
                    }.pickerStyle(.segmented)
                    Text("Location").frame(maxWidth: .infinity, alignment: .leading)
                    SiteGameLocationRow(location: location, isNew: true, field: -1, focus: $focus,
                                        reuseLastGame: false, suggestions: locations) {
                        Task { await save() }
                    }
                    LabeledContent("Buy-in per player ($)") {
                        TextField("0", text: $cost).keyboardType(.numberPad).textFieldStyle(.roundedBorder).frame(width: 80)
                    }
                    if let value = Int(cost), (1...9999).contains(value) {
                        Text("$\(value * 8) pot · $\(value * 4) per winner").font(.subheadline)
                    }
                }
                Toggle("Balance pools from private rankings", isOn: $balanced)
                Text(balanced ? "Enter players from strongest to weakest. Both pools will total 18. Starting ranks are never saved." : "Each player partners once with everyone on their net. Check the names before starting.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Clear names") {
                    players = Array(repeating: "", count: 8)
                    focus = 0
                }
                pool(0, title: balanced ? "Ranks 1–4" : "Net 1 · Pool B")
                pool(4, title: balanced ? "Ranks 5–8" : "Net 2 · Pool A")
                if let error { SiteAddBanner(text: error, isError: true) }
                SiteAddActionButton(title: saving ? "Creating…" : "Create scorecard", filled: true, disabled: saving) {
                    focus = nil
                    if !location.reviewBeforeSave() { Task { await save() } }
                }
            }.padding()
        }
        .navigationTitle("Create tournament")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) } }
        .scrollDismissesKeyboard(.interactively)
        .interactiveDismissDisabled(saving)
        .task {
            suggestions = PythonAnywhereClient.shared.cachedDoublesPlayers
            if let rows = try? await PythonAnywhereClient.shared.doublesPlayers() { suggestions = rows }
        }
    }

    private static func previousLocation(_ name: String) -> SiteGameLocation {
        let value = SiteGameLocation()
        value.enter(name)
        return value
    }

    private func pool(_ offset: Int, title: String) -> some View {
        SiteContentCard(title: title) {
            ForEach(offset..<(offset+4), id: \.self) { i in
                SiteAddTextRow(label: balanced ? "Rank \(i+1)" : "Player \(i+1-offset)",
                               text: $players[i], field: i, focus: $focus,
                               onSubmit: { focus = i == 7 ? nil : i+1 })
                if focus == i {
                    SiteAddSuggestionList(names: siteFilterPlayers(suggestions, query: players[i], excluding: players)) { player in
                        players[i] = player
                        focus = i == 7 ? nil : i+1
                    }
                }
            }
        }
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            let card = try await PythonAnywhereClient.shared.createTournament([
                "name": name, "day": SiteSeasonDraft.day(day), "location": location.text,
                "buy_in": cost, "division": division, "players": players,
                "balanced": balanced, "timezone": TimeZone.current.identifier
            ])
            onCreate(card.id)
        } catch { self.error = error.localizedDescription }
    }
}

private struct TournamentGameEntry: View {
    @Binding var card: TournamentCard?
    @Environment(\.dismiss) private var dismiss
    @State private var receipt: SiteSavedGameReceipt?

    var body: some View {
        NavigationStack {
            SiteAddDoublesView(tournament: $card, onDone: {})
                .navigationTitle("Add game")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Scorecard") { dismiss() }
                    }
                }
        }
        .environment(\.gameSaveStatus) { receipt = $0 }
        .interactiveDismissDisabled(receipt?.isSaving == true)
        .overlay {
            if let receipt {
                SiteSavedGamePopup(game: receipt, canAddAnother: card?.openGames.isEmpty == false, onDismiss: {
                    self.receipt = nil
                    if !receipt.isError { dismiss() }
                }, onAddAnother: {
                    self.receipt = nil
                    receipt.onAddAnother()
                })
            }
        }
    }
}

private struct TournamentScorecard: View {
    let id: String
    let locations: [String]
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var card: TournamentCard?
    @State private var busy = false
    @State private var error: String?
    @State private var clearing: TournamentCard.Match?
    @State private var showingSharing = false
    @State private var stoppingSharing = false
    @State private var replacement: (Int, String)?
    @State private var replay = false
    @State private var addingGame = false
    @State private var replayID: String?
    private enum Jump: String, CaseIterable { case pools = "Pools", draft = "Draft", playoffs = "Playoffs", stats = "Stats" }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let card {
                        TournamentStageBanner(card: card).id("overview")
                        if !card.openGames.isEmpty {
                            Button { addingGame = true } label: {
                                Label("Add game", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
                            }.buttonStyle(.borderedProminent)
                        } else if !card.complete {
                            Button("Draft partners") { proxy.scrollTo(Jump.draft, anchor: .top) }
                                .buttonStyle(.borderedProminent)
                        }
                        liveSharing(card)
                        HStack {
                            ForEach(Jump.allCases, id: \.self) { tab in
                                Button(tab.rawValue) {
                                    withAnimation { proxy.scrollTo(tab, anchor: .top) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 42)
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        scorecard(card)
                    } else if busy { ProgressView("Loading scorecard…") }
                    else { Button("Reload scorecard") { Task { await load() } } }
                }.padding().disabled(busy)
            }
            .refreshable { await load() }
            .toolbar {
                if let card {
                    Menu {
                        if let url = SitePublicLink.absolute(card.shareUrl) {
                            ShareLink(item: url) { Label("Share live link", systemImage: "link") }
                        } else {
                            Button("Share live link", systemImage: "link") {
                                showingSharing = true
                                proxy.scrollTo("sharing", anchor: .center)
                            }
                        }
                        ShareLink(item: card.schedule) { Label("Share schedule and scores as text", systemImage: "text.alignleft") }
                    } label: {
                        Label("Share tournament", systemImage: "square.and.arrow.up")
                    }.disabled(busy)
                }
            }
            .onChange(of: addingGame) { _, presented in
                if !presented, let card {
                    if card.phase >= 2 { proxy.scrollTo("overview", anchor: .top) }
                    else if card.ready { proxy.scrollTo(Jump.draft, anchor: .top) }
                }
            }
            .onChange(of: card?.phase) { previous, next in
                if previous == 1 && next == 2 {
                    proxy.scrollTo("overview", anchor: .top)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Scorecard")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if busy && card != nil { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .task(id: id) { await load() }
        .sheet(isPresented: $addingGame) { TournamentGameEntry(card: $card) }
        .sheet(isPresented: $replay) {
            if let card {
                NavigationStack {
                    TournamentSetup(preset: card.players, locations: locations, repeating: card) { newID in
                        replay = false
                        replayID = newID
                    }
                }
            }
        }
        .navigationDestination(item: $replayID) { newID in TournamentScorecard(id: newID, locations: locations) }
        .alert("Couldn’t update scorecard", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("Refresh") { Task { await load() } }
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
        .confirmationDialog("Remove this game from both the tournament and regular doubles stats?",
                            isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }),
                            titleVisibility: .visible, presenting: clearing) { game in
            Button("Clear score", role: .destructive) { update(["action": "clear", "key": game.key]) }
        }
        .confirmationDialog("Change this pick and clear later picks?",
                            isPresented: Binding(get: { replacement != nil }, set: { if !$0 { replacement = nil } }),
                            titleVisibility: .visible, presenting: replacement) { pair in
            Button("Change partner", role: .destructive) { pick(pair.0, pair.1) }
        }
        .confirmationDialog("Stop sharing? The current link will stop working for everyone.",
                            isPresented: $stoppingSharing, titleVisibility: .visible) {
            Button("Stop sharing", role: .destructive) { update(["action": "unshare"]) }
        }
    }

    private func liveSharing(_ card: TournamentCard) -> some View {
        DisclosureGroup(isExpanded: $showingSharing) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Anyone with the link can see the location, players, scores and standings without signing in. Comments and buy-ins stay private.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let url = SitePublicLink.absolute(card.shareUrl) {
                    HStack(spacing: 20) {
                        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                        SiteCopyLinkButton(url: url, showsTitle: true, isPublicLink: true)
                    }
                    Button("Stop sharing", role: .destructive) { stoppingSharing = true }
                } else {
                    Button("Create live link") { update(["action": "share"]) }.buttonStyle(.bordered)
                }
            }.padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(card.shareUrl == nil ? "Share live link" : "Live link is on", systemImage: "link")
                .font(.subheadline.weight(.semibold))
        }.id("sharing")
    }

    @ViewBuilder
    private func scorecard(_ card: TournamentCard) -> some View {
        if !card.semifinals.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                if !card.finals.isEmpty {
                    playoffHeading("Finals")
                    matches(card, games: card.finals)
                    placements(card)
                }
                playoffHeading("Semis")
                if card.finals.isEmpty { hint("Winners advance to the Finals. The other two teams play in the Bronze Medal Match.") }
                matches(card, games: card.semifinals)
            }.id(Jump.playoffs)
        }
        if let ids = card.recapIDs {
            NavigationLink {
                SiteAIRosterView(kind: .recap(gameType: "doubles", gameIds: ids))
            } label: {
                Label("Create AI recap", systemImage: "sparkles").frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent)
            hint("The recap includes all ten games, the draft, the Finals and the Bronze Medal Match.")
        }
        Text("Pool play · to 21").font(.title2.bold()).id(Jump.pools)
        hint("Enter games in any order. Each result goes into its round and your doubles stats.")
        if !card.complete { poolStandings(card) }
        matches(card, games: card.games.filter { $0.round <= 3 })
        standings(card.ready ? (card.revised ? "Revised pool results" : "Draft order") : "Live pool results",
                  card.order, draft: true).id(Jump.draft)
        draft(card)
        if card.semifinals.isEmpty {
            Text("Playoffs").font(.title2.bold()).id(Jump.playoffs)
            hint("Semis · Team 1 plays Team 4 and Team 2 plays Team 3. Winners advance to the Finals. The other teams play in the Bronze Medal Match.")
        }
        Text("Tournament stats").font(.title2.bold()).id(Jump.stats)
        if card.complete { poolStandings(card) }
        standings("Playoffs", card.playoffs)
        standings("Overall", card.overall)
        hint("Points show scored–allowed. Overall records include pool play and playoffs.")
        Button("Play again with this lineup") { replay = true }
        hint("Start a fresh scorecard and draw. These games and results stay saved.")
    }

    private func playoffHeading(_ title: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title2.bold())
            Spacer()
            Text("To 21").font(.caption.bold()).textCase(.uppercase).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func placements(_ card: TournamentCard) -> some View {
        if !card.places.isEmpty {
            SiteContentCard(title: "Final places") {
                ForEach(card.places) { place in
                    HStack {
                        Text("\(place.rank)").font(.headline).foregroundStyle(Color.accentColor)
                        Text(place.team.joined(separator: " & ")).fontWeight(.semibold)
                        Spacer()
                        Text("Team \(place.number)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func poolStandings(_ card: TournamentCard) -> some View {
        ForEach(card.pools) { pool in
            standings("Net \(pool.net) · Pool \(pool.name)", pool.stats)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary)
    }

    private func matches(_ card: TournamentCard, games: [TournamentCard.Match]) -> some View {
        ForEach(games) { game in
            TournamentMatchRow(card: card, game: game, save: update, clear: { clearing = game })
                .id([game.key] + game.left + game.right)
        }
    }

    private func standings(_ title: String, _ rows: [TournamentCard.Player], draft: Bool = false) -> some View {
        SiteContentCard(title: title) {
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 9) {
                GridRow {
                    Text("Player").gridColumnAlignment(.leading)
                    if draft { Text("Pool") }
                    Text("W–L")
                    if !draft { Text("Pts") }
                    Text("+/−")
                }.font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    GridRow {
                        let rank = draft && card?.ready == true ? "\(index + 1). " : ""
                        Text(rank + row.name + (draft && row.drawn == true ? "*" : ""))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if draft { Text(row.pool ?? "") }
                        Text("\(row.wins)–\(row.losses)")
                        if !draft { Text("\(row.plus)–\(row.against)") }
                        Text(row.diff > 0 ? "+\(row.diff)" : String(row.diff))
                            .foregroundStyle(row.diff > 0 ? Color.green : Color.primary)
                    }
                }
            }.font(.subheadline).monospacedDigit()
            if draft && rows.contains(where: { $0.drawn == true }) { hint("* A saved random draw broke the tie.") }
        }
    }

    private func draft(_ card: TournamentCard) -> some View {
        SiteContentCard(title: "Partner draft") {
            hint("Rank by wins, then point differential, then a random draw. The highest remaining player picks anyone from either pool.")
            if !card.ready { hint("Finish all six pool games to unlock the draft.") }
            if card.revised { hint("Pool scores changed after the draft. Playoff partners stay as drafted.") }
            ForEach(card.draft) { team in
                VStack(alignment: .leading, spacing: 6) {
                    Text("Team \(team.number)" + (team.number == 4 ? " · Last pair" : ""))
                        .font(.caption.bold()).foregroundStyle(.secondary)
                    if team.choices.isEmpty {
                        Text(team.captain + " & " + (team.partner ?? "")).fontWeight(.semibold)
                    } else {
                        Menu {
                            ForEach(team.choices, id: \.self) { player in
                                Button(player) {
                                    if team.partner == nil { pick(team.number, player) }
                                    else if team.partner != player { replacement = (team.number, player) }
                                }
                            }
                        } label: {
                            HStack {
                                Text(team.captain + (team.partner.map { " & " + $0 } ?? " picks a partner"))
                                Spacer()
                                Image(systemName: "chevron.down")
                            }.frame(minHeight: 38)
                        }
                    }
                }
            }
        }
    }

    private func pick(_ number: Int, _ partner: String) {
        update(["action": "pick", "number": number, "partner": partner])
    }

    private func load() async {
        guard !busy else { return }
        let token = auth.token
        busy = true
        defer { busy = false }
        do {
            let result = try await PythonAnywhereClient.shared.tournamentCard(id: id)
            if token == auth.token && !Task.isCancelled { card = result }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    private func update(_ fields: [String: Any]) {
        guard let card, !busy else { return }
        let token = auth.token
        busy = true
        Task {
            defer { busy = false }
            guard token == auth.token else { return }
            do {
                let updated = try await PythonAnywhereClient.shared.updateTournament(card, fields: fields)
                guard token == auth.token else { return }
                self.card = updated
                if fields["action"] as? String == "score" { siteRememberGameLocation(updated.location) }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct TournamentMatchRow: View {
    let card: TournamentCard
    let game: TournamentCard.Match
    let save: ([String: Any]) -> Void
    let clear: () -> Void
    @State private var editing = false
    @State private var left = ""
    @State private var right = ""
    @State private var comment = ""

    var body: some View {
        Group {
            if game.round >= 4 {
                VStack(alignment: .leading, spacing: 0) {
                    TournamentPlayoffFace(card: card, game: game)
                    if game.gameId != nil {
                        VStack(alignment: .leading, spacing: 10) { content }.padding(14)
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            } else {
                SiteContentCard(title: game.heading) { content }
            }
        }
        .onChange(of: game.a) { reset() }
        .onChange(of: game.b) { reset() }
        .onChange(of: game.comment) { reset() }
    }

    @ViewBuilder private var content: some View {
        if let a = game.a, let b = game.b, !editing {
            if game.round <= 3 {
                result(game.left, score: a, won: a > b)
                result(game.right, score: b, won: b > a)
            }
            if !game.comment.isEmpty { Text(game.comment).font(.subheadline).foregroundStyle(.secondary) }
            Button("Edit score") {
                left = String(a)
                right = String(b)
                comment = game.comment
                editing = true
            }.font(.subheadline)
        } else if editing {
            score(game.left, value: $left)
            score(game.right, value: $right)
            TextField("Comment (optional)", text: $comment, axis: .vertical).textFieldStyle(.roundedBorder)
            SiteAddActionButton(title: "Save changes", filled: true,
                                disabled: left.isEmpty || right.isEmpty) {
                save(["action": "score", "key": game.key, "a": left, "b": right, "comment": comment])
            }
            HStack {
                Button("Cancel") { editing = false }
                Spacer()
                Button("Clear score", role: .destructive, action: clear)
            }.font(.subheadline)
        } else {
            Text(game.left.joined(separator: " & ")).fontWeight(.semibold)
            Text("vs").font(.caption).foregroundStyle(.secondary)
            Text(game.right.joined(separator: " & ")).fontWeight(.semibold)
        }
    }

    private func reset() { editing = false; left = ""; right = ""; comment = "" }

    private func score(_ team: [String], value: Binding<String>) -> some View {
        HStack {
            Text(team.joined(separator: " & ")).fontWeight(.semibold)
            Spacer()
            TextField("–", text: value).keyboardType(.numberPad)
                .multilineTextAlignment(.center).font(.title3.bold()).frame(width: 65)
                .textFieldStyle(.roundedBorder).accessibilityLabel(team.joined(separator: " and ") + " score")
        }
    }

    private func result(_ team: [String], score: Int, won: Bool) -> some View {
        HStack {
            Text(team.joined(separator: " & ")).fontWeight(.semibold)
            Spacer()
            Text("\(score)").font(.title3.bold()).monospacedDigit()
        }.foregroundStyle(won ? Color.green : Color.primary)
    }
}
