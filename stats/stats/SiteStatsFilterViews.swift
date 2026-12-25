import SwiftUI

struct SiteTimeFrameView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var auth = SiteAuthManager.shared
    var onApply: () -> Void = {}
    @State private var start = Date()
    @State private var end = Date()

    var body: some View {
        Form {
            Section {
                DatePicker("Start day", selection: $start, displayedComponents: .date)
                DatePicker("End day", selection: $end, displayedComponents: .date)
            } footer: {
                Text("Both days are included, regardless of the time games were played. The range applies to standings, player stats, and games.")
            }
            if SiteStatsFilters.day(start) > SiteStatsFilters.day(end) {
                Text("The end day must be on or after the start day.").foregroundStyle(.red)
            }
            Button("Show stats") {
                var filters = auth.statsFilters
                filters.startDay = SiteStatsFilters.day(start)
                filters.endDay = SiteStatsFilters.day(end)
                auth.setStatsFilters(filters)
                dismiss()
                onApply()
            }.disabled(SiteStatsFilters.day(start) > SiteStatsFilters.day(end))
            if auth.statsFilters.hasDates {
                Button("Clear custom time frame") {
                    var filters = auth.statsFilters
                    filters.startDay = ""; filters.endDay = ""
                    auth.setStatsFilters(filters)
                    dismiss()
                    onApply()
                }
            }
        }
        .navigationTitle("Custom time frame")
        .onAppear {
            start = SiteStatsFilters.date(auth.statsFilters.startDay) ?? Date()
            end = SiteStatsFilters.date(auth.statsFilters.endDay) ?? start
        }
    }
}

struct SiteLocationFilterView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var auth = SiteAuthManager.shared
    @AppStorage("stats.doublesDivision") private var division = "open"
    let scope: SiteLocationScope
    var onApply: () -> Void = {}
    @State private var choices: SiteLocationChoices?
    @State private var loading = true
    @State private var error: String?
    private var query: [String: String] {
        scope.query(division: division, filters: auth.statsFilters)
    }
    var body: some View {
        List {
            Button { choose("", missing: false) } label: {
                row("All locations", selected: auth.statsFilters.location.isEmpty && !auth.statsFilters.missingLocation)
            }
            if choices?.hasMissingLocation == true {
                Button { choose("", missing: true) } label: {
                    row("No location yet", selected: auth.statsFilters.missingLocation)
                }
            }
            ForEach(choices?.locationTree ?? []) { location in
                SiteLocationBranch(option: location,
                                   selected: auth.statsFilters.missingLocation ? "" : auth.statsFilters.location,
                                   depth: 0) { choose($0, missing: false) }
            }
            if loading { ProgressView("Loading locations…") }
            if let error { Text(error).foregroundStyle(.red); Button("Retry") { Task { await load() } } }
        }
        .navigationTitle("Location")
        .task(id: query.merging(["account": auth.browseCacheScope]) { _, new in new }) { await load() }
    }
    private func row(_ title: String, selected: Bool) -> some View {
        HStack { Text(title); Spacer(); if selected { Image(systemName: "checkmark") } }
    }
    private func choose(_ location: String, missing: Bool) {
        var filters = auth.statsFilters
        filters.location = location; filters.missingLocation = missing
        auth.setStatsFilters(filters)
        dismiss()
        onApply()
    }
    private func load() async {
        loading = true; error = nil; choices = nil
        let requested = query
        let account = auth.browseCacheScope
        defer { if !Task.isCancelled { loading = false } }
        do {
            let result = try await PythonAnywhereClient.shared.locationChoices(query: requested)
            try Task.checkCancellation()
            guard account == auth.browseCacheScope, query == requested else { return }
            choices = result
        } catch is DecodingError {
            if !Task.isCancelled { self.error = "Location selection needs the latest server update." }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

private struct SiteLocationBranch: View {
    let option: SiteLocationOption
    let selected: String
    let depth: Int
    let choose: (String) -> Void
    @State private var expanded = false

    var body: some View {
        HStack(spacing: 0) {
            Button { choose(option.value) } label: {
                HStack {
                    Text(option.label).multilineTextAlignment(.leading)
                    Spacer()
                    if selected == option.value { Image(systemName: "checkmark") }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(selected == option.value ? .isSelected : [])
            if !option.children.isEmpty {
                Button { expanded.toggle() } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel((expanded ? "Collapse " : "Expand ") + option.label)
            }
        }
        .buttonStyle(.borderless)
        .padding(.leading, CGFloat(depth) * 18)
        .onAppear { if selected.hasSuffix(", " + option.value) { expanded = true } }
        if expanded {
            ForEach(option.children) { child in
                SiteLocationBranch(option: child, selected: selected, depth: depth + 1, choose: choose)
            }
        }
    }
}

struct SiteStatsFilterSummary: View {
    @ObservedObject private var auth = SiteAuthManager.shared
    let scope: SiteLocationScope
    var body: some View {
        if auth.statsFilters.isActive {
            VStack(alignment: .leading, spacing: 6) {
                Text(auth.statsFilters.summary).font(.subheadline)
                HStack {
                    NavigationLink("Dates") { SiteTimeFrameView() }
                    NavigationLink("Location") { SiteLocationFilterView(scope: scope) }
                    Button("Clear filters") { auth.setStatsFilters(SiteStatsFilters()) }
                }.font(.caption)
            }.padding(.horizontal)
        }
    }
}
