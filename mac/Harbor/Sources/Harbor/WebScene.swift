import SwiftUI
import WebKit

/// Serves the built landscape bundle from disk under hb://app/ so ES modules load (file:// blocks them).
final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    let root: URL
    init(root: URL) { self.root = root }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        let file = root.appendingPathComponent(String(path.dropFirst()))
        guard file.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path), let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        let mime: String
        switch file.pathExtension {
        case "html": mime = "text/html"
        case "js": mime = "text/javascript"
        case "css": mime = "text/css"
        case "json": mime = "application/json"
        case "svg": mime = "image/svg+xml"
        case "png": mime = "image/png"
        case "woff2": mime = "font/woff2"
        default: mime = "application/octet-stream"
        }
        let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime, "Content-Length": "\(data.count)"])!
        task.didReceive(resp); task.didReceive(data); task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

struct WebScene: NSViewRepresentable {
    @ObservedObject var model: AppModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "hb")
        config.userContentController.addUserScript(Self.projectsScript())
        if let dist = Self.distURL() { config.setURLSchemeHandler(BundleSchemeHandler(root: dist), forURLScheme: "hb") }
        let view = WKWebView(frame: .zero, configuration: config)
        view.setValue(false, forKey: "drawsBackground")
        view.allowsMagnification = false
        view.navigationDelegate = context.coordinator
        view.isInspectable = true
        context.coordinator.attach(view)
        model.webView = context.coordinator
        if Self.distURL() != nil { view.load(URLRequest(url: URL(string: "hb://app/index.html" + (ProcessInfo.processInfo.environment["HB_QUERY"] ?? ""))!)) }
        else { view.loadHTMLString("<body style='font:15px -apple-system;padding:40px;color:#889'>Run <code>npm run build</code> in landscape/ first.</body>", baseURL: nil) }
        return view
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}

    /// The scan this Mac produced (empty list before the first scan), injected before the page runs so the scene never shows another machine's data.
    static func projectsScript() -> WKUserScript {
        let raw = (try? String(contentsOf: AppPaths.projectsJSON, encoding: .utf8)) ?? "[]"
        var json = raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") ? raw : "[]"
        if json.trimmingCharacters(in: .whitespacesAndNewlines) == "[]", AppModel.sampleWanted() { json = SampleScan.json }   // first launch: the fictional portfolio
        return WKUserScript(source: "window.__HB_PROJECTS__ = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    /// HB_DIST env var, else ../../../landscape/dist relative to the package, else next to the working directory.
    static func distURL() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["HB_DIST"] { candidates.append(URL(fileURLWithPath: env)) }
        if let res = Bundle.main.resourceURL { candidates.append(res.appendingPathComponent("dist")) }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        candidates += [cwd.appendingPathComponent("../../landscape/dist"), cwd.appendingPathComponent("landscape/dist"), cwd.appendingPathComponent("../landscape/dist")]
        return candidates.map { $0.standardizedFileURL }.first { fm.fileExists(atPath: $0.appendingPathComponent("index.html").path) }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WebViewHandle {
        let model: AppModel
        weak var web: WKWebView?
        init(model: AppModel) { self.model = model }
        func attach(_ w: WKWebView) { web = w }
        /// Links inside the page (GitHub, Stripe, claude://) open in the system, never inside the app's own view.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url, ["http", "https", "claude", "mailto"].contains(url.scheme ?? "") {
                NSWorkspace.shared.open(url); decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
        func reloadProjects() {
            guard let w = web else { return }
            w.configuration.userContentController.removeAllUserScripts()
            w.configuration.userContentController.addUserScript(WebScene.projectsScript())
            w.reload()
        }
        func run(_ js: String) { web?.evaluateJavaScript(js, completionHandler: nil) }
        func snapshot(to path: String, then: @escaping () -> Void) {
            web?.takeSnapshot(with: nil) { image, _ in
                if let img = image, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: path))
                }
                then()
            }
        }
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            Task { @MainActor in model.handle(body) }
        }
    }
}
