import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Serves files from the repository to the preview, so relative images, styles and scripts load.
private final class RepoSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "gitwolf-file"
    private let root: URL

    init(root: URL) { self.root = root.standardizedFileURL }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let relative = url.path.removingPercentEncoding ?? url.path
        let file = root.appendingPathComponent(relative).standardizedFileURL
        guard file.path.hasPrefix(root.path), let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        task.didReceive(URLResponse(url: url, mimeType: type, expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

struct PreviewView: NSViewRepresentable {
    let root: URL
    let path: String
    let text: String
    let theme: EditorTheme
    let onOpen: (String) -> Void

    private var isMarkdown: Bool { ["md", "markdown"].contains((path as NSString).pathExtension.lowercased()) }
    private var baseURL: URL {
        let dir = (path as NSString).deletingLastPathComponent
        var components = URLComponents()
        components.scheme = RepoSchemeHandler.scheme
        components.host = "repo"
        components.path = "/" + (dir.isEmpty ? "" : dir + "/")
        return components.url ?? URL(string: "\(RepoSchemeHandler.scheme)://repo/")!
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(RepoSchemeHandler(root: root), forURLScheme: RepoSchemeHandler.scheme)
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.onOpen = onOpen
        context.coordinator.base = baseURL
        let content = isMarkdown ? MarkdownRenderer.document(text, theme: theme) : text
        let key = "\(path)|\(theme.id)|\(content.hashValue)"
        guard context.coordinator.key != key else { return }
        context.coordinator.key = key
        view.loadHTMLString(content, baseURL: baseURL)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var key = ""
        var base: URL?
        var onOpen: (String) -> Void = { _ in }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType == .linkActivated, let url = action.request.url else { return decisionHandler(.allow) }
            if url.scheme == RepoSchemeHandler.scheme {
                var bare = URLComponents(url: url, resolvingAgainstBaseURL: false)
                bare?.fragment = nil
                if bare?.url == base { return decisionHandler(.allow) }
                let path = String((url.path.removingPercentEncoding ?? url.path).dropFirst())
                if ["md", "markdown", "html", "htm"].contains((path as NSString).pathExtension.lowercased()) { onOpen(path) }
            } else if ["http", "https", "mailto"].contains(url.scheme ?? "") {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}
