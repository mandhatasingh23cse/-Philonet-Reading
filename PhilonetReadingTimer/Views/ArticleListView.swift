import SwiftUI

struct ArticleListView: View {
    @EnvironmentObject private var articleStore: ArticleStore
    @EnvironmentObject private var activeTimerHolder: ActiveTimerHolder

    // Ticks once a second purely to force row re-renders while a session
    // is active elsewhere, so accumulated time visibly updates if the
    // user backgrounds the reader and glances at the list (edge case,
    // cheap to support).
    @State private var refreshTick = Date()
    private let refreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            Group {
                if articleStore.articles.isEmpty {
                    ContentUnavailableView(
                        "No Articles Yet",
                        systemImage: "tray",
                        description: Text("Share a link from Safari using the share sheet to save it here.")
                    )
                } else {
                    List {
                        ForEach(articleStore.articles) { article in
                            NavigationLink(value: article) {
                                ArticleRowView(article: article, refreshTick: refreshTick)
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("Philonet")
            .navigationDestination(for: Article.self) { article in
                ArticleReaderView(article: article)
                    .environmentObject(activeTimerHolder)
            }
            .toolbar {
                EditButton()
            }
            .onReceive(refreshTimer) { date in refreshTick = date }
            .onAppear { articleStore.reload() }
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            articleStore.deleteArticle(articleStore.articles[index])
        }
    }
}

extension Article: Hashable {
    static func == (lhs: Article, rhs: Article) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
