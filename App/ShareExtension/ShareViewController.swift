import UIKit
import UniformTypeIdentifiers

/// Hands whatever a maps app shared to the main app, which does the parsing.
final class ShareViewController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task {
            let text = await sharedText()
            #if APPSTORE
            offerPaste(text)
            #else
            var link = URLComponents()
            link.scheme = "easyturn"
            link.host = "go"
            link.queryItems = [URLQueryItem(name: "text", value: text)]
            if !text.isEmpty, let url = link.url { openApp(url) }
            extensionContext?.completeRequest(returningItems: nil)
            #endif
        }
    }

    private func sharedText() async -> String {
        var parts: [String] = []
        for case let item as NSExtensionItem in extensionContext?.inputItems ?? [] {
            if let text = item.attributedContentText?.string { parts.append(text) }
            for provider in item.attachments ?? [] {
                for type in [UTType.url, .plainText] where provider.hasItemConformingToTypeIdentifier(type.identifier) {
                    let value = try? await provider.loadItem(forTypeIdentifier: type.identifier)
                    if let url = value as? URL { parts.append(url.absoluteString) }
                    if let text = value as? String { parts.append(text) }
                }
            }
        }
        return parts.joined(separator: "\n")
    }

    #if APPSTORE
    /// Public API only: the place goes to the clipboard, and the rider opens the app and pastes it.
    private func offerPaste(_ text: String) {
        UIPasteboard.general.string = text
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "the app"
        let alert = UIAlertController(title: "Place Copied", message: "Open \(name), tap Where To? and paste it.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        present(alert, animated: true)
    }
    #else
    /// Share extensions have no official way to open their app. The application object is on the responder chain, but
    /// its `open` is hidden from extensions at compile time, so it is called by name.
    private func openApp(_ url: URL) {
        typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?) -> Void
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if current is UIApplication, current.responds(to: selector), let code = current.method(for: selector) {
                unsafeBitCast(code, to: Open.self)(current, selector, url as NSURL, [:], nil)
                return
            }
            responder = current.next
        }
    }
    #endif
}
