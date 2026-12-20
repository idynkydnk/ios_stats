import SwiftUI
import UIKit
import Photos

enum SitePublicLink {
    nonisolated static let host = "https://idynkydnk.pythonanywhere.com"

    static func stats(section: GameSection, year: String, gameName: String = "") -> URL? {
        let y = normalizedYear(year)
        switch section {
        case .doubles: return doublesPage("stats", y)
        case .vollis: return singlesPage("vollis_stats", y, format: gameName)
        case .other: return gameName.isEmpty ? page("other_stats", y) : page("game_name_stats", gameName, y)
        }
    }

    static func games(section: GameSection, year: String, gameName: String = "") -> URL? {
        let y = normalizedYear(year)
        switch section {
        case .doubles: return doublesPage("games", y)
        case .vollis: return singlesPage("vollis_games", y, format: gameName)
        case .other: return gameName.isEmpty ? page("other_games", y) : page("other_games", y, gameName)
        }
    }

    static func player(section: GameSection, year: String, name: String, format: String = "") -> URL? {
        let y = normalizedYear(year)
        switch section {
        case .doubles: return doublesPage("player", y, name)
        case .vollis: return singlesPage("vollis_player", y, name, format: format)
        case .other: return page("other_player", y, name)
        }
    }

    private static func singlesPage(_ components: String..., format: String) -> URL? {
        let encoded = components.map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? $0 }
        var url = URLComponents(string: host + "/" + encoded.joined(separator: "/") + "/")
        if !format.isEmpty { url?.queryItems = [URLQueryItem(name: "format", value: format)] }
        return url?.url
    }

    static func volleyball(year: String) -> URL? {
        page("volleyball_stats", normalizedYear(year))
    }

    nonisolated static func recap(_ shareId: String) -> URL? {
        page("recap", shareId)
    }

    nonisolated static func flyer(_ shareId: String) -> URL? {
        page("flyer", shareId)
    }

    static func flyerDownload(_ shareId: String) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let encoded = shareId.addingPercentEncoding(withAllowedCharacters: allowed) ?? shareId
        return URL(string: "\(host)/flyer/\(encoded)/download.jpg")
    }

    static func faceThumb(name: String, size: Int = 256) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let encoded = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
        return URL(string: "\(host)/player_face_thumb/\(encoded)?size=\(size)")
    }

    static func absolute(_ raw: String?) -> URL? {
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") { return URL(string: raw) }
        let path = raw.hasPrefix("/") ? raw : "/\(raw)"
        return URL(string: host + path)
    }

    static func normalizedYear(_ raw: String) -> String {
        if SiteAuthManager.shared.statsFilters.hasDates { return "All years" }
        if raw.isEmpty || raw == "All" { return "All years" }
        return raw
    }

    private static func doublesPage(_ parts: String...) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let encoded = parts.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0 }
        var components = URLComponents(string: host + "/" + encoded.joined(separator: "/") + "/")
        components?.queryItems = [URLQueryItem(name: "division", value: UserDefaults.standard.string(forKey: "stats.doublesDivision") ?? "open")]
        return components?.url
    }

    nonisolated private static func page(_ parts: String...) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let encoded = parts.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0 }
        return URL(string: host + "/" + encoded.joined(separator: "/") + "/")
    }
}

struct SiteCopyLinkButton: View {
    @ObservedObject private var auth = SiteAuthManager.shared
    var url: URL?
    var showsTitle: Bool = false
    // Published recaps can be shared even from a personal account.
    var isPublicLink: Bool = false
    @State private var copied = false
    @State private var copying = false
    @State private var shareError: String?

    var body: some View {
        if let url {
            Button {
                Task {
                    copying = true
                    defer { copying = false }
                    let scope = auth.browseCacheScope
                    do {
                        var sharedURL = url
                        if !isPublicLink {
                            let filters = auth.statsFilters
                            let token = try await PythonAnywhereClient.shared.statsShareToken()
                            guard auth.browseCacheScope == scope else { return }
                            var parts = URLComponents(url: filters.applying(to: url), resolvingAgainstBaseURL: false)
                            var items = (parts?.queryItems ?? []).filter { $0.name != "view" }
                            items.append(URLQueryItem(name: "view", value: token))
                            parts?.queryItems = items
                            if let query = parts?.percentEncodedQuery {
                                parts?.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%2B")
                            }
                            guard let result = parts?.url else { return }
                            sharedURL = result
                        }
                        UIPasteboard.general.string = sharedURL.absoluteString
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                    } catch { shareError = error.localizedDescription }
                }
            } label: {
                if showsTitle {
                    Label(copied ? "Copied" : "Link", systemImage: copied ? "checkmark" : "link")
                } else {
                    Image(systemName: copied ? "checkmark" : "link")
                }
            }
            .disabled(copying)
            .accessibilityLabel(copying ? "Creating share link" : copied ? "Copied" : "Copy link")
            .alert("Could not copy link", isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
                Button("OK", role: .cancel) { shareError = nil }
            } message: { Text(shareError ?? "") }
        }
    }
}

struct SiteRecapActions: View {
    var title: String
    var url: URL

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink {
                SiteRecapPageView(title: title, url: url)
            } label: {
                Text("View")
            }
            SiteCopyLinkButton(url: url, showsTitle: true, isPublicLink: true)
        }
    }
}

struct SitePhotoSaveError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// Saves a flyer JPEG to the photo library so it can be shared from Photos.
struct SiteSaveFlyerPictureButton: View {
    @Environment(\.siteAppearance) private var appearance

    var imageURL: URL
    @State private var working = false
    @State private var saved = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                Task { await save() }
            } label: {
                HStack {
                    Spacer()
                    if working {
                        ProgressView()
                    } else if saved {
                        Label("Saved to Photos", systemImage: "checkmark.circle.fill")
                    } else {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                    }
                    Spacer()
                }
                .font(.subheadline.weight(.semibold))
                .padding(.vertical, 10)
                .background(saved ? Color.green.opacity(0.18) : SiteAddAccent.orange)
                .foregroundStyle(saved ? Color.green : appearance.onAccent)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(working)
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func save() async {
        working = true
        error = nil
        defer { working = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: imageURL)
            guard let image = UIImage(data: data) else {
                error = "Could not load picture"
                return
            }
            try await saveToLibrary(image)
            saved = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveToLibrary(_ image: UIImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SitePhotoSaveError(message: "Allow Photos access in Settings to save flyers.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }
}
