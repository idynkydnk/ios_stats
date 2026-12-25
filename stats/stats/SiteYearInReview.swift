import SwiftUI

/// Use the authenticated reader so the same selected stats and highlights
/// stay current right up to the last game of the year.
struct SiteYearInReview: View {
    var url = PythonAnywhereClient.shared.baseURL.appendingPathComponent("2026-in-review/")

    var body: some View {
        SiteRecapPageView(title: "2026 in Review", url: url, showsCopyLink: false)
    }
}

struct SiteReviewFeature: View {
    @Environment(\.siteAppearance) private var appearance

    var body: some View {
        // Refresh at both local midnights even if Stats stays on screen.
        if let first = SiteStatsFilters.date("2026-12-25"),
           let end = SiteStatsFilters.date("2027-01-11") {
            TimelineView(.explicit([first, end])) { _ in
                if (first..<end).contains(Date.now) {
                    NavigationLink { SiteYearInReview() } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "volleyball.fill")
                                .font(.largeTitle)
                                .foregroundStyle(Color(red: 1, green: 0.82, blue: 0.5))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("2026 in Review").font(.title3.bold())
                                Text("Explore the year in games").font(.subheadline)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.right.circle.fill").font(.title2)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(.white)
                        .padding(16)
                        .background(LinearGradient(colors: [
                            Color(red: 0.035, green: 0.18, blue: 0.25),
                            Color(red: 0.07, green: 0.35, blue: 0.38)
                        ], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: appearance.style.radius(16)))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
            }
        }
    }
}
