import Foundation

/// Games store a local wall clock. Only an explicit correction may replace a
/// saved timestamp (which may have seconds missing from the display string).
struct SiteGameTime {
    var selected: Date?
    var expanded = false

    func apply(to fields: inout [String: Any], editing: Bool, original: String?, now: Date = Date()) {
        if editing {
            guard let selected else { return }
            if let saved = DoublesGame.parseDate(original),
               Calendar.current.isDate(selected, equalTo: saved, toGranularity: .minute) { return }
        } else {
            fields["entered_timezone"] = TimeZone.current.identifier
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = selected == nil ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd HH:mm':00'"
        fields["game_date"] = formatter.string(from: selected ?? now)
    }

    mutating func yesterday(from date: Date, now: Date = Date()) {
        let calendar = Calendar.current
        guard let day = calendar.date(byAdding: .day, value: -1, to: now) else { return }
        selected = calendar.date(bySettingHour: calendar.component(.hour, from: date),
                                 minute: calendar.component(.minute, from: date), second: 0, of: day)
    }
}

/// Keep backdated local saves in playing order until the server includes them.
/// Parse each display date only once and leave the common server-only path alone.
func siteGamesByTime<Game>(_ local: [Game], _ saved: [Game], date: (Game) -> String?) -> [Game] {
    guard !local.isEmpty else { return saved }
    return (local + saved).map { ($0, DoublesGame.parseDate(date($0)) ?? .distantPast) }
        .sorted { $0.1 > $1.1 }.map { $0.0 }
}
