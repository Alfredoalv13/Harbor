import SwiftUI
import CloudKit
import Security
import HarborConnectors
import HarborSync
import HarborMarketing
import HarborDesign

/// Turns the app's live data into the companion snapshot (pure, tested) ...
enum SnapshotBuilder {
    static func build(projects: [Project], metrics: [String: ProjectMetrics], nodes: [NodeItem], hidden: [String], removed: [String],
                      scannedAt: Date?, includeQuestionText: Bool, macName: String, appVersion: String, now: Date, appliedEdits: [String] = [], sharedOrder: [String] = [], orderStamp: Int = 0) -> (projects: [ProjectSnapshot], portfolio: PortfolioSnapshot) {
        let gone = Set(removed)
        let kept = projects.filter { !gone.contains($0.id) }
        let snaps = kept.map { p -> ProjectSnapshot in
            let m = metrics[p.id]
            return ProjectSnapshot(
                id: p.id, name: p.name, kind: p.kind, stage: p.stage, gist: p.gist, last: p.last, now: p.now, next: p.next,
                claudeQuestions: p.claude, tasks: p.tasks, prs: p.prs, ci: p.ci, dirty: p.dirty, staleDays: p.staleDays,
                commits30d: p.commits30d, sessions30d: p.sessions30d, merged30d: p.merged30d, attention: p.attention,
                questions: p.questions.map { QuestionSnapshot(id: SignalDiff.questionKey($0), text: includeQuestionText ? $0.text : nil, title: $0.title, branch: $0.branch, askedAt: $0.ts) },
                conversations: p.conversations.map { ConversationSnapshot(id: $0.id, title: $0.title, state: $0.state, messageCount: $0.msgs, updatedAt: $0.ts) },
                revenue: m?.revenue.map { r in RevenueSnapshot(currency: r.currency, mrr: r.mrr, subscribers: r.subscribers, newCustomers30d: r.newCustomers30d, churned30d: r.churned30d,
                                                              refunds30d: r.refunds30d, plans: r.plans.map { PlanShareSnapshot(name: $0.name, mrr: $0.mrr) }, weeklyRevenue: r.weeklyRevenue) },
                traffic: m?.traffic.map { t in TrafficSnapshot(visitors30d: t.visitors30d, visitorsPerDay: t.visitorsPerDay, weeklyVisitorsPerDay: t.weeklyVisitorsPerDay,
                                                              sources: t.sources.map { SourceShareSnapshot(name: $0.name, share: $0.share) }, bounceRate: t.bounceRate, avgVisitSeconds: t.avgVisitSeconds) },
                weeklyConvos: p.weeklyConvos, weeklyCommits: p.weeklyCommits, hasRepo: p.hasRepo, lastActivityAt: p.lastActivityTs, icon: AppIconStore.shared.data[p.id])
        }
        let off = Set(hidden).union(gone)
        let visible = kept.filter { !off.contains($0.id) }
        let visibleIDs = Set(visible.map(\.id))
        let order = visible.filter { $0.attention > 0 }.sorted { $0.attention > $1.attention }.map(\.id)
        let urgent = visible.reduce(0) { $0 + $1.claude + ($1.ci == "fail" ? 1 : 0) }
        let portfolio = PortfolioSnapshot(generatedAt: now, scannedAt: scannedAt, macName: macName, appVersion: appVersion, attentionOrder: order, urgentCount: urgent,
                                          hidden: hidden, removed: removed,
                                          nodes: nodes.map { NodeSnapshot(id: $0.id, projectId: $0.projectId, kind: $0.kind, text: $0.text, status: $0.status, detail: $0.detail, area: $0.area, tag: $0.tag) },
                                          appliedEdits: appliedEdits.isEmpty ? nil : appliedEdits,
                                          manualOrder: sharedOrder.filter { visibleIDs.contains($0) }, manualOrderStamp: orderStamp)
        return (snaps, portfolio)
    }
}

/// ... and publishes it to iCloud a few seconds after anything changes. Off by default; also needs a build signed with the iCloud entitlement.
@MainActor
final class SyncCoordinator: ObservableObject {
    @Published var status = "Off"
    @Published var lastPublished: Date?
    @Published var lastCounts: PublishResult?
    @Published var failed = false
    weak var model: AppModel?
    private var publisher: SnapshotPublisher?
    private var pending: Task<Void, Never>?

    static var available: Bool { CloudKitStore.isAvailable }
    var enabled: Bool { UserDefaults.standard.bool(forKey: Prefs.syncOn) && Self.available }

    // ---- edits from the companion ----
    private var inbox: Task<Void, Never>?
    private var editToken: Data?
    /// Ids of companion edits already applied, newest last. Kept so an edit is never applied twice, and published so the companion can drop it from its queue.
    private var appliedIDs: [String] = []
    private var stateLoaded = false
    private var inboxURL: URL { AppPaths.support.appendingPathComponent("edit-inbox-\(Self.environment).json") }
    private struct InboxState: Codable { var token: Data?; var applied: [String] }

    private func loadInbox() {
        guard !stateLoaded else { return }; stateLoaded = true
        if let d = try? Data(contentsOf: inboxURL), let s = try? JSONDecoder().decode(InboxState.self, from: d) { editToken = s.token; appliedIDs = s.applied }
    }
    private func saveInbox() { try? JSONEncoder().encode(InboxState(token: editToken, applied: Array(appliedIDs.suffix(500)))).write(to: inboxURL, options: .atomic) }

    /// Starts checking iCloud for task and note edits made on the another device. Cheap: it asks only for changes since the last check.
    private func startInbox() {
        guard inbox == nil else { return }
        inbox = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollEdits()
                try? await Task.sleep(nanoseconds: 20 * 1_000_000_000)
            }
        }
    }

    func pollEdits() async {
        guard enabled, let m = model, !m.projects.isEmpty else { return }
        loadInbox()
        do {
            let r = try await CloudKitStore().fetchEdits(since: editToken)
            var applied = Set(appliedIDs), any = false
            // Tasks and notes live in the scene page. With the window closed there is nothing to apply them to, so leave the token alone and try again on the next tick.
            guard m.webView != nil else { return }
            for e in r.batches.flatMap(\.edits).sorted(by: { $0.at < $1.at }) where !applied.contains(e.id) {
                m.applyPhoneEdit(e); appliedIDs.append(e.id); applied.insert(e.id); any = true
            }
            // The newest order any device set wins; one the Mac already has (or a newer one it set itself) is ignored.
            if let o = r.batches.filter({ $0.order != nil && $0.orderStamp != nil }).max(by: { $0.orderStamp! < $1.orderStamp! }), m.applyPhoneOrder(o.order!, stamp: o.orderStamp!) { any = true }
            editToken = r.token; saveInbox()
            if any { requestPublish(after: 2) }
        } catch { /* try again on the next tick */ }
    }

    func settingsChanged() {
        if enabled { startInbox(); startDocsWatch() }
        if !Self.available { status = "Needs a signed build with iCloud"; return }
        if !UserDefaults.standard.bool(forKey: Prefs.syncOn) { status = "Off"; return }
        requestPublish(after: 0.5)
    }

    func requestPublish(after delay: TimeInterval = 5) {
        if let m = model, SampleScan.isSample(ids: m.projects.map(\.id)) { return }   // sample data never leaves this Mac
        model?.agent.requestExport(after: max(delay, 2))
        guard enabled else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !Task.isCancelled { await self?.publishNow() }
        }
    }

    /// "Development" or "Production": the iCloud database this build writes to. Each has its own record of what was sent.
    static var environment: String {
        guard let task = SecTaskCreateFromSelf(nil),
              let v = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-environment" as CFString, nil) as? String else { return "Development" }
        return v
    }
    /// Sends everything again, for when the companion looks empty.
    func republishAll() {
        try? FileManager.default.removeItem(at: AppPaths.support.appendingPathComponent("sync-state-\(Self.environment).json"))
        publisher = nil; requestPublish(after: 0.2)
    }

    /// The Marketing hub's read-only copy for the companion. Nil when switched off in Settings.
    func currentMarketing() -> MarketingBlob? {
        guard UserDefaults.standard.bool(forKey: Prefs.syncMarketing), let m = model else { return nil }
        let snap = MarketingSnapshot.build(m.marketing.store.snapshot)
        guard let payload = try? snap.data(), let stable = try? snap.stableData() else { return nil }
        return MarketingBlob(payload: payload, stable: stable)
    }

    /// Change logs, product docs and pitches for the companion. Empty when the user turned them off in Settings.
    func currentDocs() -> [AppDocsSnapshot] {
        guard UserDefaults.standard.bool(forKey: Prefs.syncDocs), let m = model else { return [] }
        let gone = Set(m.removed)
        return AppDocsBuilder.build(projects: m.projects.filter { !gone.contains($0.id) }.map { ($0.id, $0.name) }, root: Prefs.agentRoot)
    }

    // ---- watching the agent folder ----
    private var docsWatch: Task<Void, Never>?
    private var docsStamp = ""
    /// Agents add log entries and docs while the app runs; notice that and republish so the companion stays current.
    private func startDocsWatch() {
        guard docsWatch == nil else { return }
        docsWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15 * 1_000_000_000)
                await self?.checkDocs()
            }
        }
    }
    private func checkDocs() {
        guard enabled else { return }
        let fm = FileManager.default, root = Prefs.agentRoot
        func stamp(_ u: URL) -> String { "\(((try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)" }
        var parts = [stamp(root.appendingPathComponent("worklog")), "\((try? fm.contentsOfDirectory(atPath: root.appendingPathComponent("worklog").path).count) ?? 0)"]
        let apps = root.appendingPathComponent("apps")
        for d in ((try? fm.contentsOfDirectory(atPath: apps.path)) ?? []).sorted() { parts.append(d + stamp(apps.appendingPathComponent(d + "/" + AppDocs.productFile)) + stamp(apps.appendingPathComponent(d + "/" + AppDocs.pitchFile))) }
        let s = parts.joined(separator: "|")
        if s != docsStamp { let first = docsStamp.isEmpty; docsStamp = s; if !first { requestPublish(after: 3) } }
    }

    /// The current companion snapshot; the iCloud publish and the agent folder both build from this.
    func currentSnapshots() -> (projects: [ProjectSnapshot], portfolio: PortfolioSnapshot)? {
        guard let m = model, !m.projects.isEmpty else { return nil }
        return SnapshotBuilder.build(
            projects: m.projects, metrics: m.latestMetrics(), nodes: m.nodes, hidden: m.hidden, removed: m.removed, scannedAt: m.config.scannedAt,
            includeQuestionText: UserDefaults.standard.bool(forKey: Prefs.syncQuestionText), macName: Host.current().localizedName ?? "This Mac",
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev", now: Date(), appliedEdits: appliedIDs,
            sharedOrder: m.orderedProjects.map(\.id), orderStamp: m.orderStamp)
    }

    func publishNow() async {
        guard enabled, let m = model, !m.projects.isEmpty else { return }
        if publisher == nil { publisher = SnapshotPublisher(store: CloudKitStore(), stateURL: AppPaths.support.appendingPathComponent("sync-state-\(Self.environment).json")) }
        guard let built = currentSnapshots() else { return }
        status = "Syncing…"
        do {
            let r = try await publisher!.publish(projects: built.projects, portfolio: built.portfolio, docs: currentDocs(), marketing: currentMarketing())
            lastCounts = r; lastPublished = Date(); failed = false; status = "Up to date"
        } catch {
            failed = true; status = Self.explain(error)
        }
    }

    static func errorDetail(_ e: Error) -> String {
        guard let ck = e as? CKError else { return "" }
        var text = " [\(ck.code.rawValue)] " + String(ck.localizedDescription.prefix(160))
        let inners = (ck.partialErrorsByItemID ?? [:]).values.compactMap { $0 as? CKError }.filter { $0.code != .batchRequestFailed }
        if let inner = inners.first { text += " / [\(inner.code.rawValue)] " + String(inner.localizedDescription.prefix(200)) }
        return text
    }

    static func explain(_ e: Error) -> String {
        let detail = errorDetail(e)
        switch (e as? CKError)?.code {
        case .notAuthenticated: return "Sign in to iCloud in System Settings, then try again."
        case .networkUnavailable, .networkFailure: return "No network. Will retry on the next change."
        case .quotaExceeded: return "Your iCloud storage is full."
        case .some: return "iCloud did not accept the update.\(detail)"
        case .none: return "Could not sync: \(e.localizedDescription)"
        }
    }
}
