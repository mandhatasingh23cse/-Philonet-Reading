import Foundation
import Combine

/// Persists the list of saved articles as a single JSON file in the App
/// Group container. Kept deliberately separate from ReadingTimeStore
/// (which owns one small file per article) — article metadata changes
/// rarely and reading time changes every second while a session is
/// active, so splitting them avoids rewriting the whole article list on
/// every timer tick.
final class ArticleStore: ObservableObject {
    static let shared = ArticleStore()

    @Published private(set) var articles: [Article] = []

    private let appGroupID = "group.com.philonet.readingtimer"
    private let queue = DispatchQueue(label: "com.philonet.articlestore", qos: .userInitiated)

    private var fileURL: URL? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            return nil
        }
        return container.appendingPathComponent("articles.json")
    }

    init() {
        reload()
    }

    func reload() {
        queue.sync {
            guard let url = fileURL, let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode([Article].self, from: data) else {
                DispatchQueue.main.async { self.articles = [] }
                return
            }
            let sorted = decoded.sorted { $0.dateAdded > $1.dateAdded }
            DispatchQueue.main.async { self.articles = sorted }
        }
    }

    /// Called by the Share Extension when the user shares a URL from
    /// Safari, and by the app itself if it ever needs to add one directly.
    /// De-duplicates by URL so re-sharing the same article doesn't create
    /// a second row with its own, separate reading-time record.
    @discardableResult
    func addArticle(url: URL, title: String) -> Article {
        queue.sync {
            var current = loadRaw()
            if let existing = current.first(where: { $0.url == url }) {
                return existing
            }
            let article = Article(url: url, title: title)
            current.append(article)
            save(current)
            DispatchQueue.main.async { self.articles = current.sorted { $0.dateAdded > $1.dateAdded } }
            return article
        }
    }

    func deleteArticle(_ article: Article) {
        queue.sync {
            var current = loadRaw()
            current.removeAll { $0.id == article.id }
            save(current)
            DispatchQueue.main.async { self.articles = current.sorted { $0.dateAdded > $1.dateAdded } }
        }
        ReadingTimeStore.shared.deleteRecord(for: article.id)
    }

    private func loadRaw() -> [Article] {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([Article].self, from: data) else {
            return []
        }
        return decoded
    }

    private func save(_ articles: [Article]) {
        guard let url = fileURL, let data = try? JSONEncoder().encode(articles) else { return }
        let tmp = url.appendingPathExtension("tmp")
        try? data.write(to: tmp, options: .atomic)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try? FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } else {
            try? FileManager.default.moveItem(at: tmp, to: url)
        }
    }
}
