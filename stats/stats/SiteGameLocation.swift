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
    private var manager: CLLocationManager?
    private var geocoder: CLGeocoder?
    private var lookupTask: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var manual = false
    private var requested = false
    private let unavailable = "Couldn’t find your location. Try again or enter a place."

    func enter(_ value: String) {
        cancel()
        manual = true
        showsMapCredit = false
        text = value
    }

    func beginNewGame() {
        guard !manual && !finding else { return }
        text = ""
        showsMapCredit = false
        locate()
    }

    func nextGame() {
        cancel()
        manual = false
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
        manual = false
        showsMapCredit = false
        text = label
    }
}

struct SiteGameLocationRow<Field: Hashable>: View {
    @ObservedObject var location: SiteGameLocation
    let isNew: Bool
    let field: Field
    let focus: FocusState<Field?>.Binding
    @Environment(\.scenePhase) private var scene

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SiteAddTextRow(label: "Place, town, state, country",
                           text: Binding(get: { location.text }, set: location.enter),
                           field: field, focus: focus, submit: .done, onSubmit: { focus.wrappedValue = nil },
                           wraps: true)
                .accessibilityLabel("Game location, optional")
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
        .onAppear { if isNew { location.beginNewGame() } }
        .onChange(of: isNew) { _, newGame in
            if newGame { location.beginNewGame() } else { location.cancel() }
        }
        .onChange(of: scene) { _, phase in
            if phase == .background { location.cancel() }
        }
        .onDisappear { location.cancel() }
    }
}
