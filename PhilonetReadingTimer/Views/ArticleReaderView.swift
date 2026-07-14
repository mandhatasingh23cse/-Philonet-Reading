import SwiftUI

struct ArticleReaderView: View {
    let article: Article
    @EnvironmentObject private var activeTimerHolder: ActiveTimerHolder
    @StateObject private var engine: ReadingTimerEngine
    @State private var isLoading = true
    @State private var showDebugPanel = false

    init(article: Article) {
        self.article = article
        // StateObject must be constructed here so it survives view
        // re-evaluation but is fresh per-article.
        _engine = StateObject(wrappedValue: ReadingTimerEngine(articleID: article.id))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            WebView(url: article.url, isLoading: $isLoading)
                .ignoresSafeArea(edges: .bottom)

            if isLoading {
                ProgressView()
            }

            timerHUD
        }
        .navigationTitle(article.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showDebugPanel = true
                } label: {
                    Image(systemName: "ladybug")
                }
            }
        }
        .sheet(isPresented: $showDebugPanel) {
            DebugPanelView(engine: engine, article: article)
        }
        .onAppear {
            activeTimerHolder.engine = engine
            engine.reload(reason: "reader appeared")
            engine.startReading()
        }
        .onDisappear {
            engine.pauseReading(reason: "reader dismissed")
            if activeTimerHolder.engine === engine {
                activeTimerHolder.engine = nil
            }
        }
    }

    private var timerHUD: some View {
        HStack(spacing: 8) {
            Image(systemName: engine.isRunning ? "play.circle.fill" : "pause.circle.fill")
                .foregroundStyle(engine.isRunning ? .green : .orange)
            Text(formatted(engine.displaySeconds))
                .font(.system(.body, design: .monospaced))
                .fontWeight(.semibold)
            Spacer()
            Button("Debug") { showDebugPanel = true }
                .font(.caption)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func formatted(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
