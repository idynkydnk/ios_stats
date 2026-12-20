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

struct SiteSharedPublication: Decodable {
    struct Table: Decodable {
        struct Row: Decodable {
            let cells: [String]
            let playerUrl: String?
        }
        let title: String
        let headers: [String]
        let rows: [Row]
    }

    let title: String
    let username: String?
    let imageUrl: String?
    let body: String
    let tables: [Table]
}

struct SiteSharedPublicationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.siteAppearance) private var appearance
    @ObservedObject private var auth = SiteAuthManager.shared
    let kind: String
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
                    if kind == "flyer", let download = SitePublicLink.flyerDownload(shareID) {
                        SiteSaveFlyerPictureButton(imageURL: download)
                    }
                    ForEach(Array(publication.tables.enumerated()), id: \.offset) { _, table in
                        results(table)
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
        .navigationTitle(kind == "flyer" ? "Flyer" : "AI Recap")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let publication {
                ToolbarItem(placement: .primaryAction) {
                    SiteContentSafetyControls(kind: kind, shareId: shareID, username: publication.username,
                                              onBlocked: { dismiss() })
                }
                if auth.isLoggedIn && (auth.isAdmin || auth.username?.lowercased() == publication.username?.lowercased()) {
                    ToolbarItem(placement: .primaryAction) {
                        SiteAIItemControls(kind: kind, shareId: shareID,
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

    private func results(_ table: SiteSharedPublication.Table) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(table.title).font(.headline)
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    GridRow {
                        ForEach(Array(table.headers.enumerated()), id: \.offset) { _, title in
                            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.cells.enumerated()), id: \.offset) { index, text in
                                if index == 1, let raw = row.playerUrl, let url = SitePublicLink.absolute(raw),
                                   let link = SiteSharedLink(url, origin: PythonAnywhereClient.shared.baseURL) {
                                    playerLink(link, text: text)
                                } else {
                                    Text(text).monospacedDigit()
                                }
                            }
                        }
                    }
                }
                .font(.subheadline)
                .padding(.bottom, 6)
            }
        }
        .padding()
        .modifier(SiteCardSurface())
    }

    @ViewBuilder private func playerLink(_ link: SiteSharedLink, text: String) -> some View {
        switch link.destination {
        case .browse(let selection):
            NavigationLink(text) {
                SiteSharedStatsDestination(selection: selection)
                    .environment(\.sharedStats, selection)
            }
        case .season(let id, let shared, let group, let player):
            NavigationLink(text) {
                SiteSeasonPlayerView(seasonID: id, groupID: group ?? "", name: player ?? text, shared: shared)
            }
        default: Text(text)
        }
    }

    private func load() async {
        let ticket = revision
        error = nil
        do {
            let result = try await PythonAnywhereClient.shared.publication(kind: kind, id: shareID)
            guard !Task.isCancelled, ticket == revision else { return }
            publication = result
        } catch {
            guard !Task.isCancelled, ticket == revision else { return }
            publication = nil
            self.error = error.localizedDescription
        }
    }
}
