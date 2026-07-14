import SwiftUI

/// Shows exactly what the assignment asks for: the current disk-vs-memory
/// split, and a live trace of every merge decision (flush, skip-duplicate,
/// reload) so the reconciliation logic is visible rather than implicit.
struct DebugPanelView: View {
    @ObservedObject var engine: ReadingTimerEngine
    let article: Article
    @Environment(\.dismiss) private var dismiss
    @State private var record: ReadingTimeRecord = .empty(for: UUID())

    private let refreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            List {
                Section("Live State") {
                    row("Displayed total", formatted(engine.displaySeconds))
                    row("Committed on disk", formatted(record.committedSeconds))
                    row("Pending in memory", formatted(engine.displaySeconds - record.committedSeconds))
                    row("Session running", engine.isRunning ? "yes" : "no")
                }

                Section("Last Disk Record") {
                    row("Article ID", article.id.uuidString)
                    row("Last flush token", record.lastFlushToken?.uuidString.prefix(8).description ?? "—")
                    row("Last session ID", record.lastSessionID?.uuidString.prefix(8).description ?? "—")
                    row("Last flush time", record.lastFlushDate == .distantPast ? "never" : record.lastFlushDate.formatted(date: .omitted, time: .standard))
                }

                Section("Merge Rules") {
                    Text("• committedSeconds only ever moves forward (+= delta, delta ≥ 0) — never reassigned to a smaller value, so a crash can't roll time backward.")
                        .font(.caption)
                    Text("• Every flush carries a unique token; a token already recorded on disk is skipped, so retried/duplicate flushes can't double-count.")
                        .font(.caption)
                    Text("• In-memory delta resets to 0 the instant a flush is accepted, and is discarded (not recovered) on a crash — worst case loss is one flush interval (5s).")
                        .font(.caption)
                }

                Section("Event Log") {
                    if engine.debugEvents.isEmpty {
                        Text("No events yet").foregroundStyle(.secondary)
                    } else {
                        ForEach(engine.debugEvents) { event in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(event.message)
                                    .font(.system(.caption, design: .monospaced))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Debug Panel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear { refresh() }
            .onReceive(refreshTimer) { _ in refresh() }
        }
    }

    private func refresh() {
        record = ReadingTimeStore.shared.load(articleID: article.id)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .font(.system(.body, design: .monospaced))
        }
    }

    private func formatted(_ seconds: TimeInterval) -> String {
        String(format: "%.1fs", seconds)
    }
}
