import SwiftUI

struct ShareView: View {
    let url: URL?
    let suggestedTitle: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var title: String

    init(url: URL?, suggestedTitle: String, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.url = url
        self.suggestedTitle = suggestedTitle
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: suggestedTitle)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let url {
                    Section("Article") {
                        Text(url.absoluteString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Section("Title") {
                        TextField("Title", text: $title)
                    }
                } else {
                    Text("No link found to save.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Save to Philonet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(title) }
                        .disabled(url == nil)
                }
            }
        }
    }
}
