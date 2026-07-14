import Foundation

/// Persists reading-time records to the shared App Group container, and
/// owns every rule about how memory and disk state get reconciled.
///
/// ── Why this design ──────────────────────────────────────────────────
/// The timer keeps a running count *in memory* while the user is actively
/// reading (cheap, no I/O every second). Periodically — and always before
/// the app leaves the foreground — that in-memory count is "flushed":
/// added to the on-disk total, then reset to zero. Disk is always the
/// single source of truth for "how much time has this article accumulated
/// so far"; memory only ever holds an *unflushed delta since the last
/// flush*, never a full total of its own.
///
/// This gives us the two guarantees the assignment asks for, essentially
/// for free from the shape of the data, not from special-casing:
///
/// 1. NEVER JUMPS BACKWARD
///    `commitDelta` only ever does `committedSeconds += delta` where
///    `delta >= 0`. There is no code path that assigns committedSeconds
///    a smaller value than it currently holds. A crash simply means the
///    unflushed in-memory delta (at most `flushInterval` seconds) is
///    lost — disk is untouched, so the *next* read of the total is still
///    >= the last value the user ever saw.
///
/// 2. NEVER COUNTED TWICE
///    Every flush carries a fresh, unique `flushToken`. Before applying a
///    delta, we compare it against `lastFlushToken` on disk; if it
///    matches, the flush was already applied (e.g. the caller retried
///    after a write actually succeeded but lost the in-process ack) and
///    we no-op. Because `pendingDelta` is reset to 0 the instant a flush
///    is accepted, the same seconds can never be included in two
///    successive flushes either.
///
/// ── Crash recovery ───────────────────────────────────────────────────
/// On a cold launch (including after a crash mid-session), we never try
/// to "recover" the in-memory delta — it's gone, by design. We just load
/// `committedSeconds` from disk as the new baseline and start a brand new
/// session with `pendingDelta = 0`. This is the simplest possible rule
/// that still satisfies both invariants above, and it's why worst-case
/// data loss is bounded by `flushInterval` (5s in this app) rather than
/// by session length.
final class ReadingTimeStore {
    static let shared = ReadingTimeStore()

    /// Must match the App Group configured in both the main app target
    /// and the Share Extension target's "Signing & Capabilities" tab.
    private let appGroupID = "group.com.philonet.readingtimer"

    private let queue = DispatchQueue(label: "com.philonet.readingtimestore", qos: .utility)

    private func directoryURL() -> URL? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            return nil
        }
        let dir = container.appendingPathComponent("ReadingTime", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func fileURL(for articleID: UUID) -> URL? {
        directoryURL()?.appendingPathComponent("\(articleID.uuidString).json")
    }

    /// Load the authoritative record. A missing/corrupt file is treated as
    /// "zero seconds recorded" rather than an error — this is itself a
    /// merge rule: on ambiguity, prefer the value that cannot overstate
    /// reading time.
    func load(articleID: UUID) -> ReadingTimeRecord {
        queue.sync { unsafeLoad(articleID: articleID) }
    }

    private func unsafeLoad(articleID: UUID) -> ReadingTimeRecord {
        guard let url = fileURL(for: articleID),
              let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(ReadingTimeRecord.self, from: data) else {
            return .empty(for: articleID)
        }
        return record
    }

    /// Atomically commit a non-negative delta belonging to `sessionID`,
    /// tagged with a unique `flushToken`. Returns the resulting record.
    /// `log` receives a human-readable trace line for the debug panel.
    @discardableResult
    func commitDelta(
        _ delta: TimeInterval,
        sessionID: UUID,
        flushToken: UUID,
        articleID: UUID,
        log: @escaping (String) -> Void
    ) -> ReadingTimeRecord {
        queue.sync {
            var record = unsafeLoad(articleID: articleID)

            guard delta > 0 else {
                log("skip: delta \(fmt(delta))s <= 0, nothing to commit")
                return record
            }

            // Idempotency guard — see class doc, guarantee #2.
            if let last = record.lastFlushToken, last == flushToken {
                log("skip: flush \(short(flushToken)) already applied — duplicate ignored")
                return record
            }

            let before = record.committedSeconds
            // Guarantee #1: this is the ONLY place committedSeconds is ever
            // written, and it is always `before + nonNegativeDelta`.
            record.committedSeconds = before + delta
            record.lastFlushToken = flushToken
            record.lastSessionID = sessionID
            record.lastFlushDate = Date()

            atomicSave(record)
            log("commit +\(fmt(delta))s (session \(short(sessionID)), token \(short(flushToken))): \(fmt(before))s → \(fmt(record.committedSeconds))s")
            return record
        }
    }

    /// Write-temp-then-replace so a crash mid-write can never leave a torn
    /// or partially-written JSON file on disk — the reader will always see
    /// either the previous fully-valid record or the new fully-valid one.
    private func atomicSave(_ record: ReadingTimeRecord) {
        guard let url = fileURL(for: record.articleID),
              let data = try? JSONEncoder().encode(record) else { return }
        let tmp = url.appendingPathExtension("tmp-\(UUID().uuidString.prefix(8))")
        do {
            try data.write(to: tmp, options: .atomic)
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: url)
            }
        } catch {
            // Fall back to a direct atomic write; still never a torn file,
            // just loses the "always via temp file" belt-and-braces step.
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.removeItem(at: tmp)
        }
    }

    /// Used by DebugPanelView to show the raw record for the article
    /// currently open, and by ArticleListView to show totals in the list.
    func totalSeconds(for articleID: UUID) -> TimeInterval {
        load(articleID: articleID).committedSeconds
    }

    func deleteRecord(for articleID: UUID) {
        queue.sync {
            guard let url = fileURL(for: articleID) else { return }
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func fmt(_ t: TimeInterval) -> String { String(format: "%.1f", t) }
    private func short(_ id: UUID) -> String { String(id.uuidString.prefix(8)) }
}
