import SwiftUI
import Combine
import CoreLocation

/// A single foreground reading for the visible game form. Only the label is saved.
@MainActor
final class SiteGameLocation: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published private(set) var text = ""
    @Published private(set) var finding = false
    @Published private(set) var message = ""
    @Published private(set) var showsMapCredit = false
    @Published var reviewing = false
    private enum Source { case lookup, typed, confirmed, previousGame }
    private var labelSource = Source.lookup
    private var recentLocation: String? {
        SiteLocalGameStore.shared.games.last?.recentLocation(for: SiteAuthManager.shared.username)
    }
    private var manager: CLLocationManager?
    private var geocoder: CLGeocoder?
    private var lookupTask: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var requested = false
    private let unavailable = "Couldn’t find your location. Try again or enter a place."

    func enter(_ value: String) {
        cancel()
        labelSource = .typed
        showsMapCredit = false
        text = value
    }

    func reviewBeforeSave() -> Bool {
        switch labelSource {
        case .confirmed: return false
        case .typed where !SiteGameLocationLabel.shared.needsVenue(text): return false
        case .previousGame where recentLocation == text: return false
        default: break
        }
        // Freeze the label while the player decides, even if GPS finishes late.
        cancel()
        reviewing = true
        return true
    }

    func confirm(_ value: String) {
        enter(value)
        labelSource = .confirmed
        reviewing = false
    }

    func beginNewGame(reuseLastGame: Bool) {
        guard labelSource != .typed && labelSource != .confirmed && !finding else { return }
        showsMapCredit = false
        if reuseLastGame, let recentLocation {
            cancel()
            labelSource = .previousGame
            text = recentLocation
            return
        }
        text = ""
        locate()
    }

    func nextGame() {
        cancel()
        labelSource = .previousGame
        showsMapCredit = false
        text = SiteGameLocationLabel.shared.normalized(text)
    }

    func cancel(_ reason: String = "") {
        lookupTask?.cancel()
        lookupTask = nil
        timeout?.cancel()
        timeout = nil
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        geocoder?.cancelGeocode()
        geocoder = nil
        requested = false
        finding = false
        message = reason
    }

    func locate() {
        cancel()
        labelSource = .lookup
        finding = true
        let source = CLLocationManager()
        manager = source
        source.desiredAccuracy = kCLLocationAccuracyBest
        source.delegate = self
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            guard let self, self.manager === source else { return }
            self.cancel(self.unavailable)
        }
        if source.authorizationStatus == .notDetermined {
            source.requestWhenInUseAuthorization()
        } else {
            locationManagerDidChangeAuthorization(source)
        }
    }

    func locationManagerDidChangeAuthorization(_ source: CLLocationManager) {
        guard source === manager else { return }
        switch source.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if !requested {
                requested = true
                source.requestLocation()
            }
        case .denied, .restricted:
            cancel("Location access is off. Enter a place or allow location in Settings.")
        case .notDetermined: break
        @unknown default: cancel(unavailable)
        }
    }

    func locationManager(_ source: CLLocationManager, didFailWithError error: Error) {
        if source === manager { cancel(unavailable) }
    }

    private static func publicCourts() async throws -> SiteGameLocationLabel? {
        let url = PythonAnywhereClient.shared.baseURL.appendingPathComponent("api/game-location/public-courts")
        var request = URLRequest(url: url, timeoutInterval: 2.5)
        request.httpShouldHandleCookies = false
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try JSONDecoder().decode(SiteGameLocationLabel.self, from: data)
    }

    func locationManager(_ source: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard source === manager else { return }
        guard let fix = locations.last, (0...150).contains(fix.horizontalAccuracy),
              abs(fix.timestamp.timeIntervalSinceNow) < 30 else {
            cancel("No accurate fix. Check Precise Location in Settings or enter a place.")
            return
        }
        let catalog = SiteGameLocationLabel.shared
        if let venue = catalog.nearby(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude,
                                      accuracy: fix.horizontalAccuracy) {
            accept(venue.label)
            if venue.neighborhood != nil {
                message = "Suggested from your general area. Change it if needed."
            }
            showsMapCredit = venue.bounds != nil
            return
        }
        let lookup = CLGeocoder()
        geocoder = lookup
        lookupTask = Task { [weak self] in
            guard self?.manager === source else { return }
            let point = fix.coordinate
            // Download public courts only. The GPS fix stays on this device.
            if fix.horizontalAccuracy <= 50,
               let publicMap = try? await Self.publicCourts(),
               let venue = publicMap.nearby(latitude: point.latitude, longitude: point.longitude,
                                            accuracy: fix.horizontalAccuracy), venue.bounds != nil {
                guard !Task.isCancelled, self?.manager === source else { return }
                self?.accept(venue.label)
                self?.showsMapCredit = true
                return
            }
            guard !Task.isCancelled, self?.manager === source else { return }
            if let cell = catalog.lookupCell(latitude: point.latitude, longitude: point.longitude,
                                              accuracy: fix.horizontalAccuracy),
               let place = try? await PythonAnywhereClient.shared.nearbyVenue(cell: cell),
               let label = catalog.privateLabel(place, latitude: point.latitude, longitude: point.longitude) {
                guard !Task.isCancelled, self?.manager === source else { return }
                self?.accept(label)
                return
            }
            guard !Task.isCancelled, self?.manager === source else { return }
            let results = try? await lookup.reverseGeocodeLocation(fix, preferredLocale: Locale(identifier: "en_US"))
            guard !Task.isCancelled, let self, self.manager === source else { return }
            guard let result = results?.first,
                  let label = catalog.detected(areas: result.areasOfInterest ?? [], town: result.locality,
                                               state: result.administrativeArea,
                                               country: result.isoCountryCode == "US" ? "USA" : result.country,
                                               accuracy: fix.horizontalAccuracy) else {
                self.cancel(self.unavailable)
                return
            }
            self.accept(label)
        }
    }

    private func accept(_ label: String) {
        cancel(label.components(separatedBy: ", ").count < 4 ? "Found the town. No exact venue match." : "")
        showsMapCredit = false
        text = label
    }
}

struct SiteGameLocationRow<Field: Hashable>: View {
    @ObservedObject var location: SiteGameLocation
    let isNew: Bool
    let field: Field
    let focus: FocusState<Field?>.Binding
    var reuseLastGame = true
    var suggestions: [String] = []
    let onConfirm: () -> Void
    @State private var query = ""
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var recent: [String] = []
    @Environment(\.scenePhase) private var scene

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SiteAddTextRow(label: "Place, town, state, country",
                           text: Binding(get: { location.text }, set: { value in
                               location.enter(value)
                               query = value
                           }),
                           field: field, focus: focus, submit: .done, onSubmit: { focus.wrappedValue = nil },
                           onFocus: { query = "" }, wraps: true)
                .accessibilityLabel("Game location, optional")
            if focus.wrappedValue == field && !suggestions.isEmpty {
                let matches = siteMatchingSuggestions(suggestions, query: query)
                if !matches.isEmpty {
                    ScrollView {
                        SiteAddSuggestionList(names: matches) { label in
                            location.confirm(label)
                            focus.wrappedValue = nil
                        }
                    }
                    .scrollDismissesKeyboard(.never)
                    .frame(height: min(235, CGFloat(matches.count) * 62))
                    .id(query)
                }
            }
            HStack {
                if location.finding {
                    ProgressView().controlSize(.small)
                    Text("Finding location…").foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { location.cancel() }
                } else {
                    Button { location.locate() } label: {
                        Label("Use my location", systemImage: "location.fill")
                    }
                    let last = SiteGameLocationLabel.shared.normalized(siteLastGameLocation())
                    if isNew && !last.isEmpty && last != location.text {
                        Spacer()
                        Button("Use last place") { location.enter(last) }
                            .accessibilityHint(last)
                    }
                }
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            if location.showsMapCredit {
                Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    .font(.caption2)
            }
            if !location.message.isEmpty {
                Text(location.message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("Where did you play?", isPresented: $location.reviewing, titleVisibility: .visible) {
            let catalog = SiteGameLocationLabel.shared
            let current = catalog.normalized(location.text, historical: false)
            let choices = catalog.venueChoices(for: current, recent: recent + [siteLastGameLocation()])
            if !current.isEmpty && !catalog.needsVenue(current) {
                Button("Save at " + current) { confirm(current) }
            }
            ForEach(choices, id: \.self) { label in
                Button("Save at " + label) { confirm(label) }
            }
            Button("Enter a different place") { focus.wrappedValue = field }
            if catalog.needsVenue(current) {
                Button(current.isEmpty ? "Save without a location" : "Save with just " + current) {
                    confirm(current)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Check the venue before saving. You can change it if you played somewhere else.")
        }
        .task(id: auth.username) {
            recent = []
            guard isNew, let username = auth.username else { return }
            let items = (try? await PythonAnywhereClient.shared.recentGameLocations()) ?? []
            if !Task.isCancelled && auth.username == username { recent = items }
        }
        .onAppear { if isNew { location.beginNewGame(reuseLastGame: reuseLastGame) } }
        .onChange(of: isNew) { _, newGame in
            if newGame { location.beginNewGame(reuseLastGame: reuseLastGame) } else { location.cancel() }
        }
        .onChange(of: scene) { _, phase in
            if phase == .background { location.cancel() }
        }
        .onDisappear { location.cancel() }
    }

    private func confirm(_ value: String) {
        location.confirm(value)
        onConfirm()
    }
}
