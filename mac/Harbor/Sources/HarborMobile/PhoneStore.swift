import SwiftUI
import HarborSync
import CloudKit
import HarborDesign
import HarborMarketing

/// What survives between launches, so the app is useful with no network and an asleep Mac.
struct CachedState: Codable, Equatable {
    var projects: [ProjectSnapshot] = []
    var portfolio: PortfolioSnapshot?
    var token: Data?
    var lastSync: Date?
    var sample = false
    // Optional so a cache written by an older build still decodes.
    var outbox: [NodeEdit]?
    var deviceID: String?
    var pendingOrder: [String]?
    var pendingOrderStamp: Int?
    var docs: [AppDocsSnapshot]?
    var marketing: MarketingSnapshot?
}

@MainActor
public final class PhoneStore: ObservableObject {
    public enum SyncState: Equatable { case idle, syncing, failed(String) }

    @Published private(set) var projects: [ProjectSnapshot] = [] {
        didSet { AppIconStore.shared.set(Dictionary(projects.compactMap { p in p.icon.map { (p.id, $0) } }, uniquingKeysWith: { a, _ in a })) }
    }
    @Published private(set) var portfolio: PortfolioSnapshot?
    @Published private(set) var docs: [String: AppDocsSnapshot] = [:]   // by project id
    @Published private(set) var marketing: MarketingSnapshot?   // the Marketing hub, read only
    @Published private(set) var lastSync: Date?
    @Published private(set) var sample = false
    @Published private(set) var syncState: SyncState = .idle
    @Published private(set) var account: AccountState = .unknown

    private let source: PhoneSnapshotSource
    private let cacheURL: URL
    private var token: Data?
    @Published private(set) var outbox: [NodeEdit] = []
    /// An app order set here that the Mac has not confirmed yet.
    @Published private(set) var pendingOrder: [String]?
    private var pendingOrderStamp: Int?
    private var deviceID = UUID().uuidString
    private var pushing = false

    public init(source: PhoneSnapshotSource = CloudKitSnapshotSource(), cacheURL: URL? = nil) {
        self.source = source
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("HarborMobile", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheURL = cacheURL ?? dir.appendingPathComponent("state.json")
        if let d = try? Data(contentsOf: self.cacheURL), let c = try? SnapshotCoding.decoder.decode(CachedState.self, from: d) {
            projects = c.projects; portfolio = c.portfolio; token = c.token; lastSync = c.lastSync; sample = c.sample
            outbox = c.outbox ?? []; deviceID = c.deviceID ?? deviceID
            pendingOrder = c.pendingOrder; pendingOrderStamp = c.pendingOrderStamp
            marketing = c.marketing
            docs = Dictionary((c.docs ?? []).map { ($0.projectId, $0) }, uniquingKeysWith: { a, _ in a })
            if sample && marketing == nil { marketing = SampleMarketing.make() }   // sample data cached before Marketing existed
            if sample && docs.isEmpty { docs = Dictionary(SampleData.docs().map { ($0.projectId, $0) }, uniquingKeysWith: { a, _ in a }) }   // sample data cached by an older build
        }
    }

    // ---- derived ----
    var isPaired: Bool { portfolio != nil || sample }
    /// The Mac wrote data this app is too old to read.
    var needsUpdate: Bool { (portfolio?.minReader ?? 0) > SnapshotSchema.version }
    var visible: [ProjectSnapshot] {
        let off = Set(portfolio?.removed ?? [])
        return projects.filter { !off.contains($0.id) }
    }
    var hiddenIDs: Set<String> { Set(portfolio?.hidden ?? []) }
    /// Boxes that need the user, lifted first, ordered by the shared needs-you score. Hidden boxes stay out.
    var today: [ProjectSnapshot] {
        let hidden = hiddenIDs
        return visible.filter { !hidden.contains($0.id) }
            .filter { p in switch HarborCard.state(p.boxInput) { case .needsYou, .toReview: true; default: false } }
            .sorted { HarborCard.needsScore($0.boxInput) > HarborCard.needsScore($1.boxInput) }
    }
    /// Edits made here that the Mac has not confirmed yet.
    var syncPending: Bool { (!outbox.isEmpty || pendingOrder != nil) && !sample }
    /// The shared app order: this device's unconfirmed one if there is one, else the Mac's. Empty until anyone has set it.
    var manualOrder: [String] { pendingOrder ?? portfolio?.manualOrder ?? [] }
    /// `list` in the shared order. Anything the order does not mention follows, in the order given.
    func inManualOrder(_ list: [ProjectSnapshot]) -> [ProjectSnapshot] {
        let rank = Dictionary(manualOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return list.enumerated().sorted { a, b in
            switch (rank[a.element.id], rank[b.element.id]) { case let (x?, y?): return x < y; case (.some, nil): return true; case (nil, .some): return false; default: return a.offset < b.offset }
        }.map(\.element)
    }
    /// Moves one app in front of another (or to the end) and shares the new order with the Mac and the other devices.
    /// `shown` is the list the user sees; ids it leaves out (hidden apps) keep their place at the end.
    func moveProject(_ id: String, before target: String?, in shown: [ProjectSnapshot]) {
        var ids = shown.map(\.id)
        guard let from = ids.firstIndex(of: id), id != target else { return }
        ids.remove(at: from)
        if let t = target, let to = ids.firstIndex(of: t) { ids.insert(id, at: to) } else { ids.append(id) }
        let rest = inManualOrder(visible).map(\.id).filter { !ids.contains($0) }
        if ids + rest == manualOrder { return }
        pendingOrder = ids + rest
        pendingOrderStamp = OrderStamp.next(after: max(portfolio?.manualOrderStamp ?? 0, pendingOrderStamp ?? 0))
        save(); Task { await pushEdits() }
    }
    var urgentCount: Int { portfolio?.urgentCount ?? 0 }
    func project(_ id: String) -> ProjectSnapshot? { projects.first { $0.id == id } }
    func appDocs(_ id: String) -> AppDocsSnapshot? { docs[id] }
    /// The Mac's tasks and notes with this phone's unconfirmed edits laid over them, so a change shows at once and survives being offline.
    var allNodes: [NodeSnapshot] { Self.overlay(portfolio?.nodes ?? [], outbox) }
    func nodes(for id: String) -> [NodeSnapshot] { allNodes.filter { $0.projectId == id } }

    static func overlay(_ base: [NodeSnapshot], _ edits: [NodeEdit]) -> [NodeSnapshot] {
        var out = base
        for e in edits {
            switch e.op {
            case .add:
                guard !out.contains(where: { $0.id == e.nodeId }), let pid = e.projectId else { continue }
                out.append(NodeSnapshot(id: e.nodeId, projectId: pid, kind: e.kind ?? "task", text: e.text ?? "", status: e.status ?? "open", detail: e.detail, area: e.area, tag: e.tag))
            case .update:
                guard let i = out.firstIndex(where: { $0.id == e.nodeId }) else { continue }
                if let v = e.text { out[i].text = v }
                if let v = e.status { out[i].status = v }
                if let v = e.kind { out[i].kind = v }
                if let v = e.detail { out[i].detail = v }
                if let v = e.area { out[i].area = v == "product" ? nil : v }
            case .delete:
                out.removeAll { $0.id == e.nodeId }
            }
        }
        return out
    }

    // ---- editing tasks and notes ----
    @discardableResult
    func addNode(project: String, text: String, kind: String, area: String? = nil, tag: String? = nil) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return nil }
        let id = String(UUID().uuidString.prefix(8)).lowercased()
        queue(NodeEdit(op: .add, nodeId: id, projectId: project, kind: kind, text: t, status: "open", area: area, tag: tag)); return id
    }
    func setNode(_ id: String, status: String? = nil, kind: String? = nil, text: String? = nil, detail: String? = nil, area: String? = nil) {
        queue(NodeEdit(op: .update, nodeId: id, kind: kind, text: text, status: status, detail: detail, area: area))
    }
    func deleteNode(_ id: String) { queue(NodeEdit(op: .delete, nodeId: id)) }

    private func queue(_ e: NodeEdit) { outbox.append(e); save(); Task { await pushEdits() } }

    /// Writes the unconfirmed edits to this device's record. Safe to call any time; a failure leaves them queued for the next refresh.
    func pushEdits() async {
        guard !sample, !outbox.isEmpty || pendingOrder != nil, !pushing else { return }
        pushing = true; defer { pushing = false }
        var sent = outbox, order = pendingOrder, stamp = pendingOrderStamp
        while true {
            do { try await source.push(EditBatch(device: deviceID, edits: sent, order: order, orderStamp: stamp)) } catch { return }
            if outbox.count == sent.count && pendingOrderStamp == stamp { return }
            sent = outbox; order = pendingOrder; stamp = pendingOrderStamp   // more arrived while uploading
        }
    }

    /// Drops edits the Mac confirmed (their ids appear in the portfolio).
    private func prune() {
        let done = Set(portfolio?.appliedEdits ?? [])
        if !done.isEmpty { outbox.removeAll { done.contains($0.id) } }
        // The Mac has our order (or a newer one from another device): show its order from now on.
        if let s = pendingOrderStamp, let m = portfolio?.manualOrderStamp, m >= s { pendingOrder = nil; pendingOrderStamp = nil }
    }

    // ---- actions ----
    public func checkAccount() async { account = await source.account() }

    public func refresh() async {
        guard !sample else { return }
        syncState = .syncing
        do {
            apply(try await source.changes(since: token))
            lastSync = Date(); syncState = .idle; save()
            await pushEdits()
        } catch {
            // A refresh that was cancelled (pull to refresh interrupted, app moved to the background) is not a failure.
            if Task.isCancelled || error is CancellationError || (error as? CKError)?.code == .operationCancelled || (error as? URLError)?.code == .cancelled { syncState = .idle; return }
            // A token from another iCloud environment (a development build, then TestFlight) is rejected: start over once.
            if token != nil, let again = try? await source.changes(since: nil) {
                var c = again; c.reset = true; apply(c); lastSync = Date(); syncState = .idle; save(); return
            }
            let code = (error as? CKError).map { " (CloudKit \($0.code.rawValue))" } ?? ""
            syncState = .failed("Could not reach iCloud\(code). Showing what was last received.")
        }
    }

    func apply(_ c: SnapshotChanges) {
        var dict = c.reset ? [:] : Dictionary(projects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for p in c.projects { dict[p.id] = p }
        for id in c.deleted { dict[id] = nil }
        projects = dict.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        var dd = c.reset ? [:] : docs
        for d in c.docs { dd[d.projectId] = d }
        for id in c.deletedDocs { dd[id] = nil }
        if dd != docs { docs = dd }
        if let m = c.marketing.flatMap(MarketingSnapshot.decode) { marketing = m }
        if let p = c.portfolio { portfolio = p; prune() }
        if c.token != nil || c.reset { token = c.token }
    }

    public func useSampleData() {
        let s = SampleData.make()
        projects = s.projects; portfolio = s.portfolio; marketing = SampleMarketing.make(); docs = Dictionary(SampleData.docs().map { ($0.projectId, $0) }, uniquingKeysWith: { a, _ in a }); sample = true; token = nil; lastSync = Date(); syncState = .idle; save()
    }

    /// Clears everything and returns to onboarding.
    public func forgetMac() {
        projects = []; portfolio = nil; marketing = nil; docs = [:]; token = nil; lastSync = nil; sample = false; syncState = .idle; outbox = []; pendingOrder = nil; pendingOrderStamp = nil
        try? FileManager.default.removeItem(at: cacheURL)
    }

    private func save() {
        let c = CachedState(projects: projects, portfolio: portfolio, token: token, lastSync: lastSync, sample: sample, outbox: outbox, deviceID: deviceID, pendingOrder: pendingOrder, pendingOrderStamp: pendingOrderStamp, docs: Array(docs.values), marketing: marketing)
        if let d = try? SnapshotCoding.encoder.encode(c) { try? d.write(to: cacheURL, options: .atomic) }
    }
}
