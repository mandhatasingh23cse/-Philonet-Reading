import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// Entry point registered in Info.plist as NSExtensionPrincipalClass.
/// Extracts a URL (and, if available, a page title) from whatever Safari
/// hands to the share sheet, then lets the user confirm/edit the title
/// before writing it via the shared ArticleStore — which both this
/// extension and the main app read/write through the same App Group
/// container, so the article shows up in the list immediately next time
/// the app is opened (or live, if it's already running in the
/// background and observing ArticleStore).
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        extractSharedItem { [weak self] url, suggestedTitle in
            DispatchQueue.main.async {
                self?.presentShareUI(url: url, suggestedTitle: suggestedTitle)
            }
        }
    }

    private func presentShareUI(url: URL?, suggestedTitle: String) {
        let shareView = ShareView(
            url: url,
            suggestedTitle: suggestedTitle,
            onSave: { [weak self] title in
                guard let self, let url else { return }
                ArticleStore.shared.addArticle(url: url, title: title.isEmpty ? url.absoluteString : title)
                self.extensionContext?.completeRequest(returningItems: nil)
            },
            onCancel: { [weak self] in
                self?.extensionContext?.cancelRequest(withError: NSError(domain: "Philonet", code: 0))
            }
        )
        let hosting = UIHostingController(rootView: shareView)
        addChild(hosting)
        view.addSubview(hosting.view)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hosting.didMove(toParent: self)
    }

    private func extractSharedItem(completion: @escaping (URL?, String) -> Void) {
        guard let item = extensionContext?.inputItems.first as? NSExtensionItem,
              let attachment = item.attachments?.first else {
            completion(nil, "")
            return
        }

        if attachment.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            attachment.loadItem(forTypeIdentifier: UTType.url.identifier) { data, _ in
                let url = data as? URL
                completion(url, item.attributedContentText?.string ?? url?.host ?? "Untitled")
            }
        } else if attachment.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            attachment.loadItem(forTypeIdentifier: UTType.plainText.identifier) { data, _ in
                let text = data as? String
                let url = text.flatMap { URL(string: $0) }
                completion(url, item.attributedContentText?.string ?? "Untitled")
            }
        } else {
            completion(nil, "")
        }
    }
}
