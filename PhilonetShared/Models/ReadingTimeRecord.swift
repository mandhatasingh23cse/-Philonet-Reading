import Foundation

/// The authoritative, persisted reading-time record for a single article.
///
/// INVARIANT (enforced only in ReadingTimeStore, never mutated elsewhere):
/// `committedSeconds` is monotonically non-decreasing. Nothing in this app
/// is ever allowed to write a smaller value than what's already on disk.
///
/// `lastFlushToken` is an idempotency guard: it records the identifier of
/// the most recent flush that was successfully applied, so that a retried
/// or duplicated flush call can be detected and ignored instead of being
/// added a second time.
struct ReadingTimeRecord: Codable, Equatable {
    var articleID: UUID
    var committedSeconds: TimeInterval
    var lastFlushToken: UUID?
    var lastFlushDate: Date
    var lastSessionID: UUID?

    static func empty(for articleID: UUID) -> ReadingTimeRecord {
        ReadingTimeRecord(articleID: articleID, committedSeconds: 0, lastFlushToken: nil, lastFlushDate: .distantPast, lastSessionID: nil)
    }
}
