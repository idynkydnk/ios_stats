import Foundation

/// Preserve the source order within prefix matches and other matches.
func siteMatchingSuggestions(_ values: [String], query: String) -> [String] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if q.isEmpty { return values }
    var starts: [String] = []
    var contains: [String] = []
    for value in values {
        let name = value.lowercased()
        if name.hasPrefix(q) { starts.append(value) }
        else if name.contains(q) { contains.append(value) }
    }
    return starts + contains
}
