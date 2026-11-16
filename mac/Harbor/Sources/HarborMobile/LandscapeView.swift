#if os(iOS)
import SwiftUI
import WebKit
import HarborSync
import HarborDesign

/// Serves the built landscape bundle from the app under hb://app/ so ES modules load (file:// blocks them).
final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    let root: URL
    init(root: URL) { self.root = root }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        let file = root.appendingPathComponent(String(path.dropFirst()))
        guard file.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path), let data = try? Data(contentsOf: file) else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
        let mime: String
        switch file.pathExtension { case "html": mime = "text/html"; case "js": mime = "text/javascript"; case "css": mime = "text/css"; case "json": mime = "application/json"; case "svg": mime = "image/svg+xml"; case "png": mime = "image/png"; case "woff2": mime = "font/woff2"; default: mime = "application/octet-stream" }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime, "Content-Length": "\(data.count)"])!)
        task.didReceive(data); task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// What the scene tells the app: it is ready, a box was tapped, or it wants to open a dashboard.
@MainActor final class SceneState: ObservableObject {
    @Published var ready = false
    @Published var selectedID: String?
    weak var web: WKWebView?
    var onOpen: ((String) -> Void)?
    func run(_ js: String) { web?.evaluateJavaScript(js, completionHandler: nil) }
    func handle(_ m: [String: Any]) {
        switch m["type"] as? String {
        case "sceneReady":
            ready = m["ready"] as? Bool ?? false
            if ready { run("bc.setConfig({wizardDone:true,platform:'ios'})") }
        case "select": selectedID = m["id"] as? String
        case "screen":
            if let d = m["screen"] as? [String: Any], d["kind"] as? String == "project", let id = d["id"] as? String { run("bc.closeScreen()"); onOpen?(id) }
            else if m["screen"] is [String: Any] { run("bc.closeScreen()") }
        default: break
        }
    }
}

struct SceneWebView: UIViewRepresentable {
    let json: String
    let state: SceneState
    static var distURL: URL? { Bundle.main.resourceURL?.appendingPathComponent("dist") }

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(context.coordinator, name: "hb")
        cfg.userContentController.addUserScript(WKUserScript(source: "window.__HB_PROJECTS__ = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if let d = Self.distURL { cfg.setURLSchemeHandler(BundleSchemeHandler(root: d), forURLScheme: "hb") }
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.isOpaque = false; w.backgroundColor = .clear; w.scrollView.isScrollEnabled = false; w.scrollView.bounces = false; w.scrollView.contentInsetAdjustmentBehavior = .never
        w.isInspectable = true
        w.accessibilityLabel = "3D landscape of your apps. Use the Apps tab for a list."
        context.coordinator.lastJSON = json; state.web = w
        w.load(URLRequest(url: URL(string: "hb://app/index.html?embed")!))
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {
        guard context.coordinator.lastJSON != json else { return }
        context.coordinator.lastJSON = json
        w.configuration.userContentController.removeAllUserScripts()
        w.configuration.userContentController.addUserScript(WKUserScript(source: "window.__HB_PROJECTS__ = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        DispatchQueue.main.async { state.ready = false }
        w.reload()
    }
    final class Coordinator: NSObject, WKScriptMessageHandler {
        let state: SceneState; var lastJSON = ""
        init(state: SceneState) { self.state = state }
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            Task { @MainActor in state.handle(body) }
        }
    }
}

enum Lens: String, CaseIterable, Identifiable {
    case archi, town, port
    var id: String { rawValue }
    var title: String { switch self { case .archi: "Islands"; case .town: "Town"; case .port: "Port" } }
}
private let filterKeys: [(String, String, String)] = [("claude", "Claude is waiting", "bubble.left.fill"), ("tasks", "Unfinished tasks", "checklist"), ("pr", "Open pull requests", "arrow.triangle.pull"), ("ci", "CI failing", "bolt.fill"), ("dirty", "Uncommitted work", "pencil"), ("stale", "Gone quiet", "zzz")]

/// The Landscape tab: the same 3D scene as the Mac, with native controls on top.
struct LandscapeView: View {
    @ObservedObject var store: PhoneStore
    @StateObject private var scene = SceneState()
    @State private var path: [String] = []
    @State private var lens: Lens = .archi
    @State private var night = false
    @State private var filters: [String: Bool] = [:]
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var showAnyway = false

    private var json: String { SceneData.json(store.visible.filter { !store.hiddenIDs.contains($0.id) }) }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Color(red: 0.04, green: 0.08, blue: 0.11).ignoresSafeArea()
                if lowPower && !showAnyway { lowPowerCard }
                else if SceneWebView.distURL == nil { message("The 3D scene is not in this build.") }
                else {
                    SceneWebView(json: json, state: scene).ignoresSafeArea()
                    if !scene.ready { ProgressView("Building the landscape").tint(.white).foregroundStyle(.white).padding(20).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14)) }
                    controls
                    if let id = scene.selectedID, let p = store.project(id) { VStack { Spacer(); PeekCard(p: p, open: { path.append(p.id) }, close: { scene.run("bc.select(null)") }).frame(maxWidth: 520).padding(.horizontal, 14).padding(.bottom, 92) }.transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
            }
            .animation(.snappy(duration: 0.25), value: scene.selectedID)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { ProjectDetailView(store: store, id: $0) }
        }
        .onAppear { scene.onOpen = { path.append($0) } }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
    }

    private var controls: some View {
        VStack {
            HStack(spacing: 10) {
                Menu {
                    ForEach(filterKeys, id: \.0) { k in
                        Toggle(isOn: Binding(get: { filters[k.0] ?? true }, set: { filters[k.0] = $0; scene.run("bc.setFilter('\(k.0)', \($0))") })) { Label(k.1, systemImage: k.2) }
                    }
                } label: { glass(Image(systemName: "line.3.horizontal.decrease")) }.accessibilityLabel("Filter by signal")
                Picker("Lens", selection: $lens) { ForEach(Lens.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).padding(3).background(.ultraThinMaterial, in: Capsule())
                    .onChange(of: lens) { scene.run("bc.setView('\(lens.rawValue)')") }
                Button { night.toggle(); scene.run("bc.setHour(\(night ? 22 : 15))") } label: { glass(Image(systemName: night ? "moon.stars.fill" : "sun.max.fill")) }.accessibilityLabel(night ? "Switch to day" : "Switch to night")
            }.padding(.horizontal, 14).padding(.top, 6)
            HStack(spacing: 8) {
                chip("\(waiting) waiting", Brand.waiting, show: waiting > 0)
                chip("\(failing) CI", Brand.ci, show: failing > 0)
                Spacer()
                Button { scene.run("bc.home()") } label: { glass(Image(systemName: "scope")) }.accessibilityLabel("Reset camera")
            }.padding(.horizontal, 14)
            Spacer()
        }
    }
    private var waiting: Int { store.today.reduce(0) { $0 + $1.claudeQuestions } }
    private var failing: Int { store.today.filter { $0.ci == "fail" }.count }
    private func glass(_ icon: Image) -> some View { icon.font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44).background(.ultraThinMaterial, in: Circle()) }
    @ViewBuilder private func chip(_ t: String, _ c: Color, show: Bool) -> some View {
        if show { Text(t).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 12).frame(minHeight: 32).background(.ultraThinMaterial, in: Capsule()).overlay(Capsule().stroke(c, lineWidth: 1.5)) }
    }
    private var lowPowerCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "bolt.slash.fill").font(.system(size: 40)).foregroundStyle(Brand.waiting)
            Text("Low Power Mode is on").font(HarborFont.display(24)).foregroundStyle(.white)
            Text("The 3D landscape is paused to save battery. The Apps tab shows the same boxes as a list.").multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75))
            Button("Show it anyway") { showAnyway = true }.font(.system(size: 16, weight: .bold)).foregroundStyle(Brand.onAccent).padding(.horizontal, 22).frame(minHeight: 48).background(Brand.accent, in: Capsule())
        }.padding(32)
    }
    private func message(_ t: String) -> some View { Text(t).foregroundStyle(.white.opacity(0.8)).padding(32) }
}

/// The sheet that appears when a box is tapped in the scene: state, KPI, latest shipped and a way in.
struct PeekCard: View {
    let p: ProjectSnapshot; let open: () -> Void; let close: () -> Void
    var body: some View {
        let m = p.card
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                AppIconTile(id: p.id, symbol: m.symbol, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) { Circle().fill(m.state.color).frame(width: 7, height: 7); Text(m.state.label.uppercased()).font(HarborFont.mono(10.5, weight: .bold)).foregroundStyle(m.state.color).lineLimit(1) }
                    Text(p.name).font(HarborFont.display(19)).foregroundStyle(Brand.fg).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Brand.mute).frame(width: 44, height: 44) }.accessibilityLabel("Close")
            }
            if !m.chips.isEmpty { HStack(spacing: 6) { ForEach(Array(m.chips.enumerated()), id: \.offset) { _, c in SignalPill(c.text, color: c.kind.color) } } }
            HStack(spacing: 14) {
                if let k = m.kpis.first(where: { !$0.isConnectPrompt }) { VStack(alignment: .leading, spacing: 0) { Text(k.label.uppercased()).font(HarborFont.mono(9.5)).foregroundStyle(Brand.mute); Text(k.value).font(HarborFont.display(20)).foregroundStyle(Brand.fg) } }
                if let s = m.shipped { Text(s.text).font(.system(size: 12.5)).foregroundStyle(Brand.mute).lineLimit(2) }
                Spacer(minLength: 0)
            }
            Button(action: open) { Text("Open").font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(Brand.onAccent).background(Brand.accent, in: Capsule()) }
        }
        .padding(14).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Brand.line))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
    }
}
#endif
