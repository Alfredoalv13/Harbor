import SwiftUI
import HarborConnectors
import HarborDesign
import HarborSync

struct Question: Decodable, Hashable {
    let text: String
    let sessionId: String
    let desktopId: String?
    let cwd: String
    let title: String
    let ts: String
    let file: String
    let branch: String?
}

struct Convo: Decodable, Hashable, Identifiable {
    let id: String
    let desktopId: String?
    let title: String
    let cwd: String
    let ts: String
    let msgs: Int
    let file: String
    let state: String
    let branch: String?
}

struct NodeItem: Decodable, Identifiable, Hashable {
    let id: String
    let projectId: String
    let kind: String      // task | idea | note | bug | question
    let text: String
    let status: String    // open | doing | done
    let detail: String?   // context for the task
    let area: String?     // nil = product work, "marketing"
    let tag: String?      // marketing category
}

struct LabelPrefs: Codable, Equatable {
    var mode = "smart"          // smart | all | attention | selected | off
    var size = 14.0
    var height = 1.0
    var style = "glass"         // glass | solid | outline | plain
    var tint = "dark"           // dark | light | amber | kind
    var opacity = 0.5
    var blur = 14.0
    var shape = "pill"          // pill | rounded | square
    var icons = true
    var depthScale = true
    var contrast = false
}

struct Project: Identifiable, Decodable, Hashable {
    let id: String
    var name: String
    let stage: String
    let kind: String
    let claude: Int
    let tasks: Int
    let prs: Int?     // nil = GitHub not connected
    let ci: String
    let dirty: Bool
    let staleDays: Int
    let commits: Int
    let commits30d: Int
    let sessions30d: Int
    let merged30d: Int
    let mrr: Int?     // nil = no revenue source connected
    let visitors: Int?
    let gist: String
    let last: String
    let now: String
    let next: String
    let prev: String
    let questions: [Question]
    let conversations: [Convo]
    let weeklyCommits: [Int]?
    let weeklyConvos: [Int]?
    let hasRepo: Bool?
    let lastActivityTs: String?
    let repo: String?
    let branch: String?
    let folder: String?
    let lastCommitTs: String?
    let lastSessionTs: String?

    var attention: Int { claude + (ci == "fail" ? 1 : 0) + (prs ?? 0) + (tasks > 0 ? 1 : 0) + (dirty ? 1 : 0) }
}

enum AppSection: String, CaseIterable, Identifiable {
    case home, landscape, apps, marketing, connections
    var id: String { rawValue }
    var title: String { switch self { case .home: "Home"; case .landscape: "Landscape"; case .apps: "Apps"; case .marketing: "Marketing"; case .connections: "Connections" } }
    var symbol: String { switch self { case .home: "house"; case .landscape: "water.waves"; case .apps: "square.grid.2x2"; case .marketing: "megaphone"; case .connections: "link" } }
}
enum SidebarMode: String { case full, rail, hidden }
enum DashTab: String, CaseIterable, Identifiable {
    case overview, code, revenue, traffic, conversations, tasks, marketing, changelog, product, pitch
    var id: String { rawValue }
    var title: String {
        switch self { case .changelog: "Change log"; case .product: "Product doc"; case .pitch: "Founder's pitch"; default: rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }
    /// These tabs show a web document that scrolls on its own, so the dashboard does not wrap them in a scroll view.
    var isDocument: Bool { self == .product || self == .pitch }
}
struct SourceInfo: Equatable { var status: String; var detail: String }
enum HomeCompare: String { case board, lines }
enum HomeTab: String { case compare, shipped }
enum HomeMetric: String { case chats, commits }

enum SceneView: String, CaseIterable, Identifiable {
    case archi, town, port
    var id: String { rawValue }
    var title: String {
        switch self { case .archi: "Archipelago"; case .town: "Small town"; case .port: "Container port" }
    }
    var symbol: String {
        switch self { case .archi: "water.waves"; case .town: "building.2"; case .port: "shippingbox" }
    }
}

/// App state. The scene is the source of truth for the project list; this mirrors it for native UI.
@MainActor
final class AppModel: ObservableObject {
    @Published var projects: [Project] = [] { didSet { notifier.projectsChanged(old: SampleScan.isSample(ids: oldValue.map(\.id)) ? [] : oldValue, new: projects); sync.requestPublish() } }
    @Published var selectedID: String? { didSet { if oldValue != selectedID { send("bc.select(\(selectedID.map { "'\($0)'" } ?? "null"))") } } }
    @Published var view: SceneView = .archi { didSet { if oldValue != view { send("bc.setView('\(view.rawValue)')") } } }
    @Published var hour: Double = 15 { didSet { send("bc.setHour(\(hour))") } }
    @Published var dayCycle = false { didSet { send("bc.setAuto(\(dayCycle))") } }
    @Published var orbit = false { didSet { send("bc.setOrbit(\(orbit))") } }
    @Published var effects = true { didSet { send("bc.setFx(\(effects))") } }
    @Published var nodes: [NodeItem] = [] { didSet { if nodes != oldValue { sync.requestPublish() } } }
    @Published var hidden: [String] = [] { didSet { if hidden != oldValue { sync.requestPublish() } } }
    @Published var removed: [String] = [] { didSet { if removed != oldValue { sync.requestPublish() } } }
    @Published var sceneReady = false
    /// Lifecycle tag the user picked per project (concept, building, launched, winding down, archived).
    @Published var lifecycle: [String: String] = (UserDefaults.standard.dictionary(forKey: "lifecycle") as? [String: String]) ?? [:] { didSet { UserDefaults.standard.set(lifecycle, forKey: "lifecycle") } }
    /// Manual order of the projects in the sidebar.
    /// Shared with the companion devices: whichever device set the order last wins (`orderStamp`).
    @Published var order: [String] = UserDefaults.standard.stringArray(forKey: "sidebar.order") ?? [] { didSet { UserDefaults.standard.set(order, forKey: "sidebar.order"); if order != oldValue { sync.requestPublish() } } }
    var orderStamp: Int { get { UserDefaults.standard.integer(forKey: "sidebar.orderStamp") } set { UserDefaults.standard.set(newValue, forKey: "sidebar.orderStamp") } }
    static let stages = ["concept", "building", "launched", "winding down", "archived"]
    func stage(of p: Project) -> String {
        if let s = lifecycle[p.id] { return s }
        switch p.stage { case "idea": return "concept"; case "shipped", "maintained": return "launched"; case "paused": return "winding down"; default: return "building" }
    }
    /// Visible projects in the user's order; anything not yet placed follows by need.
    var orderedProjects: [Project] {
        let vis = projects.filter { !hidden.contains($0.id) && !removed.contains($0.id) }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return vis.sorted { a, b in
            switch (rank[a.id], rank[b.id]) { case let (x?, y?): return x < y; case (.some, nil): return true; case (nil, .some): return false; default: return a.attention > b.attention }
        }
    }
    func moveProjects(from: IndexSet, to: Int) {
        var ids = orderedProjects.map(\.id); ids.move(fromOffsets: from, toOffset: to)
        orderStamp = OrderStamp.next(after: orderStamp); order = ids + order.filter { !ids.contains($0) }
    }
    /// Takes an order set on the another device if it is newer than the Mac's. Returns whether it changed anything.
    @discardableResult
    func applyPhoneOrder(_ ids: [String], stamp: Int) -> Bool {
        guard stamp > orderStamp else { return false }
        orderStamp = stamp; order = ids + order.filter { !ids.contains($0) }
        return true
    }
    @Published var section: AppSection = .home
    @Published var dashboardID: String?
    @Published var dashTab: DashTab = .overview
    @Published var metrics: [String: ProjectMetrics] = [:]
    @Published var sourceInfo: [String: SourceInfo] = [:]
    @Published var sidebarMode: SidebarMode = SidebarMode(rawValue: UserDefaults.standard.string(forKey: "sidebar.mode") ?? "") ?? .full { didSet { UserDefaults.standard.set(sidebarMode.rawValue, forKey: "sidebar.mode") } }
    @Published var homeCompare: HomeCompare = HomeCompare(rawValue: UserDefaults.standard.string(forKey: "home.compare") ?? "") ?? .board { didSet { UserDefaults.standard.set(homeCompare.rawValue, forKey: "home.compare") } }
    @Published var homeTab: HomeTab = HomeTab(rawValue: UserDefaults.standard.string(forKey: "home.tab") ?? "") ?? .compare { didSet { UserDefaults.standard.set(homeTab.rawValue, forKey: "home.tab") } }
    @Published var homeMetric: HomeMetric = HomeMetric(rawValue: UserDefaults.standard.string(forKey: "home.metric") ?? "") ?? .chats { didSet { UserDefaults.standard.set(homeMetric.rawValue, forKey: "home.metric") } }
    @Published var screenOpen = false // a full-window screen (dashboard, cards, connections) is showing in the web view
    @Published var labels = LabelPrefs() { didSet { if oldValue != labels, let d = try? JSONEncoder().encode(labels), let j = String(data: d, encoding: .utf8) { send("bc.setLabels(\(j))") } } }
    @Published var query = "" { didSet { if let d = try? JSONEncoder().encode(query), let j = String(data: d, encoding: .utf8) { send("bc.setQuery(\(j))") } } }
    @Published var filters: [String: Bool] = ["claude": true, "tasks": true, "pr": true, "ci": true, "dirty": true, "stale": true] {
        didSet { for (k, v) in filters where oldValue[k] != v { send("bc.setFilter('\(k)', \(v))") } }
    }

    let notifier = Notifier()
    let sync = SyncCoordinator()
    let agent = AgentBridge()
    let marketing = MarketingModel()
    let onboarding = OnboardingController()
    init() { onboarding.model = self; marketing.onChange = { [weak self] in self?.sync.requestPublish(after: 8) }; notifier.model = self; sync.model = self; agent.model = self; loadIcons(); sync.settingsChanged(); agent.settingsChanged() }
    func latestMetrics() -> [String: ProjectMetrics] { store.loadLatest() }

    weak var webView: WebViewHandle?
    var selected: Project? { projects.first { $0.id == selectedID } }

    /// Opens Terminal in the project folder and resumes the Claude Code conversation.
    func resume(sessionId: String, cwd: String) {
        // Session ids are UUIDs taken from transcript file names; refuse anything else and quote the rest.
        guard sessionId.range(of: "^[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil,
              FileManager.default.fileExists(atPath: cwd) else { return }
        func q(_ x: String) -> String { "'" + x.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let shell = "cd \(q(cwd)) && claude --resume \(q(sessionId))"
        let esc = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Terminal\"\nactivate\ndo script \"\(esc)\"\nend tell"
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
    }
    /// Opens the conversation in the Claude desktop app; without a desktop session it starts a new one in the project folder.
    func openInClaude(desktopId: String?, cwd: String) {
        var comps = URLComponents()
        comps.scheme = "claude"; comps.host = "code"
        if let id = desktopId, id.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil {
            comps.path = "/continue"; comps.queryItems = [URLQueryItem(name: "session", value: id)]
        } else {
            comps.path = "/new"; comps.queryItems = [URLQueryItem(name: "folder", value: cwd)]
        }
        if let url = comps.url { NSWorkspace.shared.open(url) }
    }
    private func js(_ x: String) -> String { (try? JSONEncoder().encode(x)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\"" }
    func addNode(project: String, text: String, kind: String, area: String? = nil, tag: String? = nil, id: String? = nil) {
        var extra: [String] = []
        if let id { extra.append("id: \(js(id))") }
        if let area { extra.append("area: \(js(area))") }
        if let tag { extra.append("tag: \(js(tag))") }
        send("bc.addNode(\(js(project)), \(js(text)), \(js(kind)), { \(extra.joined(separator: ", ")) })")
    }
    func setNode(_ id: String, status: String? = nil, kind: String? = nil, text: String? = nil, detail: String? = nil, area: String? = nil) {
        var parts: [String] = []
        if let t = text { parts.append("text: \(js(t))") }
        if let d = detail { parts.append("detail: \(js(d))") }
        if let s = status { parts.append("status: \(js(s))") }
        if let k = kind { parts.append("kind: \(js(k))") }
        if let a = area { parts.append(a == "product" ? "area: null" : "area: \(js(a))") }
        send("bc.setNode(\(js(id)), { \(parts.joined(separator: ", ")) })")
    }
    func deleteNode(_ id: String) { send("bc.deleteNode(\(js(id)))") }
    /// Applies one task or note change made on the companion.
    /// Returns false when the edit could not be applied (scene not loaded, project gone, node id already taken).
    @discardableResult
    func applyPhoneEdit(_ e: NodeEdit) -> Bool {
        guard webView != nil else { return false }
        switch e.op {
        case .add:
            guard let pid = e.projectId, projects.contains(where: { $0.id == pid }), let t = e.text, !nodes.contains(where: { $0.id == e.nodeId }) else { return false }
            addNode(project: pid, text: t, kind: e.kind ?? "task", area: e.area, tag: e.tag, id: e.nodeId)
            if let d = e.detail, !d.isEmpty { setNode(e.nodeId, detail: d) }
            if let s = e.status, s != "open" { setNode(e.nodeId, status: s) }
        case .update: setNode(e.nodeId, status: e.status, kind: e.kind, text: e.text, detail: e.detail, area: e.area)
        case .delete: deleteNode(e.nodeId)
        }
        return true
    }
    func hide(_ id: String) { send("bc.hide('\(id)')") }
    func unhide(_ id: String) { send("bc.unhide('\(id)')") }
    func removeProject(_ id: String) { send("bc.remove('\(id)')") }
    func restore(_ id: String) { send("bc.restore('\(id)')") }
    func reveal(file: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)]) }

    /// The page loads after the UI, so anything set before it was ready (view, time, labels) is pushed again here.
    func syncToScene(webView: SceneView) {
        if view != webView { send("bc.setView('\(view.rawValue)')") }
        send("bc.setHour(\(hour))"); send("bc.setAuto(\(dayCycle))")
        send("bc.setOrbit(\(orbit))"); send("bc.setFx(\(effects))")
        if let d = try? JSONEncoder().encode(labels), let j = String(data: d, encoding: .utf8) { send("bc.setLabels(\(j))") }
        for (k, v) in filters { send("bc.setFilter('\(k)', \(v))") }
    }

    func send(_ js: String) { webView?.run(js) }
    /// Home is native; the other sections are the web scene and screens.
    func go(_ s: AppSection) {
        section = s
        switch s {
        case .landscape: send("bc.closeScreen()")
        case .apps: dashboardID = nil
        default: break
        }
    }
    func cycleSidebar() { sidebarMode = ["full": SidebarMode.rail, "rail": .hidden, "hidden": .full][sidebarMode.rawValue] ?? .full }
    func openDashboard(_ id: String, tab: DashTab = .overview) { selectedID = id; dashboardID = id; dashTab = tab; section = .apps }
    func closeDashboard() { dashboardID = nil }
    func openWizard(_ step: String = "welcome") { wizard = step }
    func closeWizard() { wizard = nil; if config.wizardDone != true { config.wizardDone = true; config.save() } }
    // ---- mapping: owned by the Mac app now (mapping.json); the web page only supplied the first copy ----
    func loadMapping(fromWeb raw: Any?) {
        if let d = try? Data(contentsOf: AppPaths.mapping), let m = try? JSONDecoder().decode([String: ProjectMapping].self, from: d) { mapping = m; return }
        if let raw, let d = try? JSONSerialization.data(withJSONObject: raw), let m = try? JSONDecoder().decode([String: ProjectMapping].self, from: d) { mapping = m; saveMapping() }
    }
    func saveMapping() { if let d = try? JSONEncoder().encode(mapping) { try? d.write(to: AppPaths.mapping, options: .atomic) } }
    func setMapping(_ id: String, _ edit: (inout ProjectMapping) -> Void) {
        var m = mapping[id] ?? ProjectMapping(); let before = m; edit(&m)
        guard m != before else { return }
        mapping[id] = m; saveMapping(); refreshMetrics()
        if overridesJSON() != lastOverrides, !config.root.isEmpty { rescan(quiet: true) }
    }
    // ---- name and icon edits: the user's own, kept in Application Support and sent to the companion ---------------------
    func loadIcons() {
        var d: [String: Data] = [:]
        for f in (try? FileManager.default.contentsOfDirectory(at: AppPaths.icons, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "png" {
            if let data = try? Data(contentsOf: f) { d[f.deletingPathExtension().lastPathComponent] = data }
        }
        AppIconStore.shared.set(d)
    }
    func editApp(_ id: String, name: String, iconFile: URL?, resetIcon: Bool) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var names = ((try? Data(contentsOf: AppPaths.display)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }) ?? [:]
        if !clean.isEmpty { names[id] = clean; if let i = projects.firstIndex(where: { $0.id == id }) { projects[i].name = clean } }
        if let d = try? JSONEncoder().encode(names) { try? d.write(to: AppPaths.display, options: .atomic) }
        let file = AppPaths.icons.appendingPathComponent("\(id).png")
        if resetIcon { try? FileManager.default.removeItem(at: file) }
        else if let iconFile, let png = IconImport.png(from: iconFile) { try? png.write(to: file, options: .atomic) }
        loadIcons(); sync.requestPublish(after: 0.5)
        if !config.root.isEmpty { rescan(quiet: true) }
    }
    /// Stores the key, then checks it straight away so a paste gives visible feedback. False if the Keychain refused it.
    @discardableResult
    func saveKey(_ source: String, secret: String) -> Bool {
        let ok = Keychain.save(source, secret: secret); pushKeys(); pushSources()
        if ok { testSource(source); refreshMetrics() }
        return ok
    }
    func deleteKey(_ source: String) { Keychain.delete(source); pushKeys(); pushSources(); refreshMetrics() }
    func home() { selectedID = nil; send("bc.home()") }
    func openProject(_ id: String) { send("bc.openProject(\(js(id)))") }
    func openScreen(_ kind: String) { send("bc.openScreen(\(js(kind)))") }
    // ---- connectors: revenue and traffic, read-only, refreshed hourly and whenever a key or mapping changes ----
    private let store = MetricsStore()
    @Published var mapping: [String: ProjectMapping] = [:]
    @Published var config = SetupConfig.load()
    @Published var scanning = false
    @Published var scanError: String?
    @Published var refreshing = false
    @Published var wizard: String?
    var rescanQueued: (quiet: Bool, reload: Bool)?
    @Published var testing: Set<String> = []
    @Published var lemonProducts: [LemonSqueezyConnector.Product] = []
    @Published var lemonProductsError: String?
    func loadLemonProducts() {
        guard let key = Keychain.secret("lemonsqueezy") else { lemonProducts = []; return }
        Task { @MainActor in
            do { lemonProducts = try await LemonSqueezyConnector().products(secret: key); lemonProductsError = nil }
            catch { lemonProductsError = "Could not list your Lemon Squeezy products." }
        }
    }
    var ghAuthed = false
    @Published var testResults: [String: TestResult] = [:]
    var lastOverrides = ""
    var wizardOpen: Bool { wizard != nil }
    var reloadPending = false   // a new scan is in the page already; the 3D scene reloads when nothing is open on top of it
    private var refreshTimer: Timer?
    private var scanTimer: Timer?
    private var refreshTask: Task<Void, Never>?
    func pushMetrics(_ list: [ProjectMetrics]) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        metrics = Dictionary(list.map { ($0.projectId, $0) }, uniquingKeysWith: { a, _ in a })
        if let d = try? enc.encode(list), let s = String(data: d, encoding: .utf8) { send("bc.setMetrics(\(s))") }
    }
    func refreshMetrics() {
        refreshTask?.cancel(); refreshing = true
        let m = mapping, hub = ConnectorHub()
        refreshTask = Task { @MainActor in
            let fresh = await hub.refresh(m)
            if Task.isCancelled { return }
            var merged = store.loadLatest()
            for p in fresh { // keep the last good numbers when a refresh fails
                var n = p
                if n.revenue == nil, let old = merged[p.projectId]?.revenue, m[p.projectId]?.revenue != nil { n.revenue = old }
                if n.traffic == nil, let old = merged[p.projectId]?.traffic, m[p.projectId]?.traffic != nil { n.traffic = old }
                merged[p.projectId] = n
            }
            for id in merged.keys where m[id]?.revenue == nil && m[id]?.traffic == nil { merged[id] = nil } // unmapped projects drop their numbers
            store.saveLatest(merged); store.appendHistory(fresh, now: Date())
            pushMetrics(Array(merged.values)); if fresh.isEmpty { send("bc.setMetrics([])") }
            sync.requestPublish(); if !Task.isCancelled { refreshing = false }
        }
    }
    func startRefreshLoop() {
        refreshTimer?.invalidate(); scanTimer?.invalidate()
        // Background rescans keep badges, the menu bar count and alerts current. They update data in place and do not reload the scene.
        scanTimer = Timer.scheduledTimer(withTimeInterval: Prefs.scanInterval, repeats: true) { [weak self] _ in Task { @MainActor in self?.rescan(quiet: true, reload: false) } }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in Task { @MainActor in self?.refreshMetrics() } }
    }
    func pushKeys() { send("bc.setKeys(\((try? JSONSerialization.data(withJSONObject: Keychain.stored())).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"))") }

    func handle(_ message: [String: Any]) {
        switch message["type"] as? String {
        case "ready":
            let webView = SceneView(rawValue: message["view"] as? String ?? "") ?? .archi
            syncToScene(webView: webView)
            pushKeys()
            loadMapping(fromWeb: message["mapping"])
            if config.wizardDone != true && config.root.isEmpty { if !onboarding.autoStartIfFirstRun() { wizard = "welcome" } }   // first run: onboarding, else the plain wizard
            else if config.root.isEmpty { loadSampleIfEmpty() }
            pushMetrics(Array(store.loadLatest().values)); refreshMetrics(); startRefreshLoop()
            pushConfig(); detectGitHub(); pushSources(); if !config.root.isEmpty { rescan(quiet: true) }
            hidden = message["hidden"] as? [String] ?? []; removed = message["removed"] as? [String] ?? []
            if let raw = message["nodes"], let d = try? JSONSerialization.data(withJSONObject: raw), let list = try? JSONDecoder().decode([NodeItem].self, from: d) { nodes = list }
            if let raw = message["projects"], let data = try? JSONSerialization.data(withJSONObject: raw),
               let list = try? JSONDecoder().decode([Project].self, from: data) { projects = list }
        case "mapping": break   // the Mac app owns the mapping now
        case "refreshMetrics": refreshMetrics()
        case "testSource": if let s = message["source"] as? String { testSource(s) }
        case "rescan": rescan()
        case "chooseRoot": chooseRoot()
        case "setRoot": setRoot(root: message["root"] as? String ?? "", owners: message["owners"] as? String ?? "")
        case "ghLogin": ghLogin()
        case "revealProject": if let f = message["folder"] as? String { revealProject(folder: f) }
        case "saveKey":
            if let s = message["source"] as? String, let secret = message["secret"] as? String { Keychain.save(s, secret: secret); pushKeys(); pushSources(); refreshMetrics() }
        case "deleteKey":
            if let s = message["source"] as? String { Keychain.delete(s); pushKeys(); pushSources() }
        case "nodes":
            if let raw = message["nodes"], let d = try? JSONSerialization.data(withJSONObject: raw), let list = try? JSONDecoder().decode([NodeItem].self, from: d) { nodes = list }
        case "visibility":
            hidden = message["hidden"] as? [String] ?? []; removed = message["removed"] as? [String] ?? []
        case "wizard": break   // the setup wizard is native now
        case "projects":
            if let raw = message["projects"], let d = try? JSONSerialization.data(withJSONObject: raw), let list = try? JSONDecoder().decode([Project].self, from: d) { projects = list }
        case "screen":
            // The web screens are replaced by native ones: send the user to the native equivalent and close the web page.
            if let d = message["screen"] as? [String: Any], let kind = d["kind"] as? String {
                switch kind {
                case "project": openDashboard(d["id"] as? String ?? "", tab: DashTab(rawValue: d["tab"] as? String ?? "") ?? .overview)
                case "cards": go(.apps)
                default: section = .connections
                }
                send("bc.closeScreen()")
            }
            screenOpen = false; applyPendingReload()
        case "select": selectedID = message["id"] as? String
        case "view": if let v = SceneView(rawValue: message["view"] as? String ?? "") { view = v }
        case "sceneReady":
            sceneReady = message["ready"] as? Bool ?? false
            if sceneReady, let js = ProcessInfo.processInfo.environment["HB_JS"] { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.send(js) } } // debug: run script after load
            if sceneReady, let out = ProcessInfo.processInfo.environment["HB_SNAP"] {
                // Debug: save what the scene shows (works even when another app is in front), then quit.
                let delay = Double(ProcessInfo.processInfo.environment["HB_SNAP_DELAY"] ?? "8") ?? 8
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.webView?.snapshot(to: out) { if ProcessInfo.processInfo.environment["HB_SNAP_QUIT"] != nil { NSApp.terminate(nil) } } }
            }
            if sceneReady, let cam = ProcessInfo.processInfo.environment["HB_CAM"] { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.send("bc.camera(\(cam))") } }
        case "log": FileHandle.standardError.write(((message["msg"] as? String ?? "") + "\n").data(using: .utf8)!)
        default: break
        }
    }
}

protocol WebViewHandle: AnyObject { func reloadProjects(); func run(_ js: String); func snapshot(to path: String, then: @escaping () -> Void) }
