import Foundation

/// Reads the bot's inbox files, validates them, and hands accepted edits to an injected applier. No AppModel dependency.
public final class AgentInbox: @unchecked Sendable {
    private let root: URL, store: AgentStore, env: AgentInboxEnv, clock: @Sendable () -> Date, exporter: AgentExporter?
    private let fm = FileManager.default
    private let lock = NSLock()
    private var lastResultsBytes: Data?

    public init(root: URL, store: AgentStore, env: AgentInboxEnv, now: @escaping @Sendable () -> Date = { Date() }, exporter: AgentExporter? = nil) {
        self.root = root; self.store = store; self.env = env; self.clock = now; self.exporter = exporter }

    private var inboxDir: URL { root.appendingPathComponent("inbox", isDirectory: true) }
    private var doneDir: URL { inboxDir.appendingPathComponent("done", isDirectory: true) }
    private var rejectedDir: URL { inboxDir.appendingPathComponent("rejected", isDirectory: true) }
    private var resultsURL: URL { root.appendingPathComponent("outbox/results.json") }

    /// The bot can write inside the folder, so every subfolder is re-checked as a real directory (not a symlink) before each use.
    private func ensureDirs() -> Bool {
        do { for d in [inboxDir, doneDir, rejectedDir, resultsURL.deletingLastPathComponent()] { try AgentExporter.ensureRealDir(d, under: root, fm: fm) }; return true }
        catch { return false }
    }

    // MARK: scan

    @discardableResult
    public func scan(policy: AgentPolicy) -> [AgentResult] {
        lock.lock(); defer { lock.unlock() }
        guard ensureDirs() else { return [] }
        var out: [AgentResult] = []
        var refreshed = false
        func refresh() { if !refreshed { refreshed = true; env.onRefresh() } }

        let marker = inboxDir.appendingPathComponent("refresh")
        if fm.fileExists(atPath: marker.path) {
            refresh(); try? fm.removeItem(at: marker)
            out.append(finish(AgentResult(id: "refresh", status: .applied, at: clock())))
            log("refresh requested")
        }

        let urls = jsonFiles()
        for url in urls.prefix(AgentLimits.maxFilesPerScan) {
            let name = url.lastPathComponent, stem = url.deletingPathExtension().lastPathComponent
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size > AgentLimits.maxFileBytes {
                out.append(reject(stem, "too large", url)); continue
            }
            guard let data = try? Data(contentsOf: url) else { continue }   // vanished or unreadable; try again next pass
            switch Self.parse(data, fallbackID: stem) {
            case .failure(let f):
                // A file still being written reads as truncated JSON; give it a moment before rejecting.
                if let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, clock().timeIntervalSince(m) < 2 { continue }
                out.append(reject(f.id, f.reason.reason, url))
            case .success(let item):
                if store.hasHandled(item.id) { move(url, to: doneDir); continue }
                if item.op == .refresh {
                    refresh(); move(url, to: doneDir)
                    out.append(finish(AgentResult(id: item.id, status: .applied, at: clock()))); store.markHandled(item.id)
                    log("refresh requested (\(item.id))"); continue
                }
                let projects = env.projects()
                switch Self.validate(item, projects: projects, botNodeIDs: store.botNodeIDs, nodeExists: env.nodeExists, nodeProject: env.nodeProject) {
                case .failure(let r): out.append(reject(item.id, r.reason, url))
                case .success(let edit):
                    guard policy.writeEnabled else { out.append(reject(item.id, "write disabled", url)); continue }
                    let pname = edit.projectId.flatMap { id in projects.first { $0.id == id }?.name } ?? ""
                    if policy.approveFirst {
                        let summary = Self.summary(item, edit, projectName: pname)
                        store.addPending(AgentPendingItem(id: item.id, item: item, edit: edit, projectName: pname, summary: summary, receivedAt: clock()))
                        store.markHandled(item.id); move(url, to: doneDir)
                        out.append(finish(AgentResult(id: item.id, status: .pending, nodeId: edit.nodeId, at: clock())))
                        log("pending: \(summary) (\(item.id))")
                    } else {
                        // If the app could not apply it yet (scene not loaded), leave the file in place and try again next pass.
                        guard let r = applyNow(edit, itemID: item.id, summary: Self.summary(item, edit, projectName: pname)) else { continue }
                        out.append(r); move(url, to: doneDir)
                    }
                }
            }
        }
        writeResults()
        return out
    }

    // MARK: approval

    @discardableResult public func approve(_ pendingID: String) -> AgentResult? {
        lock.lock(); defer { lock.unlock() }
        let r = approveLocked(pendingID); writeResults(); return r
    }
    @discardableResult public func reject(_ pendingID: String) -> AgentResult? {
        lock.lock(); defer { lock.unlock() }
        let r = rejectLocked(pendingID); writeResults(); return r
    }
    @discardableResult public func approveAll() -> [AgentResult] {
        lock.lock(); defer { lock.unlock() }
        let r = store.pending.compactMap { approveLocked($0.id) }; writeResults(); return r
    }
    @discardableResult public func rejectAll() -> [AgentResult] {
        lock.lock(); defer { lock.unlock() }
        let r = store.pending.compactMap { rejectLocked($0.id) }; writeResults(); return r
    }

    private func approveLocked(_ id: String) -> AgentResult? {
        guard let p = store.pending.first(where: { $0.id == id }) else { return nil }
        switch Self.validate(p.item, projects: env.projects(), botNodeIDs: store.botNodeIDs, nodeExists: env.nodeExists, nodeProject: env.nodeProject) {
        case .failure(let r):
            store.removePending(id)
            log("rejected on approval: \(p.summary): \(r.reason)")
            return finish(AgentResult(id: id, status: .rejected, reason: r.reason, nodeId: p.edit.nodeId, at: clock()))
        case .success:
            // keep the edit resolved at queue time (same node id); if it can't be applied now it stays pending
            guard let r = applyNow(p.edit, itemID: id, summary: p.summary) else { return nil }
            store.removePending(id)
            return r
        }
    }
    private func rejectLocked(_ id: String) -> AgentResult? {
        guard let p = store.pending.first(where: { $0.id == id }) else { return nil }
        store.removePending(id)
        log("rejected by user: \(p.summary)")
        return finish(AgentResult(id: id, status: .rejected, reason: "rejected by user", nodeId: p.edit.nodeId, at: clock()))
    }

    // MARK: helpers

    private func applyNow(_ edit: NodeEdit, itemID: String, summary: String) -> AgentResult? {
        guard env.apply(edit) else { return nil }
        switch edit.op {
        case .add: store.addBotNode(edit.nodeId)
        case .delete: store.removeBotNode(edit.nodeId)
        case .update: break
        }
        store.markHandled(itemID)
        log("applied: \(summary) (\(itemID))")
        return finish(AgentResult(id: itemID, status: .applied, nodeId: edit.nodeId, at: clock()))
    }

    private func reject(_ id: String, _ reason: String, _ url: URL) -> AgentResult {
        move(url, to: rejectedDir)
        log("rejected \(id): \(reason)")
        // A malformed resend must not overwrite an earlier applied or pending result for the same id.
        if let prior = store.results.first(where: { $0.id == id }), prior.status != .rejected { return prior }
        return finish(AgentResult(id: id, status: .rejected, reason: reason, at: clock()))
    }

    private func finish(_ r: AgentResult) -> AgentResult { store.record(r); return r }
    private func log(_ s: String) { exporter?.appendActivity(s) }

    private func jsonFiles() -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        let all = (try? fm.contentsOfDirectory(at: inboxDir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let files = all.filter { $0.pathExtension.lowercased() == "json" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        func mtime(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return files.sorted { a, b in
            let x = a.lastPathComponent, y = b.lastPathComponent
            return x != y ? x < y : mtime(a) < mtime(b)
        }
    }

    private func move(_ url: URL, to dir: URL) {
        guard (try? AgentExporter.ensureRealDir(dir, under: root, fm: fm)) != nil else { try? fm.removeItem(at: url); return }
        var dest = dir.appendingPathComponent(url.lastPathComponent)
        if fm.fileExists(atPath: dest.path) { dest = dir.appendingPathComponent(String(UUID().uuidString.prefix(8)) + "-" + url.lastPathComponent) }
        do { try fm.moveItem(at: url, to: dest) } catch { try? fm.removeItem(at: url) }
    }

    private func writeResults() {
        struct File: Codable { var results: [AgentResult] }
        let e = SnapshotCoding.encoder; e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? e.encode(File(results: store.results)) else { return }
        if data == lastResultsBytes, fm.fileExists(atPath: resultsURL.path) { return }
        let tmp = resultsURL.deletingLastPathComponent().appendingPathComponent(".tmp-" + UUID().uuidString)
        do {
            try AgentExporter.ensureRealDir(resultsURL.deletingLastPathComponent(), under: root, fm: fm)
            try data.write(to: tmp)
            if fm.fileExists(atPath: resultsURL.path) { _ = try fm.replaceItemAt(resultsURL, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: resultsURL) }
            lastResultsBytes = data
        } catch { try? fm.removeItem(at: tmp) }
    }

    static func summary(_ item: AgentInboxItem, _ edit: NodeEdit, projectName: String) -> String {
        func q(_ s: String?) -> String { "'" + (s ?? "").replacingOccurrences(of: "\n", with: " ").prefix(80) + "'" }
        switch edit.op {
        case .add: return "Add \(edit.kind ?? "task") \(q(edit.text)) to \(projectName)"
        case .update:
            var bits: [String] = []
            if let t = edit.text { bits.append("text \(q(t))") }
            if let s = edit.status { bits.append("status \(s)") }
            if edit.detail != nil { bits.append("details") }
            if let k = edit.kind { bits.append("kind \(k)") }
            if let a = edit.area { bits.append("area \(a)") }
            return "Update \(edit.nodeId): " + bits.joined(separator: ", ")
        case .delete: return "Delete \(edit.nodeId)"
        }
    }

    // MARK: parsing + validation (pure)

    /// Lenient parse: only string fields count (the id may also be a number). Failure carries the best id available for the results file.
    public static func parse(_ data: Data, fallbackID: String) -> Result<AgentInboxItem, AgentParseFailure> {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .failure(AgentParseFailure(id: fallbackID, reason: AgentRejection("invalid JSON"))) }
        func str(_ k: String) -> String? { obj[k] as? String }
        var id = fallbackID
        if let s = obj["id"] as? String { id = s } else if let n = obj["id"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { id = n.stringValue }
        let given = obj["id"] != nil
        let cleanID = sanitize(id, multiline: false)
        if given, cleanID.isEmpty { return .failure(AgentParseFailure(id: fallbackID, reason: AgentRejection("missing id"))) }
        if cleanID.count > 128 { return .failure(AgentParseFailure(id: String(cleanID.prefix(128)), reason: AgentRejection("id too long"))) }
        guard !cleanID.isEmpty else { return .failure(AgentParseFailure(id: fallbackID, reason: AgentRejection("missing id"))) }
        guard let opStr = str("op"), let op = AgentInboxItem.Op(rawValue: opStr.lowercased()) else { return .failure(AgentParseFailure(id: cleanID, reason: AgentRejection("unknown op"))) }
        return .success(AgentInboxItem(id: cleanID, op: op, project: str("project"), nodeId: str("nodeId"), kind: str("kind"), text: str("text"),
                                       detail: str("detail"), status: str("status"), area: str("area"), tag: str("tag")))
    }

    static func sanitize(_ s: String, multiline: Bool) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if u == "\n" || u == "\r" || u == "\t" { if multiline { out.append(u == "\r" ? "\n" : u) } else { out.append(" ") } }
            else if u.properties.generalCategory == .control || u.properties.generalCategory == .format && u.value == 0x202E { continue }
            else { out.append(u) }
        }
        var r = String(out)
        if multiline { r = r.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return r.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func markedDetail(_ user: String?) -> String {
        var d = sanitize(user ?? "", multiline: true)
        while d.contains(AgentLimits.botMarker) { d = d.replacingOccurrences(of: AgentLimits.botMarker, with: "") }
        d = d.trimmingCharacters(in: .whitespacesAndNewlines)
        return d.isEmpty ? AgentLimits.botMarker : AgentLimits.botMarker + "\n" + d
    }

    public static func validate(_ item: AgentInboxItem, projects: [(id: String, name: String)], botNodeIDs: Set<String>, nodeExists: (String) -> Bool,
                                nodeProject: ((String) -> String?)? = nil) -> Result<NodeEdit, AgentRejection> {
        let id = item.id
        if id.isEmpty || id.count > 128 { return .failure(AgentRejection("invalid id")) }
        let allowedKinds: Set<String> = ["task", "note", "idea"], allowedStatus: Set<String> = ["open", "doing", "done"], allowedAreas: Set<String> = ["marketing", "product"]
        func clean(_ s: String?) -> String? { s.map { sanitize($0, multiline: false) } }
        let text = clean(item.text)
        let kind = clean(item.kind).flatMap { $0.isEmpty ? nil : $0.lowercased() }
        let status = clean(item.status).flatMap { $0.isEmpty ? nil : $0.lowercased() }
        let area = clean(item.area).flatMap { $0.isEmpty ? nil : $0.lowercased() }
        let tag = clean(item.tag).flatMap { $0.isEmpty ? nil : $0 }
        if let t = text, t.count > AgentLimits.maxTextChars { return .failure(AgentRejection("text too long")) }
        if let d = item.detail, d.count > AgentLimits.maxDetailChars { return .failure(AgentRejection("detail too long")) }
        if let k = kind, !allowedKinds.contains(k) { return .failure(AgentRejection("kind not allowed")) }
        if let s = status, !allowedStatus.contains(s) { return .failure(AgentRejection("invalid status")) }
        if let a = area, !allowedAreas.contains(a) { return .failure(AgentRejection("invalid area")) }
        if let t = tag, t.count > 60 { return .failure(AgentRejection("tag too long")) }

        switch item.op {
        case .refresh: return .failure(AgentRejection("refresh has no edit"))
        case .add:
            guard let ref = clean(item.project), !ref.isEmpty else { return .failure(AgentRejection("missing project")) }
            guard let t = text, !t.isEmpty else { return .failure(AgentRejection("missing text")) }
            let project: (id: String, name: String)
            if let byID = projects.first(where: { $0.id == ref }) { project = byID }
            else {
                let named = projects.filter { $0.name == ref }
                if named.count > 1 { return .failure(AgentRejection("ambiguous project name")) }
                guard let one = named.first else { return .failure(AgentRejection("unknown project")) }
                project = one
            }
            return .success(NodeEdit(id: id, op: .add, nodeId: "bot-" + UUID().uuidString, projectId: project.id, kind: kind ?? "task", text: t, status: "open",
                                     detail: markedDetail(item.detail), area: area, tag: tag))
        case .update, .delete:
            guard let nid = clean(item.nodeId), !nid.isEmpty else { return .failure(AgentRejection("missing nodeId")) }
            guard botNodeIDs.contains(nid) else { return .failure(AgentRejection(nodeExists(nid) ? "not created by \(AgentLimits.botName)" : "unknown node")) }
            guard nodeExists(nid) else { return .failure(AgentRejection("unknown node")) }
            if let lookup = nodeProject {   // writes to an excluded or hidden project are blocked even for the bot's own nodes
                guard let pid = lookup(nid), projects.contains(where: { $0.id == pid }) else { return .failure(AgentRejection("unknown node")) }
            }
            if item.op == .delete { return .success(NodeEdit(id: id, op: .delete, nodeId: nid)) }
            if let t = text, t.isEmpty { return .failure(AgentRejection("empty text")) }
            if text == nil, item.detail == nil, status == nil, kind == nil, area == nil { return .failure(AgentRejection("nothing to update")) }
            return .success(NodeEdit(id: id, op: .update, nodeId: nid, kind: kind, text: text, status: status,
                                     detail: item.detail == nil ? nil : markedDetail(item.detail), area: area))
        }
    }
}

public struct AgentParseFailure: Error, Equatable, Sendable { public var id: String; public var reason: AgentRejection }
