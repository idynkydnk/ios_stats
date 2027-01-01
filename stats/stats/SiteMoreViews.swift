import SwiftUI
import Combine
import PhotosUI

struct SiteMoreView: View {
    let locationScope: SiteLocationScope
    var onHome: () -> Void
    @Environment(\.siteAppearance) private var appearance
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var shortcut: Shortcut?

    private enum Shortcut: Hashable { case recaps, flyers }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    shortcuts
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    if auth.isLoggedIn {
                        NavigationLink { SiteYearInReview.mine } label: {
                            Label("My 2026 in Review", systemImage: "person.crop.circle")
                        }
                    }
                    NavigationLink { SiteYearInReview() } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("2026 in Review")
                                Text("Doubles highlights by location")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "sunset.fill") }
                    }
                    if auth.isLoggedIn {
                        NavigationLink { SitePlayersView() } label: {
                            Label("Players", systemImage: "person.2.fill")
                        }
                        NavigationLink { SitePetCharactersView() } label: {
                            Label("Pet characters", systemImage: "pawprint")
                        }
                    }
                    if auth.isLoggedIn {
                        NavigationLink { SiteTournamentsView() } label: {
                            Label("Tournaments", systemImage: "sportscourt")
                        }
                    }
                    NavigationLink { SiteSeasonsView() } label: {
                        Label("Seasons", systemImage: "trophy")
                    }
                }
                .listRowBackground(appearance.panel)

                Section("Stats filters") {
                    NavigationLink { SiteTimeFrameView(onApply: onHome) } label: {
                        Label("Custom time frame", systemImage: "calendar")
                    }
                    NavigationLink { SiteLocationFilterView(scope: locationScope, onApply: onHome) } label: {
                        Label("Location", systemImage: "mappin.and.ellipse")
                    }
                    if auth.isLoggedIn {
                        NavigationLink { SiteStatsSourcesView(onApply: onHome) } label: {
                            Label("Stats to include", systemImage: "slider.horizontal.3")
                        }
                    }
                    if auth.statsFilters.isActive {
                        Text(auth.statsFilters.summary).font(.caption).foregroundStyle(.secondary)
                        Button("Clear filters") { auth.setStatsFilters(SiteStatsFilters()) }
                    }
                }
                .listRowBackground(appearance.panel)

                Section("Settings") {
                    if auth.isLoggedIn {
                        NavigationLink { SiteAccountSettingsView() } label: {
                            LabeledContent {
                                if !auth.needsAccountName { Text(auth.accountDisplayName).lineLimit(1) }
                            } label: {
                                Label("Account", systemImage: "person.crop.circle")
                            }
                        }
                    }
                    NavigationLink { SiteAppearanceView() } label: {
                        Label("Appearance", systemImage: "paintpalette")
                    }
                    NavigationLink { SitePrivacySafetyView() } label: {
                        Label("Privacy and safety", systemImage: "hand.raised")
                    }
                    if auth.isAdmin {
                        DisclosureGroup {
                            NavigationLink("Admin dashboard") { SiteAdminView() }
                            NavigationLink("Site updates") { SiteUpdatesView() }
                            NavigationLink("Content reports") {
                                SiteRecapPageView(title: "Content reports",
                                    url: PythonAnywhereClient.shared.baseURL.appendingPathComponent("admin/content-reports"),
                                    showsCopyLink: false)
                            }
                        } label: {
                            Label("Admin", systemImage: "shield")
                        }
                    }
                }
                .listRowBackground(appearance.panel)
            }
            .environment(\.defaultMinListRowHeight, 48)
            .listSectionSpacing(14)
            .navigationTitle("Menu")
            .toolbar {
                if !auth.isLoggedIn {
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink("Login") { LoginView() }
                    }
                }
            }
            .navigationDestination(item: $shortcut) { destination in
                switch destination {
                case .recaps: SiteRecapsView()
                case .flyers: SiteFlyersView()
                }
            }
        }
    }

    private var shortcuts: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        let flyerColor = SiteAppearance(mode: appearance.mode, palette: appearance.palette == .violet ? .ocean : .violet).accent
        return layout {
            shortcutButton(.recaps, "AI Recaps", "newspaper.fill", appearance.accent)
            shortcutButton(.flyers, "Flyers", "photo.stack.fill", flyerColor)
        }
    }

    private func shortcutButton(_ destination: Shortcut, _ title: String, _ icon: String, _ color: Color) -> some View {
        Button { shortcut = destination } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: icon).font(.title2).foregroundStyle(color)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                .accessibilityHidden(true)
                Text(title).font(.headline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .background(color.opacity(0.08))
            .modifier(SiteCardSurface())
            .contentShape(Rectangle())
        }
        .buttonStyle(SiteSpringButtonStyle())
    }
}

private struct SiteAccountSettingsView: View {
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var confirmDeletion = false
    @State private var accountError: String?
    @State private var updatingBiometrics = false
    @State private var updatingStarterStats = false
    @State private var deletingAccount = false
    @State private var deletionResult: SiteAccountDeletionResult?

    var body: some View {
        Form {
            Section {
                Text(auth.needsAccountName ? "Signed in" : "Signed in as \(auth.accountDisplayName)")
                if auth.isAdmin { Text("Admin").foregroundStyle(.orange) }
            }
            if auth.biometricsAvailable || auth.biometricEnabled {
                Section {
                    Toggle("Sign in with \(auth.biometricName)", isOn: Binding(
                        get: { auth.biometricEnabled },
                        set: { enabled in
                            updatingBiometrics = true
                            accountError = nil
                            Task {
                                defer { updatingBiometrics = false }
                                do { try await auth.setBiometricSignIn(enabled: enabled) }
                                catch { accountError = error.localizedDescription }
                            }
                        }
                    )).disabled(updatingBiometrics)
                } footer: {
                    Text("Use \(auth.biometricName) to sign in automatically when you reopen Stats. It also works after logging out. Turn this off before logging out to remove the saved sign-in.")
                }
            }
            if auth.isPrivate {
                Section {
                    Toggle("Show KT Stats", isOn: Binding(
                        get: { auth.showStarterStats },
                        set: { visible in
                            Task {
                                updatingStarterStats = true
                                accountError = nil
                                do { try await auth.setStarterStats(visible: visible) }
                                catch { accountError = error.localizedDescription }
                                updatingStarterStats = false
                            }
                        }
                    )).disabled(updatingStarterStats)
                }
            }
            Section {
                Button("Log out") { Task { await auth.logout() } }
                if auth.isPrivate {
                    Button("Delete account", role: .destructive) { confirmDeletion = true }
                        .disabled(deletingAccount)
                    if deletingAccount { ProgressView("Deleting account…") }
                }
                if let accountError { Text(accountError).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Account")
        .confirmationDialog("Permanently delete your account?", isPresented: $confirmDeletion, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                Task {
                    guard !deletingAccount else { return }
                    deletingAccount = true
                    accountError = nil
                    defer { deletingAccount = false }
                    do { deletionResult = try await auth.deleteAccount() }
                    catch { accountError = error.localizedDescription }
                }
            }
        } message: {
            Text("This deletes your personal account, private games, players, uploaded photos, and saved recaps and flyers. Shared links to your content will stop working. Other people's game records are not deleted.")
        }
        .sheet(item: $deletionResult) { result in
            NavigationStack {
                Form {
                    Section {
                        Label("Your account has been deleted", systemImage: "checkmark.circle")
                            .font(.headline)
                        Text("Your Stats account and its data were deleted. You're signed out of that account.")
                    }
                    if result.needsAppleInstructions {
                        Section("Remove the Apple connection") {
                            Text("Apple still lists Stats among the apps using your Apple Account. You can remove that connection in iPhone Settings.")
                            Text("Open Settings → your name → Sign in with Apple. Choose Stats or its developer, then tap Delete and confirm.")
                            Link("Apple's instructions", destination: result.appleHelpURL)
                        }
                    }
                }
                .navigationTitle("Account deleted")
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { deletionResult = nil }
                } }
            }
        }
    }
}

struct SiteAppearanceView: View {
    @ObservedObject private var theme = SiteTheme.shared
    @Environment(\.siteAppearance) private var appearance

    var body: some View {
        List {
            SiteListSection("Appearance") {
                Picker("Mode", selection: $theme.mode) {
                    ForEach(SiteAppearanceMode.allCases) { Text($0.title).tag($0) }
                }
                Picker("Color scheme", selection: $theme.palette) {
                    ForEach(SitePalette.allCases) { Text($0.title).tag($0) }
                }
                Picker("Style", selection: $theme.style) {
                    ForEach(SiteVisualStyle.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Changes apply instantly and are saved on this iPhone.")
            }
            SiteListSection("Preview") {
                VStack(alignment: .leading, spacing: 16) {
                    Label("Your stats, your style", systemImage: "chart.bar.fill")
                        .font(.headline)
                        .foregroundStyle(appearance.accent)
                    Text("Colors update throughout the app. Soft adds rounder cards and controls; Sharp gives them crisp corners.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack {
                        Label("24 games", systemImage: "volleyball.fill")
                        Spacer()
                        Text("View stats").foregroundStyle(appearance.accent)
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .padding(16)
                .modifier(SiteCardSurface())
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Appearance")
        .background(appearance.background)
    }
}

struct SitePlayersView: View {
    @State private var players: [SitePlayer] = []
    @State private var loading = true
    @State private var search = ""
    @State private var error: String?
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var newName = ""

    var body: some View {
        List {
            if loading {
                ProgressView("Loading players…")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
            if auth.isLoggedIn {
                SiteListSection("Add player") {
                    HStack {
                        TextField("Full name", text: $newName)
                        Button("Add") {
                            Task {
                                do {
                                    try await PythonAnywhereClient.shared.addPlayer(fullName: newName)
                                    newName = ""
                                    await load()
                                } catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            SiteLimitedRows(filtered) { p in
                NavigationLink {
                    SiteEditPlayerView(player: p)
                } label: {
                    HStack {
                        SitePlayerAvatar(name: p.name, size: 36, photoUrl: p.photoUrl)
                        VStack(alignment: .leading) {
                            Text(p.name)
                            Text("\(p.games ?? 0) games").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .searchable(text: $search)
        .navigationTitle("Players")
        .task { await load() }
        .refreshable { await load() }
    }

    private var filtered: [SitePlayer] {
        let q = search.lowercased()
        if q.isEmpty { return players }
        return players.filter { $0.name.lowercased().contains(q) }
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        do { players = try await PythonAnywhereClient.shared.players() }
        catch { self.error = error.localizedDescription }
    }
}

struct SiteEditPlayerView: View {
    @Environment(\.backgroundStatus) private var backgroundStatus
    @State private var canonicalName: String
    @State private var name: String
    @State private var nickname: String
    @State private var email: String
    @State private var height: String
    @State private var dob: String
    @State private var traits: [String]
    @State private var newTrait = ""
    @State private var error: String?
    @State private var banner: String?
    @State private var saving = false
    @State private var traitsBusy = false
    @State private var photoBusy = false
    @State private var loadingPhoto = false
    @State private var pendingFacePhoto: SiteFacePhoto?
    @State private var photoUrl: String?
    @State private var photoRevision = UUID()
    @State private var picker: PhotosPickerItem?
    @State private var characterPicker: PhotosPickerItem?
    @State private var aiImageUrl: String?
    @State private var aiBusy = false
    @State private var aiVersions: [PlayerAIImageVersion] = []
    @ObservedObject private var auth = SiteAuthManager.shared

    init(player: SitePlayer) {
        _canonicalName = State(initialValue: player.name)
        _name = State(initialValue: player.name)
        _nickname = State(initialValue: player.nickname ?? "")
        _email = State(initialValue: player.email ?? "")
        _height = State(initialValue: player.height ?? "")
        _dob = State(initialValue: player.dateOfBirth ?? "")
        _traits = State(initialValue: player.aiImageTraits ?? [])
        _photoUrl = State(initialValue: player.photoUrl)
        _aiImageUrl = State(initialValue: player.aiImageUrl)
    }

    init(name: String) {
        _canonicalName = State(initialValue: name)
        _name = State(initialValue: name)
        _nickname = State(initialValue: "")
        _email = State(initialValue: "")
        _height = State(initialValue: "")
        _dob = State(initialValue: "")
        _traits = State(initialValue: [])
        _aiImageUrl = State(initialValue: nil)
    }

    var body: some View {
        Form {
            if let error { Text(error).foregroundStyle(.red) }
            if let banner { SiteAddBanner(text: banner, isError: false) }
            if auth.isLoggedIn {
                Section { SiteAIConsentControl() }
            }
            HStack {
                Spacer()
                SitePlayerAvatar(name: canonicalName, size: 96, photoUrl: photoUrl)
                    .id(photoRevision)
                Spacer()
            }
            .listRowBackground(Color.clear)

            if auth.isLoggedIn {
                PhotosPicker(selection: $picker, matching: .images) {
                    HStack {
                        if photoBusy || loadingPhoto { ProgressView() }
                        Text(loadingPhoto ? "Opening photo…" : (photoBusy ? "Uploading face photo…" : "Upload face photo"))
                    }
                }
                .disabled(photoBusy || loadingPhoto || saving)
                SiteListSection("AI character") {
                    if let url = SitePublicLink.absolute(aiImageUrl) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let img):
                                img.resizable().scaledToFit()
                            default:
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Color.gray.opacity(0.2))
                                    .overlay { if aiBusy { ProgressView() } }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else {
                        Text(aiBusy ? "Working in the background…" : "No AI character yet")
                            .foregroundStyle(.secondary)
                    }
                    Button(aiImageUrl == nil ? "Create AI character" : "Remake AI character") {
                        Task { await generateAICharacter() }
                    }
                    .disabled(aiBusy)
                    PhotosPicker("Upload AI character", selection: $characterPicker, matching: .images)
                        .disabled(aiBusy)
                    if auth.isAdmin, aiImageUrl != nil {
                        Button("Stop using character", role: .destructive) {
                            Task { await unpublishAICharacter() }
                        }
                        .disabled(aiBusy)
                    }
                    Text("A full-body person with this face and every signature look, including props (a motorhome look means a motorhome in the picture). Recaps and flyers add the sport. Generate one, or upload your own picture. Takes about a minute to generate — you can leave after you tap Create. Replacing a picture keeps the previous one so Kyle can switch it back. Recaps need a saved AI character or face photo to show this player and their pets.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                SitePetCharactersView(playerName: canonicalName)
                    .id(canonicalName)
                if auth.isAdmin, !aiVersions.isEmpty {
                    SiteListSection("Previous pictures") {
                        SiteLimitedRows(aiVersions) { version in
                            HStack(alignment: .top, spacing: 12) {
                                if let url = SitePublicLink.absolute(version.url) {
                                    AsyncImage(url: url) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFit()
                                        } else {
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(Color.gray.opacity(0.2))
                                        }
                                    }
                                    .frame(width: 72, height: 96)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    if version.isCurrent {
                                        Text("In use")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Button("Use this picture") {
                                            Task { await restoreAICharacter(version.path) }
                                        }
                                        .disabled(aiBusy)
                                    }
                                    Button("Delete", role: .destructive) {
                                        Task { await deleteAICharacterVersion(version.path) }
                                    }
                                    .disabled(aiBusy)
                                }
                                Spacer()
                            }
                        }
                    } footer: {
                        Text("Other people can replace a character picture, but only you can delete one or switch back.")
                    }
                }
                SiteListSection("Signature look") {
                    if traits.isEmpty {
                        Text("No signature-look phrases yet")
                            .foregroundStyle(.secondary)
                    }
                    SiteLimitedRows(Array(traits.enumerated()), id: \.offset) { index, phrase in
                        HStack(alignment: .top) {
                            Text(phrase)
                            Spacer()
                            Button {
                                Task { await removeTrait(at: index) }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .disabled(traitsBusy)
                            .accessibilityLabel("Delete phrase")
                        }
                    }
                    HStack {
                        TextField("e.g. always wears an oversized bucket hat", text: $newTrait)
                            .onSubmit { Task { await addTrait() } }
                        Button("Add") { Task { await addTrait() } }
                            .disabled(traitsBusy || newTrait.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Text("Separate details for the AI to exaggerate in recaps and flyers.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                SiteListSection("Profile") {
                    TextField("Name", text: $name)
                    TextField("Nickname", text: $nickname)
                    TextField("Email", text: $email)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                    TextField("Height", text: $height)
                    TextField("Date of birth", text: $dob)
                    Button("Save") { Task { await save() } }
                        .disabled(saving || photoBusy || loadingPhoto || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                if let url = SitePublicLink.absolute(aiImageUrl) {
                    SiteListSection("AI character") {
                        AsyncImage(url: url) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFit()
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                if !traits.isEmpty {
                    SiteListSection("Signature look") {
                        SiteLimitedRows(Array(traits.enumerated()), id: \.offset) { _, phrase in
                            Text(phrase)
                        }
                    }
                }
                profileRow("Name", canonicalName)
                profileRow("Nickname", nickname)
                profileRow("Email", email)
                profileRow("Height", height)
                profileRow("Date of birth", dob)
            }

            NavigationLink("Doubles stats") {
                SitePlayerDetailView(name: canonicalName, year: String(Calendar.current.component(.year, from: Date())), section: .doubles)
            }
        }
        .navigationTitle(canonicalName)
        .task { await refreshFromServer() }
        .refreshable { await refreshFromServer() }
        .onChange(of: picker) { _, item in
            guard let item else { return }
            Task { await prepareFacePhoto(item) }
        }
        .onChange(of: characterPicker) { _, item in
            guard let item else { return }
            Task { await uploadCharacterPhoto(item) }
        }
        .fullScreenCover(item: $pendingFacePhoto) { photo in
            SitePhotoCropView(image: photo.image) { data in
                try await uploadFacePhoto(data, playerName: photo.playerName)
            }
        }
    }

    @MainActor
    private func prepareFacePhoto(_ item: PhotosPickerItem) async {
        guard auth.isLoggedIn, !loadingPhoto, !photoBusy else { return }
        loadingPhoto = true
        let playerName = canonicalName
        error = nil
        banner = nil
        defer {
            picker = nil
            loadingPhoto = false
        }
        do {
            guard let original = try await item.loadTransferable(type: Data.self) else {
                throw SitePhotoUpload.Failure.unreadable
            }
            let image = try await Task.detached(priority: .userInitiated) {
                try SitePhotoUpload.preview(from: original)
            }.value
            pendingFacePhoto = SiteFacePhoto(playerName: playerName, image: image)
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    private func uploadFacePhoto(_ data: Data, playerName: String) async throws {
        photoBusy = true
        defer { photoBusy = false }
        photoUrl = try await PythonAnywhereClient.shared.uploadPlayerPhoto(
            name: playerName, imageData: data, filename: "photo.jpg"
        )
        photoRevision = UUID()
        banner = "Face photo updated"
    }

    @MainActor
    private func uploadCharacterPhoto(_ item: PhotosPickerItem) async {
        guard auth.isLoggedIn, !aiBusy else { return }
        aiBusy = true
        let playerName = canonicalName
        error = nil
        banner = nil
        defer {
            characterPicker = nil
            aiBusy = false
        }
        do {
            guard let original = try await item.loadTransferable(type: Data.self) else {
                throw SitePhotoUpload.Failure.unreadable
            }
            let data = try await Task.detached(priority: .userInitiated) {
                try SitePhotoUpload.jpeg(from: original)
            }.value
            aiImageUrl = try await PythonAnywhereClient.shared.uploadPlayerAIImage(
                name: playerName, imageData: data, filename: "character.jpg"
            )
            banner = "AI character uploaded"
            await refreshAIVersions()
        } catch {
            self.error = error.localizedDescription
        }
    }

    @ViewBuilder
    private func profileRow(_ label: String, _ value: String?) -> some View {
        if let value, !value.trimmingCharacters(in: .whitespaces).isEmpty {
            LabeledContent(label, value: value)
        }
    }

    private func apply(_ player: SitePlayer) {
        canonicalName = player.name
        name = player.name
        nickname = player.nickname ?? ""
        email = player.email ?? ""
        height = player.height ?? ""
        dob = player.dateOfBirth ?? ""
        traits = player.aiImageTraits ?? []
        photoUrl = player.photoUrl
        aiImageUrl = player.aiImageUrl
    }

    private func refreshFromServer() async {
        let name = canonicalName
        let scope = auth.browseCacheScope
        let revision = auth.statsViewRevision
        guard let player = try? await PythonAnywhereClient.shared.player(named: name),
              !Task.isCancelled, canonicalName == name, auth.browseCacheScope == scope,
              auth.statsViewRevision == revision else { return }
        apply(player)
        if !auth.isPrivate { await refreshAIVersions() }
    }

    private func save() async {
        guard auth.isLoggedIn else { return }
        saving = true
        error = nil
        banner = nil
        do {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != canonicalName {
                try await PythonAnywhereClient.shared.renamePlayer(oldName: canonicalName, newName: trimmed)
                canonicalName = trimmed
            }
            try await PythonAnywhereClient.shared.updatePlayerInfo([
                "player_name": canonicalName,
                "nickname": nickname,
                "email": email,
                "height": height,
                "birthday": dob,
            ])
            banner = "Profile saved"
        } catch { self.error = error.localizedDescription }
        saving = false
    }

    private func addTrait() async {
        let phrase = newTrait.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { return }
        await saveTraits(traits + [phrase])
        if error == nil { newTrait = "" }
    }

    private func removeTrait(at index: Int) async {
        guard traits.indices.contains(index) else { return }
        var next = traits
        next.remove(at: index)
        await saveTraits(next)
    }

    private func saveTraits(_ next: [String]) async {
        guard auth.isLoggedIn else { return }
        traitsBusy = true
        error = nil
        do {
            traits = try await PythonAnywhereClient.shared.savePlayerAIImageTraits(name: canonicalName, phrases: next)
        } catch {
            self.error = error.localizedDescription
        }
        traitsBusy = false
    }

    private func generateAICharacter() async {
        guard auth.isLoggedIn else { return }
        aiBusy = true
        error = nil
        banner = nil
        var notice = SiteBackgroundNotice(text: "Creating \(canonicalName)’s AI character…")
        backgroundStatus(notice)
        do {
            let result = try await PythonAnywhereClient.shared.generatePlayerAIImage(name: canonicalName)
            if let url = result.imageUrl, !url.isEmpty {
                aiImageUrl = url
                banner = "AI character saved"
                await refreshAIVersions()
            } else if let jobId = result.jobId {
                banner = "Working in the background. You can leave and check this player again in a minute."
                if let url = await waitForPlayerAIImage(jobId: jobId) {
                    aiImageUrl = url
                    banner = "AI character saved"
                    await refreshAIVersions()
                } else if error == nil {
                    banner = "Still generating. Check this player again in a minute."
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
        aiBusy = false
        notice.text = error ?? banner ?? "Check this player for your AI character."
        notice.isBusy = false
        notice.isError = error != nil
        backgroundStatus(notice)
    }

    private func waitForPlayerAIImage(jobId: Int) async -> String? {
        for i in 0..<90 {
            if i > 0 { try? await Task.sleep(nanoseconds: 4_000_000_000) }
            guard let job = try? await PythonAnywhereClient.shared.aiJob(id: jobId) else { continue }
            let status = (job["status"] as? String ?? "").lowercased()
            if status == "failed" || status == "error" {
                error = (job["error"] as? String) ?? "AI character failed"
                return nil
            }
            if status == "completed" || status == "complete" {
                if let url = job["ai_image_url"] as? String, !url.isEmpty { return url }
                if let url = job["result_summary"] as? String,
                   url.contains("/static/") || url.hasPrefix("http") {
                    return url
                }
                return nil
            }
        }
        return nil
    }

    private func refreshAIVersions() async {
        guard auth.isAdmin, auth.isLoggedIn else {
            aiVersions = []
            return
        }
        guard let result = try? await PythonAnywhereClient.shared.playerAIImage(name: canonicalName) else { return }
        aiImageUrl = result.imageUrl
        aiVersions = result.versions
    }

    private func applyAIMutation(_ result: (imageUrl: String?, versions: [PlayerAIImageVersion])) {
        aiImageUrl = result.imageUrl
        aiVersions = result.versions
    }

    private func restoreAICharacter(_ path: String) async {
        guard auth.isAdmin else { return }
        aiBusy = true
        error = nil
        banner = nil
        do {
            applyAIMutation(try await PythonAnywhereClient.shared.restorePlayerAIImage(name: canonicalName, path: path))
            banner = "Switched back to that picture"
        } catch {
            self.error = error.localizedDescription
        }
        aiBusy = false
    }

    private func deleteAICharacterVersion(_ path: String) async {
        guard auth.isAdmin else { return }
        aiBusy = true
        error = nil
        banner = nil
        do {
            applyAIMutation(try await PythonAnywhereClient.shared.deletePlayerAIImageVersion(name: canonicalName, path: path))
            banner = "Deleted that picture"
        } catch {
            self.error = error.localizedDescription
        }
        aiBusy = false
    }

    private func unpublishAICharacter() async {
        guard auth.isAdmin else { return }
        aiBusy = true
        error = nil
        banner = nil
        do {
            applyAIMutation(try await PythonAnywhereClient.shared.removePlayerAIImage(name: canonicalName))
            banner = "Stopped using this character. The picture is still in Previous pictures."
        } catch {
            self.error = error.localizedDescription
        }
        aiBusy = false
    }
}

struct TournamentFinishLog: View {
    @State private var items: [Tournament] = []
    @State private var name = ""
    @State private var place = ""
    @State private var team = ""
    @State private var location = ""
    @State private var dateStr = ""
    @State private var error: String?
    @ObservedObject private var auth = SiteAuthManager.shared

    var body: some View {
        List {
            if auth.isLoggedIn {
                SiteListSection("Add") {
                    TextField("Tournament name", text: $name)
                    TextField("Place (1st, 2nd…)", text: $place)
                    TextField("Team", text: $team)
                    TextField("Location", text: $location)
                    TextField("Date YYYY-MM-DD", text: $dateStr)
                    Button("Save") { Task { await add() } }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            SiteLimitedRows(items) { t in
                VStack(alignment: .leading) {
                    Text(t.tournamentName ?? "").font(.headline)
                    Text("\(t.tournamentDate ?? "") · \(t.place ?? "") · \(t.team ?? "")")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(t.location ?? "").font(.caption)
                }
            }
        }
        .navigationTitle("Past finishes")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do { items = try await PythonAnywhereClient.shared.tournaments() }
        catch { self.error = error.localizedDescription }
    }

    private func add() async {
        do {
            try await PythonAnywhereClient.shared.addTournament([
                "tournament_name": name, "place": place, "team": team,
                "location": location, "tournament_date": dateStr,
            ])
            name = ""; place = ""; team = ""; location = ""; dateStr = ""
            await load()
        } catch { self.error = error.localizedDescription }
    }
}

struct SiteVolleyballView: View {
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var payload: OtherStatsPayload?
    @State private var year = String(Calendar.current.component(.year, from: Date()))

    var body: some View {
        ScrollView {
            SiteStatsFilterSummary(scope: .init(section: "volleyball", year: year))
            if let p = payload {
                SiteLimitedRows(p.gameCards) { card in
                    RankingTable(title: card.gameName, rows: card.stats, showRating: false, year: year, section: .other)
                }
            } else {
                Text("Pull down to reload.")
                    .foregroundStyle(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Volleyball")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SiteCopyLinkButton(url: SitePublicLink.volleyball(year: year))
            }
        }
        .task(id: auth.browseCacheScope) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        let scope = auth.browseCacheScope
        payload = nil
        let result = try? await PythonAnywhereClient.shared.volleyballStats(year: year)
        guard !Task.isCancelled, auth.browseCacheScope == scope else { return }
        payload = result
    }
}

struct AISummaryPick: Identifiable, Hashable {
    var id: String
    var dateRaw: String?
    var subtitle: String?
    var winners: String
    var losers: String
    var winnerScore: Int?
    var loserScore: Int?

    var dayKey: String {
        if let date = DoublesGame.parseDate(dateRaw) {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: date)
        }
        return String((dateRaw ?? "").prefix(10))
    }
}

struct SiteAISummaryView: View {
    @State private var gameType = "doubles"
    @State private var query = ""
    @State private var games: [AISummaryPick] = []
    @State private var recentGames: [AISummaryPick] = []
    @State private var selectAllIDs: Set<String> = []
    @State private var selected: Set<String> = []
    @State private var banner: String?
    @State private var bannerIsError = false
    @State private var loading = false
    @State private var searchTask: Task<Void, Never>?
    @State private var showRoster = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Type", selection: $gameType) {
                Text("Doubles").tag("doubles")
                Text("Vollis").tag("vollis")
                Text("Other").tag("other")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, 8)

            TextField("Search players or games", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
                .padding(.top, 10)
                .onSubmit { Task { await runSearch(query) } }

            HStack {
                Button("Select all") { selectAllRecent() }
                    .disabled(loading)
                Button("Clear") { selected.removeAll() }
                Spacer()
                Text("\(selected.count) selected")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .padding(.horizontal)
            .padding(.vertical, 8)

            if let banner {
                SiteAddBanner(text: banner, isError: bannerIsError)
                    .padding(.horizontal)
            }

            if loading {
                ProgressView().padding()
            }

            List(games) { game in
                Button { toggle(game.id) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: selected.contains(game.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected.contains(game.id) ? SiteAddAccent.orange : .secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                if let date = DoublesGame.parseDate(game.dateRaw) {
                                    Text(date, style: .date)
                                } else if let raw = game.dateRaw, !raw.isEmpty {
                                    Text(raw)
                                }
                                if let subtitle = game.subtitle, !subtitle.isEmpty {
                                    Text("· \(subtitle)")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            HStack {
                                Text(game.winners).foregroundStyle(.green)
                                Spacer()
                                if let s = game.winnerScore { Text("\(s)").foregroundStyle(.green) }
                            }
                            HStack {
                                Text(game.losers).foregroundStyle(.red)
                                Spacer()
                                if let s = game.loserScore { Text("\(s)").foregroundStyle(.red) }
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .refreshable { await reloadGames() }

            SiteAddActionButton(
                title: "Continue",
                filled: true,
                disabled: selected.isEmpty
            ) {
                showRoster = true
            }
            .padding(.horizontal)
            .padding(.top)
            Text("Next: review player photos, signature looks, and AI characters.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.bottom)
        }
        .navigationTitle("AI Summary")
        .navigationDestination(isPresented: $showRoster) {
            SiteAIRosterView(kind: .recap(gameType: gameType, gameIds: Array(selected)))
        }
        .task(id: gameType) {
            query = ""
            await loadRecent(resetSelection: true)
        }
        .onChange(of: query) { _, q in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                await runSearch(q)
            }
        }
    }

    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func selectAllRecent() {
        searchTask?.cancel()
        query = ""
        games = recentGames
        selected = selectAllIDs
    }

    private func reloadGames() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            await loadRecent(resetSelection: false)
        } else {
            await runSearch(q)
        }
    }

    private func loadRecent(resetSelection: Bool = true) async {
        loading = true
        if resetSelection {
            banner = nil
            selected = []
        }
        let requestedType = gameType
        do {
            let result = try await PythonAnywhereClient.shared.recentAIGames(gameType: requestedType)
            guard !Task.isCancelled, requestedType == gameType else { return }
            games = result.games.compactMap(Self.pick(fromSearch:))
            recentGames = games
            selectAllIDs = result.selectAllIDs
            if resetSelection {
                selected = selectAllIDs
            } else {
                let ids = Set(games.map(\.id))
                selected = selected.intersection(ids)
            }
        } catch {
            banner = error.localizedDescription
            bannerIsError = true
            games = []
            recentGames = []
            selectAllIDs = []
            selected = []
        }
        loading = false
    }

    private func runSearch(_ raw: String) async {
        let q = raw.trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            await loadRecent()
            return
        }
        loading = true
        let requestedType = gameType
        let rows = (try? await PythonAnywhereClient.shared.searchAIGames(q: q, gameType: requestedType)) ?? []
        guard !Task.isCancelled, requestedType == gameType, q == query.trimmingCharacters(in: .whitespaces) else { return }
        games = rows.compactMap(Self.pick(fromSearch:))
        selected = []
        loading = false
    }

    private static func pick(fromSearch row: [String: Any]) -> AISummaryPick? {
        let id = row["id"] as? Int ?? Int("\(row["id"] ?? "")")
        guard let id else { return nil }
        return AISummaryPick(
            id: String(id),
            dateRaw: row["date"] as? String,
            subtitle: row["game_name"] as? String,
            winners: names(row["winners"] ?? row["winner_names"]),
            losers: names(row["losers"] ?? row["loser_names"]),
            winnerScore: intValue(row["winner_score"]),
            loserScore: intValue(row["loser_score"])
        )
    }

    private static func names(_ raw: Any?) -> String {
        if let s = raw as? String { return s }
        if let a = raw as? [String] { return a.filter { !$0.isEmpty }.joined(separator: ", ") }
        if let a = raw as? [[String: Any]] {
            return a.compactMap { $0["name"] as? String }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return ""
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let d = raw as? Double { return Int(d) }
        if let s = raw as? String { return Int(s) }
        return nil
    }
}

struct SiteFlyerDraft: Hashable {
    var players: [String]
    var gameType: String
    var gameName: String
    var eventDate: String
    var eventTime: String
    var location: String
    var imageDetails: String
    var seasonID: String = ""
    var seasonName: String = ""
}

struct SiteAIRosterView: View {
    @Environment(\.backgroundStatus) private var backgroundStatus
    enum Kind: Hashable {
        case recap(gameType: String, gameIds: [String])
        case flyer(SiteFlyerDraft)
    }

    var kind: Kind
    @State private var players: [SitePlayer] = []
    @State private var error: String?
    @State private var loading = false
    @State private var showStyle = false
    @State private var editingName: String?
    @State private var creating = false
    @State private var banner: String?
    @State private var bannerIsError = false
    @State private var shareURL: URL?
    @State private var flyerImageURL: URL?
    @State private var flyerDownloadURL: URL?

    var body: some View {
        List {
            if case .flyer = kind { Section { SiteAIConsentControl() } }
            Section {
                Text(rosterSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Review player pictures & signature looks")
                    .font(.headline)
            }
            if let banner {
                SiteAddBanner(text: banner, isError: bannerIsError)
            }
            if case .flyer = kind {
                if let flyerImageURL {
                    Text("Save the picture to Photos, then share it from there. Don’t send a link.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    AsyncImage(url: flyerImageURL) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFit()
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if let flyerDownloadURL {
                    SiteSaveFlyerPictureButton(imageURL: flyerDownloadURL)
                }
            } else if let shareURL {
                SiteRecapActions(title: "Recap", url: shareURL)
            }
            if let error {
                Text(error).foregroundStyle(.red)
            }
            if loading && players.isEmpty {
                ProgressView()
            }
            if players.isEmpty, error == nil, !loading {
                Text(emptyRosterText)
                    .foregroundStyle(.secondary)
            }
            SiteLimitedRows(players) { player in
                Button {
                    editingName = player.name
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        SitePlayerAvatar(name: player.name, size: 52, photoUrl: player.photoUrl)
                        if let url = SitePublicLink.absolute(player.aiImageUrl) {
                            AsyncImage(url: url) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.gray.opacity(0.2))
                                }
                            }
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(player.name).font(.headline)
                            Text("Edit profile & pets")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                Image(systemName: ready(player) ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                Text(readyText(for: player))
                            }
                            .font(.caption)
                            .foregroundStyle(ready(player) ? .green : .orange)
                            if let traits = player.aiImageTraits, !traits.isEmpty {
                                Text(traits.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            } else {
                                Text("No signature look yet")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle("Player looks")
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Text(rosterHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                switch kind {
                case .recap:
                    SiteAddActionButton(title: "Continue to style", filled: true) {
                        showStyle = true
                    }
                case .flyer:
                    SiteAddActionButton(
                        title: creating ? "Creating flyer…" : "Create flyer",
                        filled: true,
                        disabled: creating || players.isEmpty
                    ) {
                        Task { await createFlyer() }
                    }
                }
            }
            .padding()
            .background(.bar)
        }
        .navigationDestination(item: $editingName) { name in
            SiteEditPlayerView(name: name)
        }
        .navigationDestination(isPresented: $showStyle) {
            if case let .recap(gameType, gameIds) = kind {
                SiteAIStyleView(gameType: gameType, gameIds: gameIds)
            }
        }
        .refreshable { await load() }
        .onAppear { Task { await load() } }
        .onChange(of: editingName) { _, name in
            if name == nil { Task { await load() } }
        }
    }

    private var rosterSummary: String {
        switch kind {
        case let .recap(_, gameIds):
            let games = gameIds.count
            let people = players.count
            return "\(games) game\(games == 1 ? "" : "s") selected · \(people) player\(people == 1 ? "" : "s")"
        case let .flyer(draft):
            let people = players.count
            let season = draft.seasonName.isEmpty ? "" : " · \(draft.seasonName) stats"
            return "\(people) player\(people == 1 ? "" : "s") selected" + season
        }
    }

    private var rosterHint: String {
        switch kind {
        case .recap:
            return "Tap a player to edit their face photo, signature look, AI character or pets. A player needs a face photo or AI character to appear. Their linked pets join them automatically."
        case .flyer:
            return "Tap a player to edit their face photo, signature look, and AI character. Flyers use a saved AI character when one exists; otherwise they need a face photo. When it’s ready, save the picture to Photos."
        }
    }

    private var emptyRosterText: String {
        switch kind {
        case .recap: return "No players found for the selected games."
        case .flyer: return "No players selected."
        }
    }

    private func ready(_ player: SitePlayer) -> Bool {
        switch kind {
        case .recap: return !(player.aiImageUrl ?? "").isEmpty || !(player.photoUrl ?? "").isEmpty
        case .flyer: return player.isReadyForIllustration
        }
    }

    private func readyText(for player: SitePlayer) -> String {
        guard ready(player) else { return "Needs face photo or AI character" }
        switch kind {
        case .recap: return "Ready for illustration"
        case .flyer: return "Ready for flyer"
        }
    }

    private func load() async {
        loading = true
        do {
            switch kind {
            case let .recap(gameType, gameIds):
                players = try await PythonAnywhereClient.shared.aiRoster(gameType: gameType, gameIds: gameIds)
            case let .flyer(draft):
                players = try await PythonAnywhereClient.shared.aiRoster(players: draft.players)
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func createFlyer() async {
        guard case let .flyer(draft) = kind else { return }
        creating = true
        banner = nil
        shareURL = nil
        flyerImageURL = nil
        flyerDownloadURL = nil
        bannerIsError = false
        var notice = SiteBackgroundNotice(text: "Creating your flyer in the background…")
        backgroundStatus(notice)
        do {
            let id = try await PythonAnywhereClient.shared.createFlyer([
                "players": draft.players,
                "game_type": draft.gameType,
                "game_name": draft.gameName,
                "event_date": draft.eventDate,
                "event_time": draft.eventTime,
                "location": draft.location,
                "image_details": draft.imageDetails,
                "season_id": draft.seasonID,
            ])
            banner = "Working in the background. You can leave and check Flyers in about 5 minutes."
            let result = await siteWaitForAIShare(jobId: id, recap: false)
            if result.imageURL != nil || result.downloadURL != nil || result.pageURL != nil {
                shareURL = result.pageURL
                flyerImageURL = result.imageURL
                flyerDownloadURL = result.downloadURL ?? result.imageURL
                banner = "Flyer ready. Save it to Photos, then share that picture — don’t send a link."
            } else if let err = result.error {
                banner = err
                bannerIsError = true
            } else {
                banner = "Still working in the background. Check Flyers in a few minutes."
            }
        } catch {
            banner = error.localizedDescription
            bannerIsError = true
        }
        creating = false
        notice.text = bannerIsError ? (banner ?? "Could not create flyer.") :
            (flyerImageURL != nil || flyerDownloadURL != nil || shareURL != nil ?
                "Your flyer is ready. Open More → Flyers to save it." :
                "Still generating. Check Flyers in a few minutes.")
        notice.isBusy = false
        notice.isError = bannerIsError
        backgroundStatus(notice)
    }
}

struct SiteAIStyleView: View {
    @Environment(\.aiSummaryQueued) private var aiSummaryQueued
    var gameType: String
    var gameIds: [String]
    @State private var customPrompt = ""
    @State private var generating = false
    @State private var banner: String?
    @State private var bannerIsError = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SiteAIConsentControl()
                Divider()
                if let banner {
                    SiteAddBanner(text: banner, isError: bannerIsError)
                }

                Text("Recap and picture prompt (optional)")
                    .font(.headline)
                SiteParagraphField(placeholder: "Tell us how the games went and what stood out—close calls, funny moments, or big wins. For the picture, describe where you played, what people looked like, and the surroundings.", text: $customPrompt)
                Text("Describe the recap and picture you want. Leave blank for a funny recap and a group picture if you choose one. Picture details apply only to the illustration.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                SitePetPromptButton(prompt: $customPrompt)

                Text("Illustration")
                    .font(.headline)
                    .padding(.top, 8)
                Text("The illustration uses each player’s saved AI character or face photo and includes their linked pets automatically. Choose Text only to skip the picture.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    SiteAddActionButton(
                        title: generating ? "Writing…" : "Text only",
                        filled: false,
                        disabled: generating
                    ) {
                        Task { await generate(imageMode: "none") }
                    }
                }
                HStack(spacing: 10) {
                    SiteAddActionButton(
                        title: generating ? "Creating recap…" : "With illustration",
                        filled: true,
                        disabled: generating
                    ) {
                        Task { await generate(imageMode: "image") }
                    }

                }
                Text("Illustrations can take several minutes — you can leave after you tap generate and check Recaps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .padding(.bottom, 24)
        }
        .navigationTitle("AI recap")
        .scrollDismissesKeyboard(.interactively)
    }

    private func generate(imageMode: String) async {
        generating = true
        banner = nil
        bannerIsError = false
        do {
            let jobId = try await PythonAnywhereClient.shared.generateAISummary(
                gameType: gameType,
                gameIds: gameIds,
                customPrompt: customPrompt,
                imageMode: imageMode
            )
            aiSummaryQueued(jobId)
        } catch {
            banner = error.localizedDescription
            bannerIsError = true
        }
        generating = false
    }
}

struct SiteAIShareResult {
    var pageURL: URL?
    var imageURL: URL?
    var downloadURL: URL?
    var error: String?
}

func siteWaitForAIShare(jobId: Int, recap: Bool) async -> SiteAIShareResult {
    for i in 0..<90 {
        if Task.isCancelled { return SiteAIShareResult() }
        if i > 0 {
            do { try await Task.sleep(nanoseconds: 4_000_000_000) }
            catch { return SiteAIShareResult() }
        }
        guard let job = try? await PythonAnywhereClient.shared.aiJob(id: jobId) else { continue }
        let status = (job["status"] as? String ?? "").lowercased()
        if status == "failed" || status == "error" {
            return SiteAIShareResult(error: (job["error"] as? String) ?? (recap ? "Recap failed" : "Flyer failed"))
        }
        if let share = job["share_id"] as? String, !share.isEmpty {
            if recap {
                return SiteAIShareResult(pageURL: SitePublicLink.recap(share))
            }
            return SiteAIShareResult(
                pageURL: SitePublicLink.flyer(share),
                imageURL: SitePublicLink.absolute(job["flyer_image_url"] as? String),
                downloadURL: SitePublicLink.absolute(job["download_url"] as? String)
                    ?? SitePublicLink.flyerDownload(share)
            )
        }
        if status == "completed" || status == "done" {
            return SiteAIShareResult()
        }
    }
    return SiteAIShareResult()
}

struct SiteRecapSubscriptionView: View {
    @Environment(\.siteAppearance) private var appearance
    @State private var email = ""
    @State private var submitting = false
    @State private var confirmation: String?
    @State private var error: String?
    @FocusState private var emailFocused: Bool

    var body: some View {
        List {
            if let confirmation {
                SiteListSection("You're subscribed") {
                    Label(confirmation, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(appearance.accent)
                    Text(email).textSelection(.enabled)
                    Button("Subscribe another email") {
                        email = ""
                        self.confirmation = nil
                        emailFocused = true
                    }
                }
            } else {
                SiteListSection("Get recaps by email") {
                    Text("Subscribe to AI recap emails from across the site. No account needed.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Email address").font(.subheadline.weight(.semibold))
                        TextField("you@example.com", text: $email)
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($emailFocused)
                            .submitLabel(.done)
                            .onSubmit { Task { await subscribe() } }
                            .accessibilityLabel("Email address")
                            .disabled(submitting)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    }
                    Button {
                        Task { await subscribe() }
                    } label: {
                        HStack {
                            if submitting { ProgressView() }
                            Text(submitting ? "Subscribing…" : "Subscribe")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(submitting || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("You can unsubscribe from any recap email.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(appearance.background)
        .tint(appearance.accent)
        .navigationTitle("Recap emails")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: email) { _, _ in error = nil }
    }

    @MainActor
    private func subscribe() async {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !submitting, confirmation == nil, !address.isEmpty else { return }
        submitting = true
        error = nil
        emailFocused = false
        defer { submitting = false }
        do {
            confirmation = try await PythonAnywhereClient.shared.subscribeToRecapEmails(email: address)
            email = address
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SiteRecapsView: View {
    var firstPage = 1
    @Environment(\.siteAppearance) private var appearance
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var items: [RecapItem] = []
    @State private var loadID = UUID()
    @State private var displayedScope: String?
    @State private var error: String?
    @State private var loading = false
    @State private var loaded = false
    @State private var page = 0
    @State private var total = 0

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 18) {
                HStack {
                    Text("The stories behind the games")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                if let error {
                    VStack(spacing: 10) {
                        Text(error).font(.subheadline).foregroundStyle(.secondary)
                        Button("Try again") { Task { await load(reset: page == 0) } }
                            .disabled(loading)
                    }
                    .padding()
                }
                if items.isEmpty, loaded, !loading, error == nil {
                    ContentUnavailableView("No recaps yet", systemImage: "text.book.closed",
                                           description: Text("New game stories will appear here."))
                }
                ForEach(items) { recap in
                    if let url = recap.publicURL {
                        NavigationLink {
                            SiteRecapPageView.aiRecap(url: url, contentAuthor: recap.username,
                                                      onChanged: { Task { await load() } })
                        } label: {
                            recapCard(recap)
                        }
                        .buttonStyle(.plain)
                    } else {
                        recapCard(recap)
                    }
                    if let id = recap.shareId {
                        SiteContentSafetyControls(kind: "recap", shareId: id, username: recap.username,
                            onBlocked: { items.removeAll { $0.username == recap.username }; Task { await load() } })
                            .buttonStyle(.bordered)
                    }
                    if auth.isLoggedIn && (auth.isAdmin || recap.username?.lowercased() == auth.username?.lowercased()) {
                        if let id = recap.shareId {
                            SiteAIItemControls(kind: "recap", shareId: id,
                                onChanged: { Task { await load() } },
                                onDeleted: { items.removeAll { $0.shareId == id }; total = max(0, total - 1) })
                        }
                        Button {
                            Task { await pin(recap) }
                        } label: {
                            Label(recap.pinned == true ? "Unpin favorite" : "Pin favorite", systemImage: recap.pinned == true ? "pin.fill" : "pin")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                if loading {
                    ProgressView("Loading recaps…").padding()
                } else if items.count < total, error == nil {
                    Button("Load older recaps") { Task { await load(reset: false) } }
                        .buttonStyle(.bordered)
                        .padding(.bottom)
                }
                NavigationLink {
                    SiteRecapSubscriptionView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "envelope")
                            .foregroundStyle(appearance.accent)
                        Text("Get recaps by email")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .padding(16)
                    .background(appearance.panel, in: RoundedRectangle(cornerRadius: appearance.style.radius(14)))
                }
                .buttonStyle(.plain)
                if auth.isLoggedIn {
                    DisclosureGroup("Keeping your recaps") {
                        Text("Older recaps are removed automatically after new ones are created. Pin favorites to protect them and their shared links.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: 680)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(appearance.background)
        .navigationTitle("AI Recaps")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if auth.isLoggedIn {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        SiteAISummaryView()
                    } label: {
                        Label("Create recap", systemImage: "plus")
                    }
                    .accessibilityLabel("Create recap")
                }
            }
        }
        .task(id: "\(auth.browseCacheScope)-\(auth.sessionReady)-\(auth.isAdmin)-\(auth.statsViewRevision)") { await load(force: false) }
        .refreshable { await load() }
    }

    private func recapCard(_ recap: RecapItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let imageURL = SitePublicLink.absolute(recap.thumbnailUrl ?? recap.heroImageUrl) {
                AsyncImage(url: imageURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Rectangle()
                            .fill(appearance.accent.opacity(0.08))
                            .overlay {
                                Image(systemName: "photo")
                                    .font(.largeTitle)
                                    .foregroundStyle(appearance.accent.opacity(0.5))
                            }
                    }
                }
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .clipped()
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(recap.gameType?.capitalized ?? "Game recap", systemImage: "sparkles")
                        .foregroundStyle(appearance.accent)
                    Spacer()
                    if let created = recap.createdAt, !created.isEmpty {
                        Text(AdminTime.relative(created)).foregroundStyle(.secondary)
                    }
                }
                .font(.caption.weight(.medium))
                Text(recap.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    if let author = recap.username, !author.isEmpty {
                        Text(author).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("Read recap")
                    Image(systemName: "arrow.right")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(appearance.accent)
            }
            .padding(18)
        }
        .background(appearance.panel)
        .clipShape(RoundedRectangle(cornerRadius: appearance.style.radius(18)))
        .overlay {
            RoundedRectangle(cornerRadius: appearance.style.radius(18))
                .strokeBorder(appearance.accent.opacity(0.10), lineWidth: 1)
        }
        .contentShape(Rectangle())
    }

    @MainActor
    private func pin(_ recap: RecapItem) async {
        guard let id = recap.shareId else { return }
        do {
            try await PythonAnywhereClient.shared.setAIFavorite(kind: "recap", shareId: id, pinned: recap.pinned != true)
            if let index = items.firstIndex(where: { $0.id == recap.id }) {
                items[index].pinned = recap.pinned != true
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    private func load(reset: Bool = true, force: Bool = true) async {
        let loadStarted = Date()
        defer { SitePerformance.record("recaps-load", since: loadStarted) }
        guard auth.sessionReady, reset || !loading else { return }
        let scope = "\(auth.browseCacheScope)-\(auth.isAdmin)-\(auth.statsViewRevision)-recaps-safety-v1-\(firstPage)"
        let requestID = UUID()
        loadID = requestID
        let cache = SiteBrowseCache.library
        let generation = cache.generation
        if displayedScope != scope { items = []; page = 0; total = 0; loaded = false }
        displayedScope = scope
        if reset, !force {
            let saved = await cache.loadAsync(RecapPage.self, key: scope)
            guard !Task.isCancelled, loadID == requestID, cache.generation == generation else { return }
            if let saved {
                items = saved.value.recaps; page = saved.value.page; total = saved.value.total; loaded = true
                if saved.isFresh() { return }
            }
        }
        loading = true
        defer { if loadID == requestID { loading = false } }
        do {
            let result = try await PythonAnywhereClient.shared.recaps(page: reset ? firstPage : page + 1)
            guard !Task.isCancelled, loadID == requestID, cache.generation == generation else { return }
            if reset {
                items = result.recaps
            } else {
                let existing = Set(items.map(\.id))
                items.append(contentsOf: result.recaps.filter { !existing.contains($0.id) })
            }
            page = result.page
            total = result.recaps.isEmpty ? items.count : max(0, result.total - (firstPage - 1) * 25)
            loaded = true
            error = nil
            await cache.saveAsync(RecapPage(recaps: items, page: page, total: total), key: scope, generation: generation)
        } catch {
            guard !Task.isCancelled, loadID == requestID else { return }
            self.error = error.localizedDescription
        }
    }
}

struct SiteFlyersView: View {
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var items: [FlyerItem] = []
    @State private var loadID = UUID()
    @State private var displayedScope: String?
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Text("Save the picture to Photos, then share it from there.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error {
                Text(error).foregroundStyle(.red)
            }
            if loading { ProgressView("Loading flyers…") }
            if items.isEmpty, loaded, !loading, error == nil {
                Text(auth.isLoggedIn ? "No flyers yet. Tap Create flyer to make one." : "No flyers have been published yet.")
                    .foregroundStyle(.secondary)
            }
            SiteLimitedRows(items) { flyer in
                VStack(alignment: .leading, spacing: 8) {
                    Text(flyer.title ?? "Flyer").font(.headline)
                    if let user = flyer.username, !user.isEmpty {
                        Text(user)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    flyerMeta(flyer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let img = flyer.thumbnailUrl ?? flyer.flyerImageUrl, let u = SitePublicLink.absolute(img) {
                        AsyncImage(url: u) { phase in
                            if case .success(let image) = phase {
                                image.resizable().scaledToFit()
                            } else {
                                ProgressView()
                            }
                        }
                        .frame(maxHeight: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    if let download = downloadURL(for: flyer) {
                        SiteSaveFlyerPictureButton(imageURL: download)
                    }
                    if let id = flyer.shareId {
                        SiteContentSafetyControls(kind: "flyer", shareId: id, username: flyer.username,
                            onBlocked: { items.removeAll { $0.username == flyer.username }; Task { await load() } })
                    }
                    if auth.isLoggedIn && (auth.isAdmin || flyer.username?.lowercased() == auth.username?.lowercased()) {
                        if let id = flyer.shareId {
                            SiteAIItemControls(kind: "flyer", shareId: id,
                                onChanged: { Task { await load() } },
                                onDeleted: { items.removeAll { $0.shareId == id } })
                        }
                    Button {
                        Task { await pin(flyer) }
                    } label: {
                        Label(flyer.pinned == true ? "Unpin favorite" : "Pin favorite", systemImage: flyer.pinned == true ? "pin.fill" : "pin")
                    }
                    .buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, 4)
            }
            if auth.isLoggedIn {
                DisclosureGroup("Keeping your flyers") {
                    Text("Older flyers are removed after new ones are created; pinned favorites and flyers for today or later are protected.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Flyers")
        .toolbar {
            if auth.isLoggedIn {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        SiteFlyerView()
                    } label: {
                        Label("Create flyer", systemImage: "plus")
                    }
                }
            }
        }
        .task(id: "\(auth.browseCacheScope)-\(auth.sessionReady)-\(auth.isAdmin)-\(auth.statsViewRevision)") { await load(force: false) }
        .refreshable { await load() }
    }

    private func flyerMeta(_ flyer: FlyerItem) -> Text {
        var parts: [String] = []
        if let players = flyer.players, !players.isEmpty {
            parts.append(players.joined(separator: ", "))
        }
        let when = [flyer.eventDate, flyer.eventTime].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        if !when.isEmpty { parts.append(when) }
        if let location = flyer.location, !location.isEmpty { parts.append(location) }
        return Text(parts.joined(separator: " · "))
    }

    private func downloadURL(for flyer: FlyerItem) -> URL? {
        if let raw = flyer.downloadUrl, let url = SitePublicLink.absolute(raw) { return url }
        if let id = flyer.shareId { return SitePublicLink.flyerDownload(id) }
        return SitePublicLink.absolute(flyer.flyerImageUrl)
    }

    @MainActor
    private func pin(_ flyer: FlyerItem) async {
        guard let id = flyer.shareId else { return }
        do {
            try await PythonAnywhereClient.shared.setAIFavorite(kind: "flyer", shareId: id, pinned: flyer.pinned != true)
            if let index = items.firstIndex(where: { $0.id == flyer.id }) {
                items[index].pinned = flyer.pinned != true
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    private func load(force: Bool = true) async {
        let loadStarted = Date()
        defer { SitePerformance.record("flyers-load", since: loadStarted) }
        guard auth.sessionReady else { return }
        let scope = "\(auth.browseCacheScope)-\(auth.isAdmin)-\(auth.statsViewRevision)-flyers-public-v2"
        let requestID = UUID()
        loadID = requestID
        let cache = SiteBrowseCache.library
        let generation = cache.generation
        if displayedScope != scope { items = []; loaded = false }
        displayedScope = scope
        loading = true
        defer { if loadID == requestID { loading = false } }
        if !force {
            let saved = await cache.loadAsync([FlyerItem].self, key: scope)
            guard !Task.isCancelled, loadID == requestID, cache.generation == generation else { return }
            if let saved {
                items = saved.value; loaded = true
                if saved.isFresh() { return }
            }
        }
        do {
            let result = try await PythonAnywhereClient.shared.flyers()
            guard !Task.isCancelled, loadID == requestID, cache.generation == generation else { return }
            items = result
            loaded = true
            error = nil
            await cache.saveAsync(items, key: scope, generation: generation)
        } catch {
            guard !Task.isCancelled, loadID == requestID else { return }
            self.error = error.localizedDescription
        }
    }

}

struct SiteFlyerView: View {
    @Environment(\.siteAppearance) private var appearance
    @ObservedObject private var auth = SiteAuthManager.shared

    enum Field: Hashable { case player, location, details }

    @State private var gameType = "doubles"
    @State private var gameName = ""
    @State private var playerQuery = ""
    @State private var selected: [String] = []
    @State private var recent: [String] = []
    @State private var allPlayers: [String] = []
    @State private var location = ""
    @State private var eventDate = Date()
    @State private var eventTime = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var imageDetails = ""
    @State private var banner: String?
    @State private var bannerIsError = false
    @State private var showRoster = false
    @State private var seasonID = ""
    @State private var seasons: [SiteSeason] = []
    @State private var seasonError: String?
    @State private var seasonsLoading = false
    @State private var loadedSeasonAccount: String?
    @State private var seasonLoads = SiteSeasonLoadGate()
    @FocusState private var focused: Field?

    private let timePresets = [16, 17, 18, 19, 20]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let banner {
                    SiteAddBanner(text: banner, isError: bannerIsError)
                }

                Picker("Game", selection: $gameType) {
                    Text("Doubles").tag("doubles")
                    Text("Vollis").tag("vollis")
                    Text("Other").tag("other")
                }
                .pickerStyle(.segmented)

                if gameType == "other" {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Game name")
                            .font(.subheadline.weight(.semibold))
                        TextField("e.g. Spikeball night", text: $gameName)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                seasonPicker

                Text("Who’s playing")
                    .font(.subheadline.weight(.semibold))
                if !selected.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(selected, id: \.self) { name in
                                Button { removePlayer(name) } label: {
                                    HStack(spacing: 6) {
                                        Text(name)
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .font(.subheadline)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(SiteAddAccent.orange.opacity(0.2))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                SiteAddTextRow(label: "Search players", text: $playerQuery, field: .player, focus: $focused, submit: .done, onSubmit: {
                    addTypedPlayer()
                })
                if focused == .player && !playerQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                    SiteAddSuggestionList(names: suggestions) { name in
                        addPlayer(name)
                    }
                }
                if !recentAvailable.isEmpty {
                    Text("Recent")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(recentAvailable, id: \.self) { name in
                                Button { addPlayer(name) } label: {
                                    Text(name)
                                        .font(.subheadline)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Color(.secondarySystemFill))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Date")
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 8) {
                        dateChip("Today", date: Date())
                        dateChip("Tomorrow", date: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
                    }
                    DatePicker("Date", selection: $eventDate, displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .labelsHidden()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemFill)))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Time")
                        .font(.subheadline.weight(.semibold))
                    DatePicker("Time", selection: $eventTime, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .frame(height: 150)
                        .clipped()
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(timePresets, id: \.self) { hour in
                                let selectedPreset = isPresetSelected(hour)
                                Button { setTime(hour: hour) } label: {
                                    Text(timeLabel(hour))
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(selectedPreset ? SiteAddAccent.orange : Color(.secondarySystemFill))
                                        .foregroundStyle(selectedPreset ? appearance.onAccent : Color.primary)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                SiteAddTextRow(label: "Location", text: $location, field: .location, focus: $focused, submit: .next, onSubmit: {
                    focused = .details
                })

                VStack(alignment: .leading, spacing: 8) {
                    Text("AI image details")
                        .font(.subheadline.weight(.semibold))
                    Text("Optional notes for the flyer image, like sunset, backyard, bring a friend…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("The flyer is a picture you save to Photos and share from there. Don’t send a website link.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SiteParagraphField(placeholder: "Image prompt details", text: $imageDetails)
                        .focused($focused, equals: .details)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(focused == .details ? SiteAddAccent.orange : Color.clear, lineWidth: 2)
                    )
                    SitePetPromptButton(prompt: $imageDetails)
                }

                SiteAddActionButton(
                    title: "Continue",
                    filled: true,
                    disabled: selected.isEmpty
                        || (!seasonID.isEmpty && !visibleSeasons.contains(where: { $0.id == seasonID }))
                        || location.trimmingCharacters(in: .whitespaces).isEmpty
                        || (gameType == "other" && gameName.trimmingCharacters(in: .whitespaces).isEmpty)
                ) {
                    showRoster = true
                }
                Text("Next: review player photos, signature looks, and AI characters.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Flyer")
        .navigationDestination(isPresented: $showRoster) {
            SiteAIRosterView(kind: .flyer(flyerDraft))
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = nil }
            }
        }
        .task { await loadPlayers() }
        .task(id: auth.token) { await loadSeasons() }
        .refreshable { await loadPlayers(); await loadSeasons() }
        .onChange(of: gameType) { _, _ in
            Task { await loadRecent() }
        }
    }

    private var visibleSeasons: [SiteSeason] {
        loadedSeasonAccount == auth.token ? seasons : []
    }

    private var seasonPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Season (optional)", selection: $seasonID) {
                Text("No season (default stats)").tag("")
                ForEach(visibleSeasons) { season in
                    Text("\(season.name) · \(season.dates) · \(season.owner ?? "Shared")").tag(season.id)
                }
                if !seasonID.isEmpty && !visibleSeasons.contains(where: { $0.id == seasonID }) {
                    Text("Season unavailable — choose another").tag(seasonID)
                }
            }
            .pickerStyle(.menu)
            Text("Choose a season to show only its stats and ratings. With no season, doubles flyers use year-to-date stats.")
                .font(.caption).foregroundStyle(.secondary)
            if seasonsLoading { ProgressView("Loading seasons…") }
            if let seasonError {
                Text(seasonError).font(.caption).foregroundStyle(.red)
                Button("Retry seasons") { Task { await loadSeasons() } }
            }
        }
    }

    private func loadSeasons() async {
        let token = auth.token
        if loadedSeasonAccount != token {
            seasons = []; seasonID = ""; showRoster = false; loadedSeasonAccount = token
        }
        let ticket = seasonLoads.begin(account: token)
        seasonsLoading = true; seasonError = nil
        defer { if seasonLoads.accepts(ticket, account: auth.token) { seasonsLoading = false } }
        do {
            let result = try await PythonAnywhereClient.shared.seasons()
            guard seasonLoads.accepts(ticket, account: auth.token), !Task.isCancelled else { return }
            seasons = result.seasons
        } catch {
            if seasonLoads.accepts(ticket, account: auth.token), !Task.isCancelled {
                seasonError = error.localizedDescription
            }
        }
    }

    private var suggestions: [String] {
        siteFilterPlayers(allPlayers, query: playerQuery, excluding: selected)
    }

    private var recentAvailable: [String] {
        siteFilterPlayers(recent, query: "", excluding: selected, limit: 16)
    }

    private func dateChip(_ title: String, date: Date) -> some View {
        let same = Calendar.current.isDate(eventDate, inSameDayAs: date)
        return Button { eventDate = date } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(same ? SiteAddAccent.orange : Color(.secondarySystemFill))
                .foregroundStyle(same ? appearance.onAccent : Color.primary)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private func timeLabel(_ hour: Int) -> String {
        hour < 12 ? "\(hour) AM" : hour == 12 ? "12 PM" : "\(hour - 12) PM"
    }

    private func isPresetSelected(_ hour: Int) -> Bool {
        let cal = Calendar.current
        return cal.component(.hour, from: eventTime) == hour
            && cal.component(.minute, from: eventTime) == 0
    }

    private func setTime(hour: Int) {
        eventTime = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: eventTime) ?? eventTime
    }

    private func addPlayer(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !selected.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) else { return }
        selected.append(n)
        playerQuery = ""
        focused = .player
    }

    private func addTypedPlayer() {
        let q = playerQuery.trimmingCharacters(in: .whitespaces)
        if let match = suggestions.first {
            addPlayer(match)
        } else if !q.isEmpty {
            addPlayer(q)
        }
    }

    private func removePlayer(_ name: String) {
        selected.removeAll { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    private func loadPlayers() async {
        if let rows = try? await PythonAnywhereClient.shared.players() {
            allPlayers = rows.sorted { ($0.games ?? 0) > ($1.games ?? 0) }.map(\.name)
        }
        await loadRecent()
        if allPlayers.isEmpty { allPlayers = recent }
    }

    private func loadRecent() async {
        switch gameType {
        case "vollis":
            recent = (try? await PythonAnywhereClient.shared.vollisPlayers()) ?? recent
        default:
            recent = (try? await PythonAnywhereClient.shared.doublesPlayers()) ?? recent
        }
        if allPlayers.isEmpty { allPlayers = recent }
        else {
            let extra = recent.filter { name in
                !allPlayers.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
            }
            allPlayers = extra + allPlayers
        }
    }

    private var flyerDraft: SiteFlyerDraft {
        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "en_US_POSIX")
        dateFmt.dateFormat = "yyyy-MM-dd"
        let timeFmt = DateFormatter()
        timeFmt.locale = Locale(identifier: "en_US_POSIX")
        timeFmt.dateFormat = "h:mm a"
        return SiteFlyerDraft(
            players: selected,
            gameType: gameType,
            gameName: gameType == "other" ? gameName.trimmingCharacters(in: .whitespaces) : "",
            eventDate: dateFmt.string(from: eventDate),
            eventTime: timeFmt.string(from: eventTime),
            location: location.trimmingCharacters(in: .whitespaces),
            imageDetails: imageDetails.trimmingCharacters(in: .whitespacesAndNewlines),
            seasonID: seasonID,
            seasonName: visibleSeasons.first(where: { $0.id == seasonID })?.name ?? ""
        )
    }
}
