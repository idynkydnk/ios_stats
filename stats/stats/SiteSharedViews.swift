import SwiftUI

private struct SharedStatsKey: EnvironmentKey {
    static let defaultValue: SiteSharedStats? = nil
}

extension EnvironmentValues {
    var sharedStats: SiteSharedStats? {
        get { self[SharedStatsKey.self] }
        set { self[SharedStatsKey.self] = newValue }
    }
}

struct SiteSharedStatsHeader: View {
    let selection: SiteSharedStats

    var body: some View {
        Label(selection.caption, systemImage: "link")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 8)
    }
}

struct SiteSharedStatsDestination: View {
    let selection: SiteSharedStats

    private var section: GameSection {
        switch selection.family {
        case .doubles: .doubles
        case .vollis: .vollis
        case .other, .volleyball: .other
        }
    }

    var body: some View {
        switch selection.screen {
        case .player(let name):
            SitePlayerDetailView(name: name, year: selection.year, section: section, format: selection.game)
        case .standings:
            SiteStatsView(selectedOtherGame: .constant(selection.game), section: .constant(section),
                          selectedYear: .constant(selection.year), years: [selection.year], isActive: true)
        case .games:
            SiteGamesView(selectedOtherGame: .constant(selection.game), section: .constant(section),
                          selectedYear: .constant(selection.year), years: [selection.year], isActive: true,
                          canEdit: false, onEditDoubles: { _ in }, onEditVollis: { _ in }, search: selection.search)
        }
    }
}

struct SiteSharedDestination: View {
    let link: SiteSharedLink
    @ObservedObject private var auth = SiteAuthManager.shared

    var body: some View {
        if link.requiresSignIn && !auth.isLoggedIn {
            LoginView()
        } else {
            switch link.destination {
            case .browse(let selection):
                SiteSharedStatsDestination(selection: selection)
            case .season(let id, let shared, let group, let player):
                if let player, !player.isEmpty {
                    SiteSeasonPlayerView(seasonID: id, groupID: group ?? "", name: player, shared: shared)
                } else {
                    SiteSeasonDetailView(id: id, shared: shared, group: group)
                }
            case .recap: SiteRecapPageView.aiRecap(url: link.url)
            case .flyer(let id): SiteSharedFlyerView(shareID: id, url: link.url)
            case .recaps(let page): SiteRecapsView(firstPage: page)
            case .flyers: SiteFlyersView()
            case .seasons: SiteSeasonsView()
            case .review2026: SiteYearInReview(url: link.url)
            case .myReview2026: SiteYearInReview.mine
            case .summary: SiteAISummaryView()
            case .players: SitePlayersView()
            case .tournaments: SiteTournamentsView()
            }
        }
    }
}

struct SiteSharedPublication: Decodable {
    let title: String
    let username: String?
    let imageUrl: String?
    let body: String
}

private struct SiteSharedFlyerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.siteAppearance) private var appearance
    @ObservedObject private var auth = SiteAuthManager.shared
    let shareID: String
    let url: URL
    @State private var publication: SiteSharedPublication?
    @State private var error: String?
    @State private var revision = UUID()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let publication {
                    Text(publication.title).font(.title2.bold())
                    if let imageURL = SitePublicLink.absolute(publication.imageUrl) {
                        AsyncImage(url: imageURL) { phase in
                            switch phase {
                            case .success(let image): image.resizable().scaledToFit()
                            case .failure: Label("Picture unavailable", systemImage: "photo")
                            default: ProgressView().frame(maxWidth: .infinity)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    if !publication.body.isEmpty {
                        Text(publication.body).lineSpacing(4).textSelection(.enabled)
                    }
                    if let download = SitePublicLink.flyerDownload(shareID) {
                        SiteSaveFlyerPictureButton(imageURL: download)
                    }
                } else if let error {
                    Text(error).foregroundStyle(.secondary)
                    Button("Try again") { revision = UUID() }
                } else {
                    ProgressView("Loading…").frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .background(appearance.background)
        .navigationTitle("Flyer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let publication {
                ToolbarItem(placement: .primaryAction) {
                    SiteContentSafetyControls(kind: "flyer", shareId: shareID, username: publication.username,
                                              onBlocked: { dismiss() })
                }
                if auth.isLoggedIn && (auth.isAdmin || auth.username?.lowercased() == publication.username?.lowercased()) {
                    ToolbarItem(placement: .primaryAction) {
                        SiteAIItemControls(kind: "flyer", shareId: shareID,
                                           onChanged: { revision = UUID() }, onDeleted: { dismiss() })
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    SiteCopyLinkButton(url: url, isPublicLink: true)
                }
            }
        }
        .task(id: revision) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        let ticket = revision
        error = nil
        do {
            let result = try await PythonAnywhereClient.shared.publication(kind: "flyer", id: shareID)
            guard !Task.isCancelled, ticket == revision else { return }
            publication = result
        } catch {
            guard !Task.isCancelled, ticket == revision else { return }
            publication = nil
            self.error = error.localizedDescription
        }
    }
}
