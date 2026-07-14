import SwiftUI

struct ArticleRowView: View {
    let article: Article
    let refreshTick: Date // forces re-render each second; value itself unused

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(article.title)
                .font(.headline)
                .lineLimit(2)
            Text(article.url.host ?? article.url.absoluteString)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 6) {
                Image(systemName: "clock")
                Text(formatted(ReadingTimeStore.shared.totalSeconds(for: article.id)))
            }
            .font(.caption)
            .foregroundStyle(.blue)
        }
        .padding(.vertical, 2)
    }

    private func formatted(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let m = total / 60
        let s = total % 60
        if m == 0 { return "\(s)s read" }
        return "\(m)m \(s)s read"
    }
}
