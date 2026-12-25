import SwiftUI
import Combine

private struct SiteAISummaryQueuedKey: EnvironmentKey {
    static let defaultValue: (Int) -> Void = { _ in }
}

struct SiteBackgroundNotice: Identifiable {
    var id = UUID()
    var text: String
    var detail: String? = nil
    var isBusy = true
    var isError = false
}

private struct SiteBackgroundStatusKey: EnvironmentKey {
    static let defaultValue: (SiteBackgroundNotice) -> Void = { _ in }
}

private struct SiteGameSaveStatusKey: EnvironmentKey {
    static let defaultValue: (SiteSavedGameReceipt) -> Void = { _ in }
}

extension EnvironmentValues {
    var backgroundStatus: (SiteBackgroundNotice) -> Void {
        get { self[SiteBackgroundStatusKey.self] }
        set { self[SiteBackgroundStatusKey.self] = newValue }
    }

    var gameSaveStatus: (SiteSavedGameReceipt) -> Void {
        get { self[SiteGameSaveStatusKey.self] }
        set { self[SiteGameSaveStatusKey.self] = newValue }
    }

    var aiSummaryQueued: (Int) -> Void {
        get { self[SiteAISummaryQueuedKey.self] }
        set { self[SiteAISummaryQueuedKey.self] = newValue }
    }
}

private struct SiteBrowseReadyKey: EnvironmentKey { static let defaultValue = false }
private struct SiteBrowseActiveKey: EnvironmentKey { static let defaultValue = true }
private struct SiteBrowseScopeKey: EnvironmentKey { static let defaultValue = "" }
private struct SiteBrowseFinishedKey: EnvironmentKey { static let defaultValue: (String) -> Void = { _ in } }

extension EnvironmentValues {
    var browseReady: Bool {
        get { self[SiteBrowseReadyKey.self] }
        set { self[SiteBrowseReadyKey.self] = newValue }
    }
    var browseIsActive: Bool {
        get { self[SiteBrowseActiveKey.self] }
        set { self[SiteBrowseActiveKey.self] = newValue }
    }
    var browseStartupScope: String {
        get { self[SiteBrowseScopeKey.self] }
        set { self[SiteBrowseScopeKey.self] = newValue }
    }
    var browseLoadFinished: (String) -> Void {
        get { self[SiteBrowseFinishedKey.self] }
        set { self[SiteBrowseFinishedKey.self] = newValue }
    }
}

struct SiteRootView: View {
    @Binding var pendingLink: SiteSharedLink?
    @ObservedObject private var auth = SiteAuthManager.shared
    @ObservedObject private var theme = SiteTheme.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @ObservedObject private var queue = SiteOfflineQueue.shared
    @ObservedObject private var localGames = SiteLocalGameStore.shared
    @State private var selectedTab = 0
    @State private var section: GameSection = .doubles
    @State private var selectedOtherGame = ""
    @State private var doublesYear: String = String(Calendar.current.component(.year, from: Date()))
    @State private var otherYear = "All years"

    private var selectedYear: Binding<String> {
        Binding(
            get: { section == .doubles ? doublesYear : otherYear },
            set: { if section == .doubles { doublesYear = $0 } else { otherYear = $0 } }
        )
    }
    @State private var yearLists: YearsPayload?
    @State private var readyScope: String?
    @State private var gamesPreloadReadyKey: String?
    @State private var gamesPreloadRevision = UUID()
    @AppStorage("stats.doublesDivision") private var gamesPreloadDivision = "open"
    private var gamesPreloadSelection: SiteGamesSelection {
        SiteGamesSelection(scope: auth.selectedStatsCacheScope, section: section, year: selectedYear.wrappedValue,
                           division: gamesPreloadDivision, otherGame: selectedOtherGame)
    }
    @State private var navigationRevision = UUID()
    private var startupScope: String { "\(auth.selectedStatsCacheScope)-\(auth.statsViewRevision)" }
    private var years: [String] {
        let result: [String]?
        switch section {
        case .doubles: result = yearLists?.doubles
        case .vollis: result = yearLists?.vollis
        case .other: result = yearLists?.other
        }
        return result?.isEmpty == false ? result! : ["All years", selectedYear.wrappedValue]
    }
    @State private var doublesEdit: DoublesGame?
    @State private var vollisEdit: VollisGame?
    @State private var addKind: GameSection = SiteLocalGameStore.shared.games.last?.todayOtherGameSetup == nil ? .doubles : .other
    @State private var addNavigationID = UUID()
    @State private var savedGame: SiteSavedGameReceipt?
    @State private var backgroundStatuses: [SiteBackgroundNotice] = []
    @State private var dismissedStatuses: Set<UUID> = []
    @State private var recapJobID: Int?
    @State private var recapStatus: String?
    @State private var recapReadyURL: URL?
    @State private var presentedLink: SiteSharedLink?
    @State private var recapIsError = false

    var body: some View {
        VStack(spacing: 0) {
            if !localGames.pending.isEmpty {
                SiteBackgroundStatusBanner(
                    text: "\(localGames.pending.count) \(localGames.pending.count == 1 ? "game" : "games") saved on this phone",
                    detail: localGames.message ?? localGames.pending.first(where: { $0.needsAttention })?.failure ?? (network.isConnected ? "Waiting to sync with the website" : "Offline · will sync when connected"),
                    isBusy: localGames.syncing,
                    isError: localGames.pending.contains { $0.needsAttention },
                    actionTitle: localGames.syncing ? nil : "Retry",
                    onAction: { localGames.retry() })
                    .padding(.horizontal, 12).padding(.vertical, 4)
            }
            if !queue.items.isEmpty {
                SiteBackgroundStatusBanner(
                    text: "\(queue.items.count) \(queue.items.count == 1 ? "change" : "changes") waiting to sync",
                    detail: queue.syncError,
                    isBusy: network.isConnected && queue.syncError == nil)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
            recapBanner
            ForEach(backgroundStatuses) { game in
                SiteBackgroundStatusBanner(
                    text: game.text,
                    detail: game.detail,
                    isBusy: game.isBusy,
                    isError: game.isError,
                    onDismiss: {
                        dismissedStatuses.insert(game.id)
                        backgroundStatuses.removeAll { $0.id == game.id }
                    })
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
            mainTabs
        }
        .disabled(savedGame != nil)
        .accessibilityHidden(savedGame != nil)
        .onChange(of: pendingLink?.id, initial: true) { _, _ in
            guard let pendingLink else { return }
            presentedLink = pendingLink
            if !pendingLink.requiresSignIn || auth.isLoggedIn { self.pendingLink = nil }
        }
        .sheet(item: $presentedLink, onDismiss: {
            if !auth.isLoggedIn { pendingLink = nil }
        }) { link in
            NavigationStack {
                SiteSharedDestination(link: link)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { presentedLink = nil }
                        }
                    }
            }
            .environment(\.sharedStats, link.stats)
            .id(link.id)
        }
        .environment(\.browseStartupScope, startupScope)
        .environment(\.browseReady, readyScope == startupScope)
        .environment(\.browseLoadFinished) { scope in
            guard scope == startupScope else { return }
            readyScope = scope
            if selectedTab == 0 {
                gamesPreloadReadyKey = gamesPreloadSelection.cacheKey
                gamesPreloadRevision = UUID()
            }
        }
        .environment(\.backgroundStatus) { notice in
            reportBackgroundStatus(notice)
        }
        .environment(\.gameSaveStatus) { game in
            savedGame = game
        }
        .environment(\.aiSummaryQueued) { jobID in
            recapReadyURL = nil
            recapIsError = false
            recapStatus = "Generating your recap in the background…"
            recapJobID = jobID
            presentedLink = nil
            selectedTab = 0
            addNavigationID = UUID()
        }
        .tint(theme.appearance.accent)
        .task(id: recapJobID) {
            guard let jobID = recapJobID else { return }
            let result = await siteWaitForAIShare(jobId: jobID, recap: true)
            guard !Task.isCancelled, recapJobID == jobID else { return }
            recapJobID = nil
            recapReadyURL = result.pageURL
            recapIsError = result.error != nil
            recapStatus = result.pageURL != nil
                ? "Your recap is ready."
                : result.error ?? "Still generating. Check Recaps in a few minutes."
        }
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                if let welcome = auth.welcomeMessage {
                    Text(welcome)
                        .font(.subheadline.weight(.semibold))
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.green.opacity(0.92))
                        .foregroundStyle(.black)
                }
            }
        }
        .overlay {
            if let game = savedGame {
                SiteSavedGamePopup(game: game, onDismiss: {
                    guard !game.isSaving else { return }
                    savedGame = nil
                }, onAddAnother: {
                    guard !game.isSaving, !game.isError else { return }
                    savedGame = nil
                    game.onAddAnother()
                })
            }
        }
        // Names are needed as soon as Add opens. Do not queue them behind years
        // and game history, or cancel their head start when switching tabs.
        .task(id: "\(auth.playerSuggestionsScope)-\(section.rawValue)-\(selectedOtherGame)-\(network.isConnected)") {
            guard auth.sessionReady, auth.isLoggedIn, network.isConnected else { return }
            let client = PythonAnywhereClient.shared
            switch section {
            case .doubles:
                _ = try? await client.doublesPlayers()
            case .vollis:
                async let roster = try? client.otherGamePlayers(gameName: "")
                if selectedOtherGame.isEmpty || selectedOtherGame.caseInsensitiveCompare("Vollis") == .orderedSame {
                    _ = try? await client.vollisPlayers()
                } else {
                    async let scores = try? client.otherGameCommonScores(gameName: selectedOtherGame, oneOnOne: true)
                    _ = try? await client.otherGamePlayers(gameName: selectedOtherGame)
                    _ = await scores
                }
                _ = await roster
            case .other:
                if !selectedOtherGame.isEmpty {
                    _ = try? await client.otherGamePlayers(gameName: selectedOtherGame)
                }
            }
        }
        // statsApp already verifies the session. Let the visible screen finish
        // its first load before metadata, the first Games page, and form defaults.
        .task(id: "\(startupScope)-\(readyScope == startupScope)-\(selectedTab)-\(gamesPreloadSelection.cacheKey)-\(gamesPreloadRevision)-\(navigationRevision)", priority: .utility) {
            guard auth.sessionReady, readyScope == startupScope, selectedTab < 2 else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            if selectedTab == 0, gamesPreloadReadyKey != gamesPreloadSelection.cacheKey { return }
            await loadYears()
            guard !Task.isCancelled else { return }
            if selectedTab == 0 {
                let selection = gamesPreloadSelection
                guard gamesPreloadReadyKey == selection.cacheKey else { return }
                if network.isConnected {
                    await SiteGamesPreload.run(selection: selection, isCurrent: {
                        selectedTab == 0 && gamesPreloadSelection == selection && auth.sessionReady
                    }, fetch: { try await PythonAnywhereClient.shared.firstGamesPage($0) })
                }
            }
            guard !Task.isCancelled, auth.isLoggedIn, selectedTab == 0 else { return }
            if section != .doubles { _ = try? await PythonAnywhereClient.shared.otherGameTypes() }
        }
        .onReceive(NotificationCenter.default.publisher(for: SiteBrowseCache.didChange, object: SiteBrowseCache.navigation)
            .receive(on: RunLoop.main)) { _ in navigationRevision = UUID() }
        .onChange(of: selectedTab) { _, _ in updatePreview() }
        .onChange(of: auth.showStarterStats) { _, visible in
            updatePreview()
        }
        .onChange(of: auth.statsViewRevision) { _, _ in
            doublesEdit = nil
            vollisEdit = nil
            yearLists = nil
        }
        .onChange(of: auth.isPreviewing) { _, _ in
            doublesEdit = nil
            vollisEdit = nil
            yearLists = nil
            if !auth.isPreviewing && network.isConnected { Task { await queue.flush() } }
        }
        .task(id: "local-sync-\(auth.username ?? "")-\(auth.sessionReady)-\(network.isConnected)") {
            localGames.selectAccount(auth.isLoggedIn ? auth.username : nil)
            if network.isConnected { localGames.startSync(); await queue.flush() }
        }
        .onChange(of: auth.username) { _, _ in
            recapJobID = nil
            recapStatus = nil
            recapReadyURL = nil
            presentedLink = nil
            backgroundStatuses = []
            dismissedStatuses = []
            savedGame = nil
        }
        .onChange(of: auth.welcomeMessage) { _, message in
            guard message != nil else { return }
            selectedTab = 0
        }
        .task(id: auth.welcomeMessage) {
            guard auth.welcomeMessage != nil else { return }
            do { try await Task.sleep(nanoseconds: 2_400_000_000) }
            catch { return }
            auth.clearWelcome()
        }
    }

    private func reportBackgroundStatus(_ notice: SiteBackgroundNotice) {
        guard !dismissedStatuses.contains(notice.id) else { return }
        if let index = backgroundStatuses.firstIndex(where: { $0.id == notice.id }) {
            backgroundStatuses[index] = notice
        } else {
            backgroundStatuses.removeAll { !$0.isBusy }
            backgroundStatuses.append(notice)
        }
    }

    @ViewBuilder
    private var recapBanner: some View {
        if let recapStatus {
            SiteBackgroundStatusBanner(
                text: recapStatus,
                isBusy: recapJobID != nil,
                isError: recapIsError,
                actionTitle: recapReadyURL == nil ? nil : "Open recap",
                onAction: {
                    guard let recapReadyURL else { return }
                    presentedLink = SiteSharedLink(recapReadyURL, origin: PythonAnywhereClient.shared.baseURL)
                    self.recapStatus = nil
                    self.recapReadyURL = nil
                },
                onDismiss: { self.recapStatus = nil })
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
        }
    }

    private var mainTabs: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                SiteStatsView(selectedOtherGame: $selectedOtherGame, section: $section, selectedYear: selectedYear, years: years, isActive: selectedTab == 0)
            }
                .id("\(auth.sessionReady)-\(auth.username ?? "signed-out")-\(auth.isLoggedIn)-\(auth.isPreviewing)-\(auth.statsViewRevision)")
                .environment(\.browseIsActive, selectedTab == 0)
                .tabItem { Label("Stats", systemImage: "chart.bar.fill") }
                .tag(0)
            NavigationStack {
                SiteGamesView(selectedOtherGame: $selectedOtherGame, section: $section, selectedYear: selectedYear, years: years, isActive: selectedTab == 1, canEdit: auth.isLoggedIn && !auth.isPreviewing, onEditDoubles: { doublesEdit = $0; addKind = .doubles; selectedTab = 2 }, onEditVollis: { vollisEdit = $0; addKind = .vollis; selectedTab = 2 })
            }
                .id("\(auth.sessionReady)-\(auth.username ?? "signed-out")-\(auth.isLoggedIn)-\(auth.isPreviewing)-\(auth.statsViewRevision)")
                .environment(\.browseIsActive, selectedTab == 1)
                .tabItem { Label("Games", systemImage: "list.bullet") }
                .tag(1)
            SiteAddHubView(section: $addKind, doublesEdit: $doublesEdit, vollisEdit: $vollisEdit)
                .id(addNavigationID)
                .tabItem { Label("Add", systemImage: "plus.circle.fill") }
                .tag(2)
            SiteMoreView(locationScope: .init(section: section.rawValue, year: selectedYear.wrappedValue,
                                              game: selectedOtherGame), onHome: { selectedTab = 0 })
                .tabItem { Label("More", systemImage: "line.3.horizontal") }
                .tag(3)
        }
    }

    private func updatePreview() {
        auth.isPreviewing = !auth.isLoggedIn
        auth.browseSelectedStats = selectedTab != 2
    }

    private func loadYears() async {
        let scope = startupScope
        do {
            let result = try await PythonAnywhereClient.shared.years()
            guard !Task.isCancelled, startupScope == scope else { return }
            yearLists = result
        } catch { }
    }

}

struct SiteStarterStatsControl: View {
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var confirmHide = false
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 4) {
            Button { confirmHide = true } label: {
                Label("Hide KT Stats", systemImage: "eye.slash")
            }.disabled(busy)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .padding(.bottom, 8)
        .confirmationDialog("Hide KT Stats?", isPresented: $confirmHide, titleVisibility: .visible) {
            Button("Hide KT Stats") {
                Task {
                    busy = true
                    error = nil
                    do { try await auth.setStarterStats(visible: false) }
                    catch { self.error = error.localizedDescription }
                    busy = false
                }
            }
        } message: {
            Text("Only your games and stats will be shown. Nothing is deleted. You can show KT Stats again in More.")
        }
    }
}

struct SiteYearMenu: View {
    @ObservedObject private var auth = SiteAuthManager.shared
    @Binding var selectedYear: String
    var years: [String]

    var body: some View {
        if auth.statsFilters.hasDates {
            NavigationLink("Custom days") { SiteTimeFrameView() }
        } else {
        Picker("Year", selection: $selectedYear) {
            ForEach(normalizedYears, id: \.self) { year in
                Text(year == "All years" ? "All" : year).tag(year)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel("Year")
        }
    }

    private var normalizedYears: [String] {
        var list = years
        if !list.contains(where: { $0 == selectedYear || ($0 == "All years" && selectedYear == "All") }) {
            list.insert(selectedYear, at: 0)
        }
        return list
    }
}

struct SiteSearchBar: View {
    @Environment(\.siteAppearance) private var appearance

    @Binding var search: String
    var searchPrompt: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(searchPrompt, text: $search)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(12)
        .background(appearance.panel, in: RoundedRectangle(cornerRadius: appearance.style.radius(16)))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background(appearance.background)
    }
}

// Shared disclosure cards keep the same motion and spacing across stats and games.
struct SiteSpringButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.97 : 1))
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.58), value: configuration.isPressed)
    }
}

// One surface encloses both a section heading and its content.
struct SiteCardSurface: ViewModifier {
    @Environment(\.siteAppearance) private var appearance

    func body(content: Content) -> some View {
        content
            .background(appearance.panel)
            .clipShape(RoundedRectangle(cornerRadius: appearance.style.radius(16), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: appearance.style.radius(16), style: .continuous)
                .strokeBorder(appearance.style == .sharp ? appearance.accent.opacity(0.5) : Color.primary.opacity(0.06)))
            .shadow(color: .black.opacity(appearance.style == .soft ? 0.12 : 0), radius: 10, y: 4)
    }
}

struct SiteCardHeading: View {
    var title: String

    var body: some View {
        Text(title)
            .font(.headline.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SiteContentCard<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SiteCardHeading(title: title)
            Divider().padding(.horizontal, 18)
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .modifier(SiteCardSurface())
    }
}

// Keep native list rows (and their swipe actions) inside the heading's group.
struct SiteListSection<Content: View>: View {
    @Environment(\.siteAppearance) private var appearance

    var title: String
    var content: Content
    var footer: AnyView = AnyView(EmptyView())

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    init<Footer: View>(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.content = content()
        self.footer = AnyView(footer())
    }

    var body: some View {
        Section {
            SiteCardHeading(title: title)
                .listRowInsets(EdgeInsets())
            content
        } footer: {
            footer
        }
        .listRowBackground(appearance.panel)
    }
}

struct SiteSectionBubble: View {
    @Environment(\.siteAppearance) private var appearance

    var title: String
    var count: Int
    var subtitle: String? = nil
    @Binding var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.72)) {
                expanded.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline.weight(.semibold))
                    if let subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(count.formatted())
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.primary.opacity(0.04), in: Capsule())
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .foregroundStyle(.primary)
            .padding(18)
            .frame(minHeight: 64)
            .contentShape(RoundedRectangle(cornerRadius: appearance.style.radius(16)))
        }
        .buttonStyle(SiteSpringButtonStyle())
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityHint("Double tap to \(expanded ? "collapse" : "expand") \(title)")
    }
}


// Reuse the same preview length and controls in cards and native Lists.
// Keep rows as direct children so navigation and swipe actions stay native.
struct SiteLimitedRows<Element, ID: Hashable, Row: View>: View {
    private let items: [Element]
    private let id: KeyPath<Element, ID>
    private let onDelete: ((IndexSet) -> Void)?
    private let row: (Element) -> Row
    @State private var extended = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let previewCount = 25

    init<C: Collection>(_ items: C, id: KeyPath<Element, ID>,
                        onDelete: ((IndexSet) -> Void)? = nil,
                        @ViewBuilder content: @escaping (Element) -> Row) where C.Element == Element {
        self.items = Array(items)
        self.id = id
        self.onDelete = onDelete
        self.row = content
    }

    init<C: Collection>(_ items: C, onDelete: ((IndexSet) -> Void)? = nil,
                        @ViewBuilder content: @escaping (Element) -> Row)
    where C.Element == Element, Element: Identifiable, ID == Element.ID {
        self.init(items, id: \.id, onDelete: onDelete, content: content)
    }

    var body: some View {
        Group {
            ForEach(extended ? items : Array(items.prefix(previewCount)), id: id, content: row)
                .onDelete(perform: onDelete)
            if items.count > previewCount {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        extended.toggle()
                    }
                } label: {
                    HStack {
                        Text(extended ? "Show less" : "Extend")
                        Spacer(minLength: 8)
                        Text(extended ? "" : "+\(items.count - previewCount)")
                            .monospacedDigit()
                        Image(systemName: extended ? "chevron.up" : "chevron.down")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(extended ? "All \(items.count) items shown" : "\(previewCount) of \(items.count) items shown")
                .accessibilityHint(extended ? "Show the first \(previewCount) items" : "Reveal the remaining items")
            }
        }
        .onChange(of: items.map { $0[keyPath: id] }) { _, _ in extended = false }
    }
}

struct SiteExpandableSection<Content: View>: View {
    var title: String
    var count: Int
    var subtitle: String? = nil
    @ViewBuilder var content: Content
    @State private var expanded = true

    var body: some View {
        VStack(spacing: 0) {
            SiteSectionBubble(title: title, count: count, subtitle: subtitle, expanded: $expanded)
            if expanded {
                Divider().padding(.horizontal, 18)
                VStack(spacing: 0) { content }.transition(.opacity)
            }
        }
        .modifier(SiteCardSurface())
    }
}

private struct OneOnOneFormatKey: EnvironmentKey {
    static let defaultValue = ""
}
extension EnvironmentValues {
    var oneOnOneFormat: String {
        get { self[OneOnOneFormatKey.self] }
        set { self[OneOnOneFormatKey.self] = newValue }
    }
}

struct RankingTable: View {
    @Environment(\.oneOnOneFormat) private var oneOnOneFormat
    @Environment(\.siteAppearance) private var appearance
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var ratingWidth: CGFloat = 62
    @ScaledMetric(relativeTo: .subheadline) private var digitWidth: CGFloat = 10
    @ScaledMetric(relativeTo: .subheadline) private var fullRatingWidth: CGFloat = 52
    @ScaledMetric(relativeTo: .subheadline) private var secondaryWidth: CGFloat = 50
    @State private var tableViewportWidth: CGFloat = 296

    var title: String?
    var subtitle: String? = nil
    var rows: [RankingRow]
    var showRating: Bool
    var showPlusMinus: Bool = false
    var sortLikeToday: Bool = false
    var year: String
    var section: GameSection
    var playerDestination: ((String) -> AnyView)? = nil
    var playerNotes: [String: String] = [:]
    var viewAllStats: (() -> Void)? = nil

    private var displayedRows: [RankingRow] {
        sortLikeToday ? RankingRow.sortedForToday(rows) : rows
    }

    private var metricColumns: [GridItem] {
        return [GridItem(.adaptive(minimum: ratingWidth), alignment: .leading)]
    }

    var body: some View {
        SiteExpandableSection(title: title ?? "Standings", count: displayedRows.count, subtitle: subtitle) {
            if textSize.isAccessibilitySize {
                stackedStandings.background(appearance.panel)
            } else {
                tableStandings
            }
            if let viewAllStats {
                Divider()
                Button(action: viewAllStats) {
                    HStack {
                        Text("View full standings")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("View full standings for \(title ?? "this game")")
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 16)
    }

    // Shared column widths keep the headings and every player's values aligned.
    // Keep numbers at the same text size as names. Use the remaining space for
    // the player column and let the table scroll when a record needs more room.
    private var showTies: Bool { rows.contains { ($0.ties ?? 0) > 0 } }
    private var columnSpacing: CGFloat { showPlusMinus ? 4 : 8 }
    private var rowPadding: CGFloat { showPlusMinus ? 6 : 12 }
    private func recordWidth(_ values: [Int], minimum: CGFloat, signed: Bool = false) -> CGFloat {
        let places = values.map { String($0).count + (signed && $0 > 0 ? 1 : 0) }.max() ?? 1
        return max(minimum, CGFloat(places) * digitWidth)
    }

    private var tableStandings: some View {
        let hasTies = showTies
        let rankColumnWidth = recordWidth([rows.count], minimum: showPlusMinus ? 20 : 28)
        let ratingColumnWidth = showRating ? max(showPlusMinus ? 52 : 64, fullRatingWidth) : 0
        let winsColumnWidth = recordWidth(rows.map(\.wins), minimum: showPlusMinus ? 24 : 42)
        let lossesColumnWidth = recordWidth(rows.map(\.losses), minimum: showPlusMinus ? 24 : 42)
        let tiesWidth = hasTies ? recordWidth(rows.map { $0.ties ?? 0 }, minimum: 32) : 0
        let differentialWidth = showPlusMinus ? recordWidth(rows.map { $0.plusMinus ?? 0 }, minimum: 40, signed: true) : 0
        let gaps = CGFloat((showRating ? 5 : 4) + (hasTies ? 1 : 0)) * columnSpacing
        let available = tableViewportWidth - 2 * rowPadding - gaps - rankColumnWidth - tiesWidth
        let numericWidth = ratingColumnWidth + winsColumnWidth + lossesColumnWidth + differentialWidth
        let playerColumnWidth = showPlusMinus ? max(60, available - numericWidth) : 144

        return ScrollView(.horizontal) {
            VStack(spacing: 0) {
                HStack(spacing: columnSpacing) {
                    tableCell("#", width: rankColumnWidth)
                    tableCell("Player", width: playerColumnWidth, alignment: .leading)
                    if showRating { tableCell("Rating", width: ratingColumnWidth) }
                    tableCell("W", width: winsColumnWidth)
                    tableCell("L", width: lossesColumnWidth)
                    if hasTies { tableCell("T", width: tiesWidth).accessibilityLabel("Ties") }
                    if showPlusMinus { tableCell("+/-", width: differentialWidth) }
                    tableCell("Win%", width: secondaryWidth)
                    tableCell("Games", width: secondaryWidth)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(rowPadding)
                .accessibilityAddTraits(.isHeader)
                Divider()
                SiteLimitedRows(Array(displayedRows.enumerated()), id: \.element.id) { idx, row in
                    NavigationLink {
                        destination(for: row.name)
                    } label: {
                        HStack(spacing: columnSpacing) {
                            tableCell("\(idx + 1)", width: rankColumnWidth)
                                .foregroundStyle(rankColor(idx))
                                .accessibilityIdentifier("ranking-\(row.id)-rank")
                            playerLabel(row.name)
                                .frame(width: playerColumnWidth, alignment: .leading)
                            if showRating {
                                tableCell(row.rating.map { String(format: "%.2f", $0) } ?? "—", width: ratingColumnWidth)
                                    .foregroundStyle(appearance.accent)
                                    .accessibilityLabel("Rating, " + (row.rating.map { String(format: "%.2f", $0) } ?? "—"))
                                    .accessibilityIdentifier("ranking-\(row.id)-rating")
                            }
                            tableCell("\(row.wins)", width: winsColumnWidth)
                                .foregroundStyle(.green)
                                .accessibilityLabel("Wins, \(row.wins)")
                                .accessibilityIdentifier("ranking-\(row.id)-wins")
                            tableCell("\(row.losses)", width: lossesColumnWidth)
                                .foregroundStyle(.red)
                                .accessibilityLabel("Losses, \(row.losses)")
                                .accessibilityIdentifier("ranking-\(row.id)-losses")
                            if hasTies {
                                tableCell("\(row.ties ?? 0)", width: tiesWidth)
                                    .accessibilityLabel("Ties, \(row.ties ?? 0)")
                                    .accessibilityIdentifier("ranking-\(row.id)-ties")
                            }
                            if showPlusMinus {
                                let pm = row.plusMinus ?? 0
                                tableCell(pm > 0 ? "+\(pm)" : "\(pm)", width: differentialWidth)
                                    .foregroundStyle(pm > 0 ? Color.green : pm < 0 ? Color.red : Color.secondary)
                                    .accessibilityLabel("Point differential, " + (pm > 0 ? "+\(pm)" : "\(pm)"))
                                    .accessibilityIdentifier("ranking-\(row.id)-plusminus")
                            }
                            tableCell(row.winPctDisplay, width: secondaryWidth)
                                .accessibilityLabel("Win percentage, " + row.winPctDisplay)
                                .accessibilityIdentifier("ranking-\(row.id)-winpct")
                            tableCell("\(row.gamesCount)", width: secondaryWidth)
                                .accessibilityLabel("Games, \(row.gamesCount)")
                                .accessibilityIdentifier("ranking-\(row.id)-games")
                        }
                        .font(.subheadline).monospacedDigit()
                        .foregroundStyle(.primary)
                        .padding(.horizontal, rowPadding)
                        .padding(.vertical, 12)
                        .background(Color.primary.opacity(idx.isMultiple(of: 2) ? 0 : 0.025))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
                if displayedRows.isEmpty {
                    Text("No players to show").font(.subheadline).foregroundStyle(.secondary).padding(24)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tableViewportWidth = $0 }
        .accessibilityIdentifier("ranking-table-scroll")
        .background(appearance.panel)
    }

    @ViewBuilder private func destination(for name: String) -> some View {
        if let playerDestination {
            playerDestination(name)
        } else {
            SitePlayerDetailView(name: name, year: year, section: section, format: section == .vollis ? oneOnOneFormat : "")
        }
    }

    private func playerLabel(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).fontWeight(.semibold)
                .accessibilityIdentifier("ranking-\(name)-name")
            if let note = playerNotes[name] {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tableCell(_ value: String, width: CGFloat, alignment: Alignment = .center) -> some View {
        Text(value)
            .lineLimit(1)
            .fixedSize()
            .frame(width: width, alignment: alignment)
    }

    private func rankColor(_ index: Int) -> Color {
        switch index {
        case 0: return Color(red: 0.83, green: 0.69, blue: 0.22)
        case 1: return Color(red: 0.75, green: 0.75, blue: 0.75)
        case 2: return Color(red: 0.8, green: 0.5, blue: 0.2)
        default: return .secondary
        }
    }

    // Names sit above their stats. Larger text adds rows as needed, keeping
    // every label and value inside the screen.
    private var stackedStandings: some View {
        VStack(spacing: 0) {
            SiteLimitedRows(Array(displayedRows.enumerated()), id: \.element.id) { idx, row in
                NavigationLink {
                    destination(for: row.name)
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(idx + 1)").foregroundStyle(.secondary)
                            playerLabel(row.name)
                        }
                        LazyVGrid(columns: metricColumns, alignment: .leading, spacing: 10) {
                            if showRating {
                                stackedStat("Rating", id: "ranking-\(row.id)-rating", value: row.rating.map { String(format: "%.2f", $0) } ?? "—", accented: true)
                            }
                            stackedStat("W", id: "ranking-\(row.id)-wins", value: "\(row.wins)")
                            stackedStat("L", id: "ranking-\(row.id)-losses", value: "\(row.losses)")
                            if showTies { stackedStat("Ties", id: "ranking-\(row.id)-ties", value: "\(row.ties ?? 0)") }
                            if showPlusMinus {
                                let pm = row.plusMinus ?? 0
                                stackedStat("+/-", id: "ranking-\(row.id)-plusminus", value: pm > 0 ? "+\(pm)" : "\(pm)")
                            }
                            stackedStat("Win%", id: "ranking-\(row.id)-winpct", value: row.winPctDisplay)
                            stackedStat("Games", id: "ranking-\(row.id)-games", value: "\(row.gamesCount)")
                        }
                    }
                    .font(.subheadline).monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(idx.isMultiple(of: 2) ? 0 : 0.025))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if displayedRows.isEmpty {
                Text("No players to show").font(.subheadline).foregroundStyle(.secondary).padding(24)
            }
        }
    }

    private func stackedStat(_ label: String, id: String, value: String, accented: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).fontWeight(.semibold).foregroundStyle(accented ? appearance.accent : .primary)
                .accessibilityIdentifier(id)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

}

struct SiteStatsView: View {
    @Environment(\.sharedStats) private var shared
    @Environment(\.browseStartupScope) private var startupScope
    @Environment(\.browseLoadFinished) private var browseLoadFinished
    @Environment(\.siteAppearance) private var appearance

    @Binding var selectedOtherGame: String
    @Binding var section: GameSection
    @Binding var selectedYear: String
    var years: [String]
    var isActive: Bool
    @State private var dataRevision = UUID()
    @AppStorage("stats.doublesDivision") private var division = "open"
    @State private var doubles: DoublesStatsPayload?
    @State private var vollis: VollisStatsPayload?
    @State private var other: OtherStatsPayload?
    @State private var search = ""
    @State private var error: String?
    @State private var loading = false
    @ObservedObject private var auth = SiteAuthManager.shared
    @ObservedObject private var localGames = SiteLocalGameStore.shared
    @ObservedObject private var network = NetworkMonitor.shared

    private var localSelection: SiteLocalSelection {
        SiteLocalSelection(section: section, year: selectedYear, division: division, game: selectedOtherGame, filters: auth.statsFilters)
    }
    private var projectedDoubles: DoublesStatsPayload? { shared != nil ? doubles : SiteLocalStats.doubles(doubles, games: localGames.games, selection: localSelection) }
    private var projectedVollis: VollisStatsPayload? { shared != nil ? vollis : SiteLocalStats.vollis(vollis, games: localGames.games, selection: localSelection) }
    private var projectedOther: OtherStatsPayload? { shared != nil ? other : SiteLocalStats.other(other, games: localGames.games, selection: localSelection) }
    private var hasLocalChanges: Bool {
        guard shared == nil else { return false }
        let included = section == .doubles ? doubles?.syncedLocalGameIds : section == .vollis ? vollis?.syncedLocalGameIds : other?.syncedLocalGameIds
        let includesOwnStats = section == .doubles ? doubles?.includesOwnStats : section == .vollis ? vollis?.includesOwnStats : other?.includesOwnStats
        return SiteLocalStats.missing(localGames.games, included: included, includesOwnStats: includesOwnStats).contains {
            localSelection.matches($0) || localSelection.matches($0, today: true) || localSelection.matchesOtherToday($0)
        }
    }
    @State private var loadID = UUID()
    @State private var displayedCacheKey: String?

    private struct Snapshot: Codable {
        var doubles: DoublesStatsPayload?
        var vollis: VollisStatsPayload?
        var other: OtherStatsPayload?
    }

    private var cacheKey: String { "\(auth.selectedStatsCacheScope)-stats-\(section.rawValue)-\(selectedYear)-\(division)-1v1-\(selectedOtherGame)" }
    private var hasStats: Bool {
        switch section {
        case .doubles: return projectedDoubles != nil
        case .vollis: return projectedVollis != nil
        case .other: return projectedOther != nil
        }
    }

    var body: some View {
        Group {
            VStack(spacing: 0) {
                SiteSearchBar(search: $search, searchPrompt: "Search players...")
                ScrollView {
                    if let shared {
                        SiteSharedStatsHeader(selection: shared)
                    } else {
                        if search.isEmpty { SiteReviewFeature() }
                        SiteStatsFilterSummary(scope: .init(section: section.rawValue, year: selectedYear, game: selectedOtherGame))
                        OtherGameNavigation(section: $section, selection: $selectedOtherGame, selectedYear: $selectedYear)
                    }
                    if hasLocalChanges {
                        Text("Includes games saved on this phone. Ratings await website confirmation.")
                            .font(.caption).foregroundStyle(.secondary).padding(.horizontal)
                        if doubles == nil && vollis == nil && other == nil {
                            Text("Showing games saved on this phone. Connect to load earlier stats.")
                                .font(.caption).foregroundStyle(.secondary).padding(.horizontal)
                        }
                    }
                    if loading && !hasStats { ProgressView("Loading stats…").padding() }
                    if !network.isConnected && !hasStats {
                        Text(shared == nil ? "No saved stats for this selection yet. You can still add games offline." : "Connect to the internet to view shared stats.")
                            .foregroundStyle(.secondary).padding()
                    }
                    if let error { Text(error).foregroundStyle(.red).padding() }
                    switch section {
                    case .doubles:
                        if let d = projectedDoubles {
                            let otherToday = shared == nil ? (d.todayStatsByGame ?? []) : []
                            if !d.todayStats.isEmpty {
                                RankingTable(
                                    title: otherToday.isEmpty ? "Today's Stats" : "Today's Doubles",
                                    subtitle: gameCountLabel(d.todayGameCount),
                                    rows: filter(d.todayStats),
                                    showRating: true,
                                    showPlusMinus: true,
                                    sortLikeToday: true,
                                    year: d.displayYear,
                                    section: .doubles
                                )
                            }
                            SiteLimitedRows(otherToday) { block in
                                if let name = block.gameName {
                                    todayTable(block, year: "All years") {
                                        selectedOtherGame = name
                                        section = .other
                                        selectedYear = "All years"
                                        search = ""
                                    }
                                }
                            }
                            if d.showingPreviousYear {
                                Text("No doubles yet this year. Showing \(d.displayYear).")
                                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                            }
                            RankingTable(title: otherToday.isEmpty ? "Standings" : "Doubles standings", rows: filter(d.stats), showRating: true, year: d.displayYear, section: .doubles)
                            if !d.rareStats.isEmpty {
                                RankingTable(title: "Fewer than \(d.minimumGames) games", rows: filter(d.rareStats), showRating: true, year: d.displayYear, section: .doubles)
                            }
                        }
                    case .vollis:
                        if let v = projectedVollis {
                            if v.showingPreviousYear {
                                Text("No games yet this year. Showing \(v.displayYear).")
                                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                            }
                            if let today = v.todayStats, !today.isEmpty {
                                RankingTable(
                                    title: "Today's Stats",
                                    subtitle: gameCountLabel(v.todayGameCount ?? today.count),
                                    rows: filter(today),
                                    showRating: false,
                                    showPlusMinus: true,
                                    sortLikeToday: true,
                                    year: v.displayYear,
                                    section: .vollis
                                )
                            }
                            RankingTable(title: nil, rows: filter(v.stats), showRating: v.stats.contains { $0.rating != nil }, year: v.displayYear, section: .vollis)
                        }
                    case .other:
                        if let o = projectedOther {
                            if o.showingPreviousYear {
                                Text("No games yet this year. Showing \(o.displayYear).")
                                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                            }
                            SiteLimitedRows(o.todayStatsByGame.filter { selectedOtherGame.isEmpty || $0.gameName == selectedOtherGame }) { block in
                                todayTable(block, year: o.displayYear)
                            }
                            if !selectedOtherGame.isEmpty && !o.gameCards.contains(where: { $0.gameName == selectedOtherGame }) {
                                Text("No \(selectedOtherGame) games in \(o.displayYear). Try All years.")
                                    .foregroundStyle(.secondary).padding()
                            }
                            SiteLimitedRows(o.gameCards.filter { selectedOtherGame.isEmpty || $0.gameName == selectedOtherGame }) { card in
                                RankingTable(title: card.gameName, subtitle: card.ratingEnabled == true ? "Skill rating · \(card.ratedGames ?? 0) rated · \(card.unratedGames ?? 0) excluded" : nil, rows: filter(card.stats), showRating: card.ratingEnabled == true, year: o.displayYear, section: .other)
                                if !card.rareStats.isEmpty {
                                    RankingTable(title: "\(card.gameName ?? "") · rare", rows: filter(card.rareStats), showRating: card.ratingEnabled == true, year: o.displayYear, section: .other)
                                }
                            }
                        }
                    }
                }
                .id("\(section.rawValue)-\(selectedYear)-\(search)")
                .background(appearance.background)
                .refreshable { await load(force: true) }
            }
            .environment(\.oneOnOneFormat, section == .vollis ? selectedOtherGame : "")
            .navigationTitle(section == .vollis ? "1v1 Stats" : "Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let shared {
                    ToolbarItem(placement: .topBarTrailing) {
                        SiteCopyLinkButton(url: shared.url, isPublicLink: true)
                    }
                } else {
                    ToolbarItem(placement: .topBarLeading) {
                        SiteYearMenu(selectedYear: $selectedYear, years: years)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        SiteCopyLinkButton(url: SitePublicLink.stats(section: section, year: selectedYear, gameName: selectedOtherGame))
                    }
                }
            }
            .task(id: "\(cacheKey)-\(isActive)-\(dataRevision)-\(network.isConnected)-\(SiteStatsFilters.day(Date()))") {
                guard isActive else { return }
                let scope = startupScope
                await load()
                if shared == nil, !Task.isCancelled, auth.sessionReady { browseLoadFinished(scope) }
            }
            .onReceive(NotificationCenter.default.publisher(for: SiteBrowseCache.didChange, object: SiteBrowseCache.shared)
                .receive(on: RunLoop.main)) { _ in
                dataRevision = UUID()
            }
        }
    }

    private func todayTable(_ block: TodayOtherBlock, year: String, viewAllStats: (() -> Void)? = nil) -> some View {
        RankingTable(
            title: "Today's \(block.gameName ?? "Other")",
            subtitle: gameCountLabel(block.gameCount ?? block.stats.count),
            rows: filter(block.stats),
            showRating: false,
            showPlusMinus: true,
            sortLikeToday: true,
            year: year,
            section: .other,
            viewAllStats: viewAllStats
        )
    }

    private func filter(_ rows: [RankingRow]) -> [RankingRow] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return rows }
        return rows.filter { $0.name.lowercased().contains(q) }
    }

    private func gameCountLabel(_ n: Int) -> String {
        n == 1 ? "1 game" : "\(n) games"
    }

    @MainActor
    private func load(force: Bool = false) async {
        let loadStarted = Date()
        defer { SitePerformance.record("standings-load", since: loadStarted) }
        guard auth.sessionReady else { return }
        let requestID = UUID()
        loadID = requestID
        let key = cacheKey
        let scope = auth.selectedStatsCacheScope
        let cache = SiteBrowseCache.shared
        let generation = cache.generation
        let cached = shared == nil ? await cache.loadAsync(Snapshot.self, key: key) : nil
        guard !Task.isCancelled, loadID == requestID, cache.generation == generation else { return }
        if let cached, displayedCacheKey != key {
            doubles = cached.value.doubles
            vollis = cached.value.vollis
            other = cached.value.other
        } else if displayedCacheKey != key {
            doubles = nil
            vollis = nil
            other = nil
        }
        if let cached, !Calendar.current.isDateInToday(cached.savedAt) {
            doubles?.todayStats = []; doubles?.todayGameCount = 0; doubles?.todayStatsByGame = []
            vollis?.todayStats = []; vollis?.todayGameCount = 0
            other?.todayStatsByGame = []; other?.todayGames = []
        }
        displayedCacheKey = key
        loading = false
        error = nil
        if !network.isConnected { return }
        if !force, cached?.isFresh() == true { return }
        loading = true
        defer { if loadID == requestID { loading = false } }
        error = nil
        let year = selectedYear == "All" ? "All years" : selectedYear
        do {
            switch section {
            case .doubles:
                let payload = try await PythonAnywhereClient.shared.doublesStats(year: year, shared: shared)
                try Task.checkCancellation()
                guard loadID == requestID, auth.selectedStatsCacheScope == scope, cache.generation == generation else { return }
                doubles = payload
            case .vollis:
                let payload = try await PythonAnywhereClient.shared.oneOnOneStats(year: year, format: selectedOtherGame, shared: shared)
                try Task.checkCancellation()
                guard loadID == requestID, auth.selectedStatsCacheScope == scope, cache.generation == generation else { return }
                vollis = payload
            case .other:
                if shared?.family == .volleyball {
                    let payload = try await PythonAnywhereClient.shared.volleyballStats(year: year, shared: shared)
                    guard !Task.isCancelled, loadID == requestID, cache.generation == generation else { return }
                    other = payload
                    return
                }
                var payload = try await PythonAnywhereClient.shared.otherStats(year: year, shared: shared)
                if payload.includesVolleyball != true {
                    let volleyball = try await PythonAnywhereClient.shared.volleyballStats(year: payload.displayYear, shared: shared)
                    payload.gameCards.removeAll { $0.isConsolidated == true }
                    payload.gameCards.append(contentsOf: volleyball.gameCards)
                }
                try Task.checkCancellation()
                guard loadID == requestID, auth.selectedStatsCacheScope == scope, cache.generation == generation else { return }
                other = payload
            }
            if shared == nil {
                await cache.saveAsync(Snapshot(doubles: doubles, vollis: vollis, other: other), key: key, generation: generation)
            }
        } catch {
            guard !Task.isCancelled, loadID == requestID else { return }
            if shared != nil { doubles = nil; vollis = nil; other = nil }
            self.error = hasStats ? "Showing saved stats. " + error.localizedDescription : error.localizedDescription
        }
    }
}

struct SiteGamesView: View {
    @Environment(\.sharedStats) private var shared
    @Environment(\.browseStartupScope) private var startupScope
    @Environment(\.browseLoadFinished) private var browseLoadFinished
    @Environment(\.siteAppearance) private var appearance

    @Binding var selectedOtherGame: String
    @Binding var section: GameSection
    @Binding var selectedYear: String
    var years: [String]
    var isActive: Bool
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var dataRevision = UUID()
    var canEdit: Bool
    var onEditDoubles: (DoublesGame) -> Void
    var onEditVollis: (VollisGame) -> Void
    @State private var doubles: [DoublesGame] = []
    @State private var vollis: [VollisGame] = []
    @State private var other: [OtherGame] = []
    @AppStorage("stats.doublesDivision") private var division = "open"
    @State private var gamesExpanded = true
    @State var search = ""
    @State private var loading = false
    @State private var nextOffset: Int?
    @State private var totalGames: Int?
    @State private var error: String?
    @State private var banner: String?
    @State private var bannerIsError = false
    @State private var isDeleting = false
    @State private var successTick = 0
    @State private var openedPlayer: SitePlayerRoute?
    @State private var editingOtherGame: OtherGame?
    @State private var loadID = UUID()
    @State private var displayedCacheKey: String?
    private typealias Snapshot = SiteGamesSnapshot
    @ObservedObject private var network = NetworkMonitor.shared
    @ObservedObject private var queue = SiteOfflineQueue.shared
    @ObservedObject private var localGames = SiteLocalGameStore.shared

    @State private var syncedLocalGameIds: [String]? = nil
    @State private var includesOwnStats: Bool? = nil
    private var pendingRows: [SiteLocalGame] {
        guard shared == nil else { return [] }
        let selection = SiteLocalSelection(section: section, year: selectedYear, division: division, game: selectedOtherGame, filters: auth.statsFilters, search: search)
        return SiteLocalStats.missing(localGames.games, included: syncedLocalGameIds, includesOwnStats: includesOwnStats).filter { selection.matches($0) }.sorted { $0.day > $1.day || ($0.day == $1.day && $0.localID < $1.localID) }
    }
    private var gamesCacheKey: String {
        SiteGamesSelection(scope: auth.selectedStatsCacheScope, section: section, year: selectedYear,
                           division: division, otherGame: selectedOtherGame, search: search).cacheKey
    }

    var body: some View {
        Group {
            VStack(spacing: 0) {
                SiteSearchBar(search: $search, searchPrompt: "Search")
                if loading {
                    ProgressView(doubles.isEmpty && vollis.isEmpty && other.isEmpty ? "Loading games…" : "Updating games…")
                        .padding(8)
                }
                if isDeleting && banner == nil {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Deleting game…")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                    }
                    .padding(12)
                    .background(appearance.panel, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                    .accessibilityElement(children: .combine)
                }
                if let banner {
                    SiteAddBanner(text: banner, isError: bannerIsError)
                        .padding(.horizontal)
                }
                if let error {
                    SiteAddBanner(text: error, isError: true)
                        .padding(.horizontal)
                }
                List {
                    if let shared {
                        SiteSharedStatsHeader(selection: shared)
                    } else {
                        SiteStatsFilterSummary(scope: .init(section: section.rawValue, year: selectedYear,
                                                            game: selectedOtherGame, search: search))
                        OtherGameNavigation(section: $section, selection: $selectedOtherGame, selectedYear: $selectedYear)
                    }
                    Section {
                        SiteSectionBubble(title: "Games", count: totalGames.map { $0 + pendingRows.count } ?? visibleGameCount, expanded: $gamesExpanded)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(appearance.panel)
                            .listRowSeparator(.hidden)
                        if gamesExpanded {
                            switch section {
                            case .doubles:
                                ForEach(filteredDoubles) { g in
                                    if g.id < 0 { Text("Saved on this phone · waiting for website stats").font(.caption).foregroundStyle(.secondary) }
                                    DoublesGameRow(game: g, year: selectedYear, section: .doubles)
                                        .listRowSeparator(.hidden)
                                        .listRowBackground(appearance.panel)
                                        .listRowInsets(EdgeInsets())
                                    .buttonStyle(.borderless)
                                    .swipeActions {
                                        if canEdit && g.id > 0 && g.id < 4_294_967_296 && !isDeleting {
                                            Button("Edit") { onEditDoubles(g) }
                                            Button("Delete", role: .destructive) { Task { await deleteDoubles(g) } }
                                        }
                                    }
                                    .contextMenu {
                                        if canEdit && g.id > 0 && g.id < 4_294_967_296 && !isDeleting {
                                            Button("Edit") { onEditDoubles(g) }
                                            Button("Delete", role: .destructive) { Task { await deleteDoubles(g) } }
                                        }
                                    }
                                }
                            case .vollis:
                                ForEach(filteredVollis) { g in
                                    if g.id < 0 { Text("Saved on this phone · waiting for website stats").font(.caption).foregroundStyle(.secondary) }
                                    VollisGameRow(game: g, year: selectedYear, section: .vollis)
                                        .listRowSeparator(.hidden)
                                        .listRowBackground(appearance.panel)
                                        .listRowInsets(EdgeInsets())
                                    .buttonStyle(.borderless)
                                    .swipeActions {
                                        if canEdit && g.canEdit == true && !isDeleting {
                                            Button("Edit") { if let original = g.otherGame { editingOtherGame = original } else { onEditVollis(g) } }
                                            Button("Delete", role: .destructive) { Task { await deleteVollis(g) } }
                                        }
                                    }
                                    .contextMenu {
                                        if canEdit && g.canEdit == true && !isDeleting {
                                            Button("Edit") { if let original = g.otherGame { editingOtherGame = original } else { onEditVollis(g) } }
                                            Button("Delete", role: .destructive) { Task { await deleteVollis(g) } }
                                        }
                                    }
                                }
                            case .other:
                                ForEach(filteredOther) { g in
                                    VStack(alignment: .leading, spacing: 7) {
                                        if g.id < 0 { Text("Saved on this phone · waiting for website stats").font(.caption).foregroundStyle(.secondary) }
                                        Text("\(g.gameName ?? "") · \(g.gameType ?? "")").font(.headline)
                                        SiteGameDateLabel(raw: g.gameDate ?? g.gameDateOnly)
                                        if g.isTie { Text("Tie").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
                                        SiteOtherGameScorePanel(game: g, winner: true, year: selectedYear)
                                        SiteOtherGameScorePanel(game: g, winner: false, year: selectedYear)
                                        if let c = g.comment, !c.isEmpty { Text(c).font(.caption).italic() }
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 10)
                                        .listRowSeparator(.hidden)
                                        .listRowBackground(appearance.panel)
                                        .listRowInsets(EdgeInsets())
                                    .buttonStyle(.borderless)
                                    .swipeActions {
                                        if canEdit && g.id > 0 && g.id < 4_294_967_296 && !isDeleting {
                                            Button("Edit") { editingOtherGame = g }
                                            Button("Delete", role: .destructive) { Task { await deleteOther(g) } }
                                        }
                                    }
                                    .contextMenu {
                                        if canEdit && g.id > 0 && g.id < 4_294_967_296 && !isDeleting {
                                            Button("Edit") { editingOtherGame = g }
                                            Button("Delete", role: .destructive) { Task { await deleteOther(g) } }
                                        }
                                    }
                                }
                            }
                            if let nextOffset, !loading, error == nil {
                                Color.clear.frame(height: 1)
                                    .listRowInsets(EdgeInsets())
                                    .listRowSeparator(.hidden)
                                    .accessibilityHidden(true)
                                    .id(nextOffset)
                                    .onAppear { Task { await load(older: true) } }
                            }
                        }
                    }
                }
                .id("\(section.rawValue)-\(selectedYear)-\(search)")
                .listStyle(.insetGrouped)
                .contentMargins(.top, 0, for: .scrollContent)
                .scrollContentBackground(.hidden)
                .background(appearance.background)
                .environment(\.openSitePlayer, OpenSitePlayerAction { openedPlayer = $0 })
            }
            .navigationDestination(item: $openedPlayer) { route in
                SitePlayerDetailView(name: route.name, year: route.year, section: route.section, format: section == .vollis ? selectedOtherGame : "")
                    .environment(\.openSitePlayer, nil)
            }
            .sheet(item: $editingOtherGame, onDismiss: { Task { await load(force: true) } }) { game in
                SiteAddGameEditor(game: .other(game))
            }
            .navigationTitle(section == .vollis ? "1v1 Games" : "Games")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let shared {
                    ToolbarItem(placement: .topBarTrailing) {
                        SiteCopyLinkButton(url: shared.url, isPublicLink: true)
                    }
                } else {
                    ToolbarItem(placement: .topBarLeading) {
                        SiteYearMenu(selectedYear: $selectedYear, years: years)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        SiteCopyLinkButton(url: SitePublicLink.games(section: section, year: selectedYear, gameName: selectedOtherGame))
                    }
                }
            }
            .sensoryFeedback(.success, trigger: successTick)
            .refreshable { await load(force: true) }
            .task(id: "\(auth.selectedStatsCacheScope)-\(section.rawValue)-\(selectedYear)-\(division)-\(isActive)-\(dataRevision)-\(search)-\(selectedOtherGame)-\(network.isConnected)") {
                guard isActive else { return }
                error = nil
                if !search.isEmpty {
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                }
                let scope = startupScope
                await load()
                if shared == nil, !Task.isCancelled, auth.sessionReady { browseLoadFinished(scope) }
            }
            .onReceive(NotificationCenter.default.publisher(for: SiteBrowseCache.didChange, object: SiteBrowseCache.shared)
                .receive(on: RunLoop.main)) { _ in
                dataRevision = UUID()
            }
        }
    }

    private var visibleGameCount: Int {
        switch section {
        case .doubles: return filteredDoubles.count
        case .vollis: return filteredVollis.count
        case .other: return filteredOther.count
        }
    }

    // Modern servers search the full history. A legacy server returns everything
    // without a total; retain local filtering during an app/server rollout.
    private func legacyMatches(_ text: String) -> Bool {
        search.split { $0.isWhitespace || $0 == "," }.allSatisfy {
            text.localizedCaseInsensitiveContains(String($0))
        }
    }
    private var filteredDoubles: [DoublesGame] {
        if totalGames != nil { return pendingRows.compactMap { $0.doublesGame } + doubles }
        return pendingRows.compactMap { $0.doublesGame } + doubles.filter { legacyMatches([$0.winner1, $0.winner2, $0.loser1, $0.loser2, $0.comments].compactMap { $0 }.joined(separator: " ")) }
    }
    private var filteredVollis: [VollisGame] {
        if totalGames != nil { return pendingRows.compactMap { $0.vollisGame } + vollis }
        return pendingRows.compactMap { $0.vollisGame } + vollis.filter { legacyMatches("\($0.winner ?? "") \($0.loser ?? "")") }
    }
    private var filteredOther: [OtherGame] {
        if totalGames != nil { return pendingRows.compactMap { $0.otherGame } + other }
        return pendingRows.compactMap { $0.otherGame } + other.filter { (selectedOtherGame.isEmpty || $0.gameName == selectedOtherGame) && legacyMatches("\($0.gameName ?? "") \($0.displayWinners) \($0.displayLosers)") }
    }

    @MainActor
    private func load(force: Bool = false, older: Bool = false) async {
        let loadStarted = Date()
        defer { SitePerformance.record("games-load", since: loadStarted) }
        let auth = SiteAuthManager.shared
        guard auth.sessionReady else { return }
        if older && (loading || nextOffset == nil) { return }
        let initialOffset = shared?.search == search ? shared?.offset ?? 0 : 0
        let offset = older ? (nextOffset ?? 0) : initialOffset
        let requestID = UUID()
        loadID = requestID
        loading = true
        defer { if loadID == requestID { loading = false } }
        let scope = auth.selectedStatsCacheScope
        let year = selectedYear == "All" ? "All years" : selectedYear
        let key = gamesCacheKey
        let cache = SiteBrowseCache.shared
        let generation = cache.generation
        let cached = shared == nil ? await cache.loadAsync(Snapshot.self, key: key) : nil
        guard !Task.isCancelled, loadID == requestID, cache.generation == generation else { return }
        if displayedCacheKey != key { banner = nil }
        if let cached, displayedCacheKey != key {
            doubles = cached.value.doubles
            vollis = cached.value.vollis
            other = cached.value.other
            nextOffset = cached.value.nextOffset
            totalGames = cached.value.total
            syncedLocalGameIds = cached.value.syncedLocalGameIds
            includesOwnStats = cached.value.includesOwnStats
        } else if displayedCacheKey != key {
            doubles = []
            vollis = []
            other = []
            nextOffset = nil
            totalGames = nil
            syncedLocalGameIds = nil
            includesOwnStats = nil
        }
        displayedCacheKey = key
        error = nil
        if !network.isConnected {
            if shared != nil { error = "Connect to the internet to view shared games." }
            return
        }
        if !force, !older, cached?.isFresh() == true { return }
        do {
            switch section {
            case .doubles:
                let p = try await PythonAnywhereClient.shared.doublesGames(year: year, offset: offset, search: search, shared: shared)
                try Task.checkCancellation()
                guard loadID == requestID, gamesCacheKey == key, auth.selectedStatsCacheScope == scope, cache.generation == generation else { return }
                doubles = older ? doubles + p.games.filter { game in !doubles.contains { $0.id == game.id } } : p.games
                nextOffset = p.nextOffset
                if !older {
                    totalGames = p.total
                    syncedLocalGameIds = p.syncedLocalGameIds
                    includesOwnStats = p.includesOwnStats
                }
            case .vollis:
                let p = try await PythonAnywhereClient.shared.oneOnOneGames(year: year, format: selectedOtherGame, offset: offset, search: search, shared: shared)
                try Task.checkCancellation()
                guard loadID == requestID, gamesCacheKey == key, auth.selectedStatsCacheScope == scope, cache.generation == generation else { return }
                vollis = older ? vollis + p.games.filter { game in !vollis.contains { $0.id == game.id } } : p.games
                nextOffset = p.nextOffset
                if !older {
                    totalGames = p.total
                    syncedLocalGameIds = p.syncedLocalGameIds
                    includesOwnStats = p.includesOwnStats
                }
            case .other:
                let p = try await PythonAnywhereClient.shared.otherGames(year: year, gameName: selectedOtherGame.isEmpty ? nil : selectedOtherGame, offset: offset, search: search, shared: shared)
                try Task.checkCancellation()
                guard loadID == requestID, gamesCacheKey == key, auth.selectedStatsCacheScope == scope, cache.generation == generation else { return }
                other = older ? other + p.games.filter { game in !other.contains { $0.id == game.id } } : p.games
                nextOffset = p.nextOffset
                if !older {
                    totalGames = p.total
                    syncedLocalGameIds = p.syncedLocalGameIds
                    includesOwnStats = p.includesOwnStats
                }
            }
            if shared == nil {
                await cache.saveAsync(Snapshot(syncedLocalGameIds: syncedLocalGameIds, includesOwnStats: includesOwnStats, doubles: doubles, vollis: vollis, other: other, nextOffset: nextOffset, total: totalGames), key: key, generation: generation)
            }
            error = nil
        } catch {
            guard !Task.isCancelled, loadID == requestID else { return }
            if shared != nil {
                doubles = []; vollis = []; other = []; nextOffset = nil; totalGames = nil
            }
            self.error = (cached == nil ? "" : "Showing saved games. ") + error.localizedDescription
        }
    }

    private func showDeletedBanner(offline: Bool = false) {
        error = nil
        bannerIsError = false
        banner = offline ? "Deleted offline — will sync" : "Game deleted"
        successTick += 1
    }

    @MainActor
    private func deleteDoubles(_ g: DoublesGame) async {
        guard !isDeleting else { return }
        isDeleting = true
        banner = nil
        error = nil
        defer { isDeleting = false }
        if !network.isConnected {
            queue.enqueue(method: "DELETE", path: "/api/doubles/games/\(g.id)", body: nil)
            doubles.removeAll { $0.id == g.id }
            showDeletedBanner(offline: true)
            return
        }
        do {
            try await PythonAnywhereClient.shared.deleteDoubles(id: g.id)
            doubles.removeAll { $0.id == g.id }
            showDeletedBanner()
        } catch {
            banner = nil
            self.error = error.localizedDescription
        }
    }
    @MainActor
    private func deleteVollis(_ g: VollisGame) async {
        guard !isDeleting else { return }
        isDeleting = true
        banner = nil
        error = nil
        defer { isDeleting = false }
        do {
            if g.source == "other", let id = g.sourceId {
                try await PythonAnywhereClient.shared.deleteOther(id: id)
            } else {
                try await PythonAnywhereClient.shared.deleteVollis(id: g.sourceId ?? g.id)
            }
            vollis.removeAll { $0.id == g.id }
            showDeletedBanner()
        } catch {
            banner = nil
            self.error = error.localizedDescription
        }
    }
    @MainActor
    private func deleteOther(_ g: OtherGame) async {
        guard !isDeleting else { return }
        isDeleting = true
        banner = nil
        error = nil
        defer { isDeleting = false }
        do {
            try await PythonAnywhereClient.shared.deleteOther(id: g.id)
            other.removeAll { $0.id == g.id }
            showDeletedBanner()
        } catch {
            banner = nil
            self.error = error.localizedDescription
        }
    }
}

struct OpenSitePlayerAction {
    var handler: (SitePlayerRoute) -> Void
    func callAsFunction(_ route: SitePlayerRoute) { handler(route) }
}

private struct OpenSitePlayerKey: EnvironmentKey {
    static let defaultValue: OpenSitePlayerAction? = nil
}

extension EnvironmentValues {
    var openSitePlayer: OpenSitePlayerAction? {
        get { self[OpenSitePlayerKey.self] }
        set { self[OpenSitePlayerKey.self] = newValue }
    }
}

struct SitePlayerNameLink: View {
    @Environment(\.oneOnOneFormat) private var oneOnOneFormat
    var name: String
    var year: String?
    var section: GameSection
    var color: Color
    @Environment(\.openSitePlayer) private var openSitePlayer

    var body: some View {
        if let year {
            if let open = openSitePlayer {
                Button {
                    open(SitePlayerRoute(name: name, year: year, section: section))
                } label: {
                    Text(name).foregroundStyle(color)
                }
                .buttonStyle(.borderless)
            } else {
                NavigationLink {
                    SitePlayerDetailView(name: name, year: year, section: section, format: section == .vollis ? oneOnOneFormat : "")
                } label: {
                    Text(name).foregroundStyle(color)
                }
                .buttonStyle(.plain)
            }
        } else {
            Text(name).foregroundStyle(color)
        }
    }
}

struct SitePlayerNamesLine: View {
    var names: [String]
    var year: String
    var section: GameSection
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                SitePlayerNameLink(name: name, year: year, section: section, color: color)
            }
        }
    }
}

struct SiteGameDateLabel: View {
    var raw: String?

    var body: some View {
        Group {
            if let date = DoublesGame.parseDate(raw) {
                if raw?.contains(":") == true {
                    Text(date.formatted(.dateTime.month(.wide).day().year().hour().minute()))
                } else {
                    Text(date, style: .date)
                }
            } else if let raw, !raw.isEmpty {
                Text(raw)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

struct SiteTeamScorePanel<Players: View>: View {
    var score: Int?
    var winner: Bool
    var isTie = false
    var showsTeamScore = true
    @ViewBuilder var players: Players

    private var color: Color { isTie ? .secondary : (winner ? .green : .red) }
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(isTie ? (winner ? "SIDE 1" : "SIDE 2") : (winner ? "WINNERS" : "LOSERS"))
                    .font(.caption2.weight(.bold)).tracking(1).foregroundStyle(.secondary)
                players.font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsTeamScore {
                Text(score.map(String.init) ?? "—")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .monospacedDigit().foregroundStyle(color)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .leading) {
            Capsule().fill(color).frame(width: 3).padding(.vertical, 10)
        }
    }
}

struct SiteOtherGameScorePanel: View {
    var game: OtherGame
    var winner: Bool
    var year: String

    private var color: Color { game.isTie ? .primary : (winner ? .green : .red) }
    private var individual: Bool { game.editingScoreType == "individual" }

    var body: some View {
        SiteTeamScorePanel(score: winner ? game.winnerScore : game.loserScore,
                           winner: winner, isTie: game.isTie, showsTeamScore: !individual) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(game.displayPlayers(winner: winner).enumerated()), id: \.offset) { _, player in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        SitePlayerNameLink(name: player.name, year: year, section: .other, color: color)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if individual {
                            Text(player.score.map(String.init) ?? "—")
                                .font(.system(.title2, design: .rounded, weight: .bold))
                                .monospacedDigit().foregroundStyle(color)
                                .fixedSize()
                        }
                    }
                }
            }
        }
    }
}

struct DoublesGameRow: View {
    @ObservedObject private var auth = SiteAuthManager.shared
    var game: DoublesGame
    var year: String? = nil
    var section: GameSection = .doubles
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let format = game.gameName { Text(format).font(.subheadline.weight(.semibold)) }
            SiteGameDateLabel(raw: game.gameDate)
            SiteTeamScorePanel(score: game.winnerScore, winner: true) {
                playerPair(game.winner1, game.winner2, color: .green)
            }
            SiteTeamScorePanel(score: game.loserScore, winner: false) {
                playerPair(game.loser1, game.loser2, color: .red)
            }
            if !game.comment.isEmpty { Text(game.comment).font(.caption).foregroundStyle(.secondary) }
            if let by = game.authorDisplayName(currentUsername: auth.username, currentDisplayName: auth.displayName) {
                Text("by \(by)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func playerPair(_ a: String?, _ b: String?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let a, !a.isEmpty { SitePlayerNameLink(name: a, year: year, section: section, color: color) }
            if let b, !b.isEmpty { SitePlayerNameLink(name: b, year: year, section: section, color: color) }
        }
    }
}

struct VollisGameRow: View {
    var game: VollisGame
    var year: String? = nil
    var section: GameSection = .vollis
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(game.gameName ?? "Vollis").font(.subheadline.weight(.semibold))
            SiteGameDateLabel(raw: game.gameDate)
            SiteTeamScorePanel(score: game.winnerScore, winner: true) {
                if let name = game.winner { SitePlayerNameLink(name: name, year: year, section: section, color: .green) }
            }
            SiteTeamScorePanel(score: game.loserScore, winner: false) {
                if let name = game.loser { SitePlayerNameLink(name: name, year: year, section: section, color: .red) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct OtherGameNavigation: View {
    @Environment(\.browseReady) private var browseReady
    @Environment(\.browseIsActive) private var isActive
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var navigationRevision = UUID()
    @Environment(\.siteAppearance) private var appearance

    @Binding var section: GameSection
    @Binding var selection: String
    @Binding var selectedYear: String
    @AppStorage("stats.doublesDivision") private var division = "open"
    @State private var defaultYears: [String: String] = [:]
    @State private var vollisDefaultYear = "All years"
    @State private var oneOnOneFormats: [String] = ["Vollis"]
    @State private var groups: [String: [String]] = ["Volleyball": ["No jump"]]
    @State private var loadError = false
    @State private var expanded = false

    private var selectedGame: String {
        section == .doubles ? "Doubles" : section == .vollis ? "1v1" : selection
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                if section == .doubles {
                    divisionChoice("Men’s", value: "open")
                    divisionChoice("Women’s", value: "women")
                } else {
                    Text(selectedGame.isEmpty ? "Choose a game" : selectedGame)
                        .font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 4)
                Button {
                    withAnimation { expanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text("Browse games")
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }.font(.caption)
                }
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            }
            if section == .vollis {
                Picker("Format", selection: $selection) {
                    Text("All 1v1").tag("")
                    ForEach(oneOnOneFormats, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
            }
            if expanded { gameChoices.padding(.top, 12) }
        }
        .padding()
        .onAppear { expanded = selectedGame.isEmpty }
        .onChange(of: selectedGame) { _, game in expanded = game.isEmpty }
        .task(id: "\(auth.sessionReady)-\(auth.selectedStatsCacheScope)-\(auth.statsViewRevision)-\(browseReady)-\(isActive)-\(expanded)-\(navigationRevision)") {
            guard auth.sessionReady, isActive, browseReady || expanded else { return }
            await load()
        }
        .onReceive(NotificationCenter.default.publisher(for: SiteBrowseCache.didChange, object: SiteBrowseCache.navigation)
            .receive(on: RunLoop.main)) { _ in navigationRevision = UUID() }
    }

    private var gameChoices: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(groups.keys.sorted { a, b in
                if a == "Volleyball" { return b != "Volleyball" }
                if b == "Volleyball" { return false }
                return a < b
            }, id: \.self) { category in
                Text(category).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 8) {
                    if category == "Volleyball" {
                        choice("Doubles", value: "", destination: .doubles)
                        choice("1v1", value: "", destination: .vollis)
                        choice("No jump", value: "No jump")
                        if !selection.isEmpty && selection != "No jump" && (groups[category] ?? []).contains(selection) {
                            choice(selection, value: selection)
                        }
                    } else {
                        ForEach((groups[category] ?? []).sorted(), id: \.self) { name in
                            choice(name, value: name)
                        }
                    }
                }
                if category == "Volleyball" {
                    DisclosureGroup("More volleyball games") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 8) {
                            ForEach((groups[category] ?? []).filter { $0 != "No jump" && $0 != selection }.sorted(), id: \.self) { name in
                                choice(name, value: name)
                            }
                        }.padding(.top, 8)
                    }
                }
            }
            if loadError {
                Button("Retry loading game choices") { Task { await load() } }
            }
        }
    }

    private func load() async {
        let scope = auth.selectedStatsCacheScope
        do {
            let navigation = try await PythonAnywhereClient.shared.otherNavigationGroups()
            guard !Task.isCancelled, auth.selectedStatsCacheScope == scope else { return }
            groups = navigation.groups
            defaultYears = navigation.defaultYears
            vollisDefaultYear = navigation.vollisDefaultYear
            oneOnOneFormats = navigation.formats
            loadError = false
        } catch { if !Task.isCancelled, auth.selectedStatsCacheScope == scope { loadError = true } }
    }

    private func divisionChoice(_ title: String, value: String) -> some View {
        Button { division = value } label: {
            Text(title)
                .font(.subheadline.weight(division == value ? .semibold : .regular))
                .foregroundStyle(division == value ? Color.primary : .secondary)
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) {
                    if division == value { Rectangle().frame(height: 2) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(division == value ? .isSelected : [])
    }

    private func choice(_ title: String, value: String, destination: GameSection = .other) -> some View {
        let selected = section == destination && (destination != .other || selection == value)
        return Button {
            selection = destination == .other ? value : ""
            section = destination
            switch destination {
            case .doubles: selectedYear = String(Calendar.current.component(.year, from: Date()))
            case .vollis: selectedYear = vollisDefaultYear
            case .other: selectedYear = defaultYears[value] ?? "All years"
            }
            expanded = false
        } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? Color.accentColor.opacity(0.18) : appearance.panel, in: RoundedRectangle(cornerRadius: appearance.style.radius(10)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
