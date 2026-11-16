import SwiftUI
import HarborSync

/// Lock-protected copy of the app state the inbox reads from its @Sendable closures.
private final class AgentLookups: @unchecked Sendable {
    private let lock = NSLock()
    private var _projects: [(id: String, name: String)] = [], _nodes: [String: String] = [:]   // node id -> project id
    private var recent: [String: (project: String, at: Date)] = [:]   // bot adds the scene has not reported back yet
    private static let grace: TimeInterval = 30
    var projects: [(id: String, name: String)] { lock.lock(); defer { lock.unlock() }; return _projects }
    func hasNode(_ id: String) -> Bool { project(of: id) != nil }
    func project(of id: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let p = _nodes[id] { return p }
        if let r = recent[id], Date().timeIntervalSince(r.at) < Self.grace { return r.project }
        return nil
    }
    func set(projects: [(id: String, name: String)], nodes: [String: String]) {
        lock.lock(); _projects = projects; _nodes = nodes
        for id in nodes.keys { recent[id] = nil }
        recent = recent.filter { Date().timeIntervalSince($0.value.at) < Self.grace }
        lock.unlock()
    }
    func noted(_ e: NodeEdit) {
        lock.lock(); defer { lock.unlock() }
        switch e.op {
        case .add: if let p = e.projectId { recent[e.nodeId] = (p, Date()) }
        case .delete: recent[e.nodeId] = nil; _nodes[e.nodeId] = nil
        case .update: break
        }
    }
}

/// Glue between the app and the shared agent folder: writes the live export, watches the inbox, applies approved edits.
@MainActor
final class AgentBridge: ObservableObject {
    @Published var pending: [AgentPendingItem] = []
    @Published var activity: [AgentActivity] = []
    @Published var lastWritten: Date?
    @Published var status = ""
    weak var model: AppModel?

    private let exporter = AgentExporter(root: Prefs.agentRoot)
    private let store = AgentStore(url: AppPaths.support.appendingPathComponent("agent-state.json"))
    private let lookups = AgentLookups()
    private var inbox: AgentInbox?
    private var timer: Timer?
    private var pendingExport: Task<Void, Never>?
    private var lastExport = Date.distantPast

    var folderURL: URL { Prefs.agentRoot }
    var shareOn: Bool { UserDefaults.standard.bool(forKey: Prefs.agentShareEnabled) }
    func isBotNode(_ id: String) -> Bool { store.isBotNode(id) }

    private func makeInbox() -> AgentInbox {
        if let i = inbox { return i }
        let env = AgentInboxEnv(
            projects: { [lookups] in lookups.projects },
            nodeExists: { [lookups] in lookups.hasNode($0) },
            apply: { [weak self, lookups] e in
                // The inbox only runs on the main thread (timer tick or a button), so apply synchronously and report the real outcome.
                let ok = MainActor.assumeIsolated { self?.model?.sceneReady == true && self?.model?.applyPhoneEdit(e) == true }
                if ok { lookups.noted(e) }
                return ok },
            onRefresh: { [weak self] in Task { @MainActor in self?.model?.rescan(quiet: false, reload: true); self?.requestExport(after: 2) } },
            nodeProject: { [lookups] in lookups.project(of: $0) })
        let i = AgentInbox(root: Prefs.agentRoot, store: store, env: env, exporter: exporter)
        inbox = i; return i
    }

    /// Called on launch and whenever a toggle changes.
    func settingsChanged() {
        if shareOn {
            _ = makeInbox()
            exportNow()
            if timer == nil {
                let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
                RunLoop.main.add(t, forMode: .common); timer = t
            }
        } else {
            timer?.invalidate(); timer = nil
            pendingExport?.cancel()
            try? exporter.clearExport()
            lastWritten = nil; status = "Off"
        }
        refreshUI()
    }

    private func tick() {
        scanInbox()
        // The stale flag is time-based, so re-export every 5 minutes even with no change.
        if Date().timeIntervalSince(lastExport) > 300 { exportNow() }
    }

    func requestExport(after delay: TimeInterval = 2) {
        guard shareOn else { return }
        pendingExport?.cancel()
        pendingExport = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !Task.isCancelled { self?.exportNow() }
        }
    }

    func exportNow() {
        guard shareOn, let m = model else { return }
        guard let built = m.sync.currentSnapshots() else {
            // No projects left: don't leave stale data in the folder.
            try? exporter.clearExport(); lastWritten = nil; status = "No projects to share"; refreshUI(); return
        }
        refreshLookups()
        let input = AgentExportInput(projects: built.projects, portfolio: built.portfolio, excludedProjectIDs: Set(Prefs.agentExcludedIDs), botNodeIDs: store.botNodeIDs,
                                     writeEnabled: writeOn, approveFirst: Prefs.approveFirstValue, pendingCount: store.pending.count, shareFinancials: UserDefaults.standard.bool(forKey: Prefs.agentShareFinancials))
        do { try exporter.export(input); lastWritten = Date(); lastExport = Date(); status = "Up to date" }
        catch { status = "Could not write the folder: \(error.localizedDescription)" }
        refreshUI()
    }

    private var writeOn: Bool { shareOn && UserDefaults.standard.bool(forKey: Prefs.agentWriteEnabled) }

    private func refreshLookups() {
        guard let m = model else { return }
        let off = Set(m.hidden).union(m.removed).union(Prefs.agentExcludedIDs)
        lookups.set(projects: m.projects.filter { !off.contains($0.id) }.map { ($0.id, $0.name) }, nodes: Dictionary(m.nodes.map { ($0.id, $0.projectId) }, uniquingKeysWith: { a, _ in a }))
    }

    func scanInbox() {
        guard shareOn, let m = model, m.sceneReady, !m.projects.isEmpty else { return }
        refreshLookups()
        let results = makeInbox().scan(policy: AgentPolicy(writeEnabled: writeOn, approveFirst: Prefs.approveFirstValue))
        if !results.isEmpty { refreshUI() }
        if results.contains(where: { $0.status == .applied }) { requestExport(after: 2) }
    }

    /// Approvals need the scene loaded and fresh lookups; otherwise the item stays pending.
    var canDecide: Bool { shareOn && model?.sceneReady == true }
    private func prepareDecision() -> Bool {
        guard canDecide else { status = "Open the Landscape view first; approvals wait until the app has loaded."; refreshUI(); return false }
        refreshLookups(); return true
    }
    func approve(_ id: String) { guard prepareDecision() else { return }; _ = makeInbox().approve(id); afterDecision() }
    func reject(_ id: String) { refreshLookups(); _ = makeInbox().reject(id); afterDecision() }
    func approveAll() { guard prepareDecision() else { return }; _ = makeInbox().approveAll(); afterDecision() }
    func rejectAll() { refreshLookups(); _ = makeInbox().rejectAll(); afterDecision() }
    private func afterDecision() { refreshUI(); requestExport(after: 2) }

    func refreshUI() {
        pending = store.pending
        activity = exporter.recentActivity(limit: 20)
    }
}

private extension Prefs {
    static var approveFirstValue: Bool { UserDefaults.standard.bool(forKey: agentApproveFirst) }
}
