import SwiftUI

struct SiteStatsSourcesView: View {
    var onApply: () -> Void = {}
    @ObservedObject private var auth = SiteAuthManager.shared
    @State private var payload: StatsSourcesPayload?
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Text(payload?.canSelectOnly == true
                     ? "Tap a name to show only that account’s stats. Use the switches to combine accounts, or turn off My stats to leave yours out. Other accounts’ games are read-only here."
                     : "Your own games are always included. Choose KT Stats or anyone who shares stats and has saved at least one game. You can view their games and include them in your stats and ratings, but you can’t edit them.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let payload {
                    ForEach(payload.sources) { source in
                        let selection = Binding(
                            get: { self.payload?.sources.first(where: { $0.owner == source.owner })?.enabled ?? false },
                            set: { enabled in Task { await updateSource(source.owner, enabled: enabled) } }
                        )
                        if payload.canSelectOnly == true && source.owner.lowercased() != "kyle" {
                            HStack {
                                Button { Task { await selectOnly(source.owner) } } label: {
                                    Text(source.title)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityHint("Show only this account’s stats")
                                Toggle("Include \(source.title)", isOn: selection)
                                    .labelsHidden()
                            }
                        } else {
                            Toggle(source.title, isOn: selection)
                        }
                    }
                }
            }
            if payload?.isPrivate == true {
                Section("Sharing") {
                    Toggle("Let anyone signed in include my stats", isOn: Binding(
                        get: { payload?.shareStats ?? false },
                        set: { enabled in Task { await updateSharing(enabled) } }
                    ))
                    if let notice = payload?.recapSharingNotice {
                        Text(notice)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("When sharing is on, your name appears here for others once you save a game. Turning it off removes your stats from their combined views. Kyle can still include them as administrator. Anyone with a link you share to your own stats can still view them without signing in.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .disabled(busy)
        .navigationTitle("Stats to include")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            payload = try await PythonAnywhereClient.shared.statsSources()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func updateSource(_ owner: String, enabled: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            payload = try await PythonAnywhereClient.shared.setStatsSource(owner: owner, enabled: enabled)
            if owner.lowercased() == "kyle" { await auth.refreshMe() }
            auth.statsSourcesChanged()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func selectOnly(_ owner: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            payload = try await PythonAnywhereClient.shared.selectOnlyStatsSource(owner: owner)
            auth.browseSelectedStats = true
            auth.statsSourcesChanged()
            error = nil
            onApply()
        } catch { self.error = error.localizedDescription }
    }

    private func updateSharing(_ enabled: Bool) async {
        busy = true
        defer { busy = false }
        do {
            payload = try await PythonAnywhereClient.shared.setStatsSharing(enabled)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
