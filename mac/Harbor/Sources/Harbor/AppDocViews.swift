import SwiftUI
import WebKit
import HarborDesign
import HarborSync

enum AppDocKind {
    case product, pitch
    var file: String { self == .product ? AppDocs.productFile : AppDocs.pitchFile }
    var title: String { self == .product ? "Product doc" : "Founder's pitch" }
    var symbol: String { self == .product ? "doc.text" : "person.wave.2" }
    var blurb: String {
        self == .product
            ? "The reference for the app: what it is, who it is for, every feature, how it works, tech stack, pricing, privacy and legal, status and roadmap. Agents read it to understand the app before they change it."
            : "Everything the founder needs to explain every feature, the pain point it solves, how it works and why it should exist instead of the alternatives: cheat sheet, pitches, Q&A, numbers, competition and risks."
    }
}

/// The product doc (Markdown) or founder's pitch (HTML) for one app, read from `~/Harbor Agent/apps/<app>/`.
struct AppDocTab: View {
    let p: Project; let kind: AppDocKind
    @State private var url: URL?
    @State private var modified: Date?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let url { bar(url); DocWeb(url: url, kind: kind, stamp: modified).id("\(url.path)-\(modified?.timeIntervalSince1970 ?? 0)")
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(HarborColor.line)) }
            else { ScrollView { empty } }
        }
        .task { while !Task.isCancelled { reload(); try? await Task.sleep(nanoseconds: 3_000_000_000) } }
    }

    private func reload() {
        let f = AppDocs.file(kind.file, in: AppDocs.folder(root: Prefs.agentRoot, name: p.name, id: p.id))
        let m = f.flatMap { (try? FileManager.default.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date }
        if f != url { url = f }
        if m != modified { modified = m }
    }

    private func bar(_ u: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: kind.symbol).foregroundStyle(HarborColor.accentText)
            Text(kind.title).font(HarborFont.display(17)).foregroundStyle(HarborColor.text)
            if let m = modified { Text("updated \(m.formatted(.relative(presentation: .named)))").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
            Spacer(minLength: 0)
            Button("Copy prompt") { copyToPasteboard(prompt); flash() }.buttonStyle(HarborButtonStyle(primary: false))
            if kind == .pitch { Button("Browser") { NSWorkspace.shared.open(u) }.buttonStyle(HarborButtonStyle(primary: false)) }
            Button("Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(HarborButtonStyle(primary: false))
            if copied { Text("Copied").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
        }.lineLimit(1)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: kind.symbol).font(.system(size: 26)).foregroundStyle(HarborColor.accentText)
            Text("No \(kind.title.lowercased()) for \(ChangeLog.shortName(p.name)) yet").font(HarborFont.display(17)).foregroundStyle(HarborColor.text)
            Text(kind.blurb).font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary).fixedSize(horizontal: false, vertical: true)
            Text("Copy the prompt, paste it into Claude Code in this app's project folder, and it writes the file to \(Prefs.agentRoot.lastPathComponent)/apps/\(ChangeLog.folderName(p.name))/\(kind.file). This tab shows it as soon as it exists.")
                .font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Copy prompt for Claude") { copyToPasteboard(prompt); flash() }.buttonStyle(HarborButtonStyle())
                Button("Show folder in Finder") { revealAgentFolder("apps/\(ChangeLog.folderName(p.name))") }.buttonStyle(HarborButtonStyle(primary: false))
                if copied { Text("Copied").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
            }
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous)).overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
    }

    private var prompt: String { kind == .product ? ChangeLogText.productPrompt(app: p.name) : ChangeLogText.pitchPrompt(app: p.name) }
    private func flash() { copied = true; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false } }
}

/// Shows a local document. The product doc is converted from Markdown and runs no scripts; the pitch is the user's own HTML file and keeps its scripts
/// (tabs, search) but has no bridge to the app and no network access, and every outside link opens in the default browser.
private struct DocWeb: NSViewRepresentable {
    let url: URL; let kind: AppDocKind; let stamp: Date?

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = kind == .pitch
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.navigationDelegate = context.coordinator
        v.setValue(false, forKey: "drawsBackground")
        if kind == .pitch {   // read as text and shown with a no-network policy; the pitch is one self-contained file, so it needs no file access
            v.loadHTMLString(DocSandbox.harden((try? String(contentsOf: url, encoding: .utf8)) ?? ""), baseURL: nil)
        } else {
            let md = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            v.loadHTMLString(MiniMarkdown.page(MiniMarkdown.html(md)), baseURL: nil)
        }
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let url: URL
        init(url: URL) { self.url = url }
        func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            switch DocSandbox.decide(url: action.request.url, userTappedLink: action.navigationType == .linkActivated) {
            case .allow: decisionHandler(.allow)
            case .openExternally: if let u = action.request.url { NSWorkspace.shared.open(u) }; decisionHandler(.cancel)
            case .cancel: decisionHandler(.cancel)
            }
        }
    }
}
