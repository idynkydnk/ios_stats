import Foundation

#if os(macOS)
enum SitePublicLink {
    static func absolute(_ value: String?) -> URL? { value.flatMap(URL.init(string:)) }
    static func recap(_ value: String) -> URL? { nil }
}
#endif

@main
struct GameAuthorNameTests {
    static func main() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let payload = Data(#"{"id":1,"updated_by":"google_abc123","updated_by_display_name":"José McDonald"}"#.utf8)
        let game = try decoder.decode(DoublesGame.self, from: payload)
        precondition(game.authorDisplayName() == "José McDonald")
        precondition(game.updatedBy == "google_abc123")
        let saved = try JSONDecoder().decode(DoublesGame.self, from: JSONEncoder().encode(game))
        precondition(saved.authorDisplayName() == "José McDonald")
        precondition(!SiteEditableGame.doubles(saved).canEdit, "An older byline is not permission to edit")
        let authorized = try decoder.decode(DoublesGame.self, from: Data(#"{"id":1,"can_edit":true,"updated_by":"Admin"}"#.utf8))
        let restored = try JSONDecoder().decode(DoublesGame.self, from: JSONEncoder().encode(authorized))
        precondition(SiteEditableGame.doubles(restored).canEdit, "An admin edit does not replace the entrant")
        var denied = authorized
        denied.canEdit = false
        precondition(!SiteEditableGame.doubles(denied).canEdit)
        for id in [-1, 0, 1 << 32, (1 << 32) + 1] {
            var readOnly = authorized
            readOnly.id = id
            precondition(!SiteEditableGame.doubles(readOnly).canEdit)
        }
        let old = try decoder.decode(DoublesGame.self, from: Data(#"{"id":2,"updated_by":"google_abc123"}"#.utf8))
        precondition(old.authorDisplayName(currentUsername: "GOOGLE_ABC123", currentDisplayName: "José McDonald") == "José McDonald")
        precondition(old.authorDisplayName(currentUsername: "another_user", currentDisplayName: "Someone Else") == nil)
        precondition(old.authorDisplayName() == nil)
        var legacy = old
        legacy.updatedBy = "apple_abc123"
        precondition(legacy.authorDisplayName() == nil)
        legacy.updatedBy = "Kyle"
        precondition(legacy.authorDisplayName() == "Kyle")
        legacy.updatedBy = nil
        precondition(legacy.authorDisplayName() == nil)
        print("Game author names: API decoding, saved games, own-account fallback, and social ID suppression passed.")
    }
}
