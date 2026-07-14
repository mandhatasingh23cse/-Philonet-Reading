import Foundation
import Combine

/// Drives the reading timer for a single article's reading session.
///
/// State model:
///   displaySeconds  = committedBaseline (disk) + pendingDelta (memory)
///
/// `committedBaseline` is refreshed from disk on every `reload()` (app
/// launch, and every time the reader screen becomes active again).
/// `pendingDelta` is the only thing that lives purely in memory, and it
/// is *always* small — at most `flushInterval` seconds old — because it
/// gets flushed to disk on a timer AND immediately whenever the app is
/// about to leave the foreground.
///
/// See ReadingTimeStore for why this shape prevents both backward jumps
/// and double-counting; this class is just the "when do we tick / flush /
/// reload" policy layer on top of that.
@MainActor
final class ReadingTimerEngine: ObservableObject {
    let articleID: UUID

    @Published private(set) var displaySeconds: TimeInterval = 0
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var debugEvents: [DebugEvent] = []

    struct DebugEvent: Identifiable {
        let id = UUID()
        let timestamp: Date
        let message: String
    }

    /// How often we flush the in-memory delta to disk while actively
    /// reading. This is also the upper bound on how many seconds could
    /// ever be lost to a crash — the assignment doesn't require zero
    /// loss, just no backward jumps and no double counting, so a small
    /// bounded loss window is an acceptable, explicit tradeoff.
    private let flushInterval: TimeInterval = 5

    private var sessionID = UUID()
    private var pendingDelta: TimeInterval = 0
    private var committedBaseline: TimeInterval = 0
    private var tickTimer: Timer?
    private var flushTimer: Timer?

    init(articleID: UUID) {
        self.articleID = articleID
        reload(reason: "init")
    }

    // MARK: - Public lifecycle hooks (called from the view / scenePhase)

    /// Re-read the authoritative total from disk. Always safe to call —
    /// if a flush is in flight it will simply pick up the latest
    /// committed value once that flush's queue.sync completes.
    func reload(reason: String) {
        let record = ReadingTimeStore.shared.load(articleID: articleID)
        let previous = committedBaseline
        committedBaseline = record.committedSeconds
        displaySeconds = committedBaseline + pendingDelta
        if previous != committedBaseline || reason == "init" {
            log("reload(\(reason)): baseline \(fmt(previous)) → \(fmt(committedBaseline))")
        }
    }

    func startReading() {
        guard !isRunning else { return }
        isRunning = true
        sessionID = UUID()
        pendingDelta = 0
        log("session \(short(sessionID)) started, baseline=\(fmt(committedBaseline))")

        tickTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        flushTimer = Timer.scheduledTimer(withTimeInterval: flushInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.flush(reason: "periodic") }
        }
    }

    /// Called on scenePhase → .background/.inactive AND when the reader
    /// view disappears. Flushes immediately so the on-disk total is
    /// always current the moment the app might get suspended or killed.
    func pauseReading(reason: String) {
        guard isRunning else { return }
        isRunning = false
        tickTimer?.invalidate(); tickTimer = nil
        flushTimer?.invalidate(); flushTimer = nil
        flush(reason: reason)
    }

    // MARK: - Internals

    private func tick() {
        pendingDelta += 1
        displaySeconds = committedBaseline + pendingDelta
    }

    private func flush(reason: String) {
        guard pendingDelta > 0 else { return }
        let delta = pendingDelta
        let token = UUID()
        let record = ReadingTimeStore.shared.commitDelta(
            delta,
            sessionID: sessionID,
            flushToken: token,
            articleID: articleID
        ) { [weak self] message in
            self?.log("[\(reason)] " + message)
        }
        committedBaseline = record.committedSeconds
        pendingDelta = 0
        displaySeconds = committedBaseline
    }

    private func fmt(_ t: TimeInterval) -> String { String(format: "%.1f", t) }
    private func short(_ id: UUID) -> String { String(id.uuidString.prefix(8)) }

    private func log(_ message: String) {
        debugEvents.insert(DebugEvent(timestamp: Date(), message: message), at: 0)
        if debugEvents.count > 300 { debugEvents.removeLast() }
    }
}
