import Foundation

// Compile with SiteModels.swift and SiteGameTime.swift.
enum SitePublicLink {
    static func absolute(_ value: String?) -> URL? { value.flatMap(URL.init(string:)) }
    static func recap(_ value: String) -> URL? { nil }
}

@main
struct GameTimeTests {
    @MainActor static func main() {
        let now = DoublesGame.parseDate("2027-01-01 08:15:43")!
        let original = "01/01/2027 08:15 AM (PST)"
        var time = SiteGameTime()
        var fields: [String: Any] = [:]
        time.expanded = true
        time.apply(to: &fields, editing: false, original: nil, now: now)
        precondition(fields["game_date"] as? String == "2027-01-01 08:15:43")
        precondition(fields["entered_timezone"] as? String == TimeZone.current.identifier)

        fields = [:]
        time.apply(to: &fields, editing: true, original: original)
        precondition(fields.isEmpty)
        time.selected = now
        time.apply(to: &fields, editing: true, original: original)
        precondition(fields.isEmpty)

        time.yesterday(from: now, now: now)
        time.apply(to: &fields, editing: true, original: original)
        precondition(fields["game_date"] as? String == "2026-12-31 08:15:00")
        precondition(fields["entered_timezone"] == nil)
        let local = ["2026-12-31 08:15:00", "2027-01-01 10:24:00"]
        let merged = siteGamesByTime(local, [original]) { $0 }
        precondition(merged == [local[1], original, local[0]])
        print("Game time defaults, edits, yesterday, and ordering passed")
    }
}
