import Foundation

/// A saved article. This struct is intentionally "dumb" — it holds no
/// reading-time state itself. Reading time lives in `ReadingTimeRecord`
/// (see ReadingTimeStore.swift) so that the two concerns — "what did the
/// user save" and "how long did they read it" — can be persisted and
/// reconciled independently. That separation is what makes the merge
/// rules in ReadingTimerEngine tractable.
struct Article: Codable, Identifiable, Equatable {
    let id: UUID
    var url: URL
    var title: String
    var dateAdded: Date

    init(id: UUID = UUID(), url: URL, title: String, dateAdded: Date = Date()) {
        self.id = id
        self.url = url
        self.title = title
        self.dateAdded = dateAdded
    }
}
