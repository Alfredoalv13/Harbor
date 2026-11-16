import Foundation
import CryptoKit

/// Writes the live, read-only mirror of the portfolio that an outside agent reads. Pure render functions are static; file IO is atomic and skips unchanged files.
public final class AgentExporter: @unchecked Sendable {
    public let root: URL
    private let clock: @Sendable () -> Date
    private let fm: FileManager
    private let lock = NSLock()
    private var cache: [String: String] = [:]   // relative path -> hash of content with the volatile timestamp normalized

    public init(root: URL, now: @escaping @Sendable () -> Date = { Date() }, fileManager: FileManager = .default) {
        self.root = root; self.clock = now; self.fm = fileManager }

    private var projectsDir: URL { root.appendingPathComponent("projects", isDirectory: true) }
    private var activityURL: URL { root.appendingPathComponent("activity.log") }

    // MARK: pure rendering

    public static func isStale(scannedAt: Date?, now: Date) -> Bool {
        guard let s = scannedAt else { return true }
        return now.timeIntervalSince(s) > AgentLimits.staleAfter
    }

    public static func sharedProjects(_ input: AgentExportInput) -> [ProjectSnapshot] {
        let hidden = Set(input.portfolio.hidden), removed = Set(input.portfolio.removed)
        return input.projects.filter { !hidden.contains($0.id) && !removed.contains($0.id) && !input.excludedProjectIDs.contains($0.id) }
    }

    /// Needing-the-owner count over the shared projects only, so excluded projects never leak through the total.
    static func urgentCount(_ shared: [ProjectSnapshot]) -> Int { shared.reduce(0) { $0 + $1.claudeQuestions + ($1.ci == "fail" ? 1 : 0) } }

    /// Makes `url` a real directory inside `root`: a symlink (or stray file) in its place is removed, and the resolved path must stay under root.
    static func ensureRealDir(_ url: URL, under root: URL, fm: FileManager = .default) throws {
        if let t = (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType, t != .typeDirectory { try fm.removeItem(at: url) }
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        let r = root.resolvingSymlinksInPath().path, p = url.resolvingSymlinksInPath().path
        guard p == r || p.hasPrefix(r.hasSuffix("/") ? r : r + "/") else { throw CocoaError(.fileWriteInvalidFileName) }
    }
    static func isRegularFile(_ url: URL, fm: FileManager = .default) -> Bool { (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeRegular }

    public static func slug(_ name: String, id: String) -> String { AgentText.slug(name, id: id) }
    public static func renderAgentsGuide(writeEnabled: Bool, approveFirst: Bool) -> String { AgentText.agentsGuide(writeEnabled: writeEnabled, approveFirst: approveFirst) }

    public static func renderSummary(_ input: AgentExportInput, now: Date) -> String { summary(input, now: now, stamp: now) }

    static func summary(_ input: AgentExportInput, now: Date, stamp: Date) -> String {
        let shared = sharedProjects(input)
        let rank = Dictionary(input.portfolio.attentionOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let ordered = shared.sorted { a, b in
            switch (rank[a.id], rank[b.id]) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default:
                if a.attention != b.attention { return a.attention > b.attention }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
        let scanned = input.portfolio.scannedAt
        let stale = isStale(scannedAt: scanned, now: now)
        var l: [String] = ["# Harbor summary", ""]
        l.append("Generated: \(AgentText.isoString(stamp))")
        l.append("Last scan: \(scanned.map(AgentText.isoString) ?? "never")")
        if stale { l.append(""); l.append("WARNING: STALE. The last scan is missing or older than \(Int(AgentLimits.staleAfter / 60)) minutes, so these numbers may be out of date. Ask for a refresh (see AGENTS.md).") }
        l.append("")
        let mode = !input.writeEnabled ? "read only" : input.approveFirst ? "write with owner approval" : "write enabled"
        l.append("Agent mode: \(mode). Waiting for approval: \(input.pendingCount).")
        l.append("Projects shared: \(ordered.count). Needing the owner now (questions plus failing CI): \(urgentCount(shared)).")
        l.append("")
        if ordered.isEmpty { l.append("No projects are shared right now.") }
        let nodes = Dictionary(grouping: input.portfolio.nodes, by: \.projectId)
        for (i, p) in ordered.enumerated() {
            l.append("## \(i + 1). \(p.name)")
            l.append("- Stage: \(p.stage). Attention score: \(p.attention). Id: \(p.id)")
            l.append("- Claude questions waiting: \(p.claudeQuestions)")
            if p.ci == "fail" { l.append("- CI is FAILING") }
            let open = (nodes[p.id] ?? []).filter { $0.status != "done" }
            if open.isEmpty { l.append("- Open tasks: none") }
            else {
                l.append("- Open tasks (\(open.count)):")
                for n in open {
                    let bot = input.botNodeIDs.contains(n.id) || (n.detail?.hasPrefix(AgentLimits.botMarker) ?? false)
                    l.append("  - [\(n.status)] \(n.kind): \(oneLine(n.text))\(bot ? " \(AgentLimits.botMarker)" : "") (id \(n.id))")
                }
            }
            if !p.now.isEmpty { l.append("- Now: \(oneLine(p.now))") }
            if !p.next.isEmpty { l.append("- Next: \(oneLine(p.next))") }
            l.append("")
        }
        return l.joined(separator: "\n")
    }
    private static func oneLine(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: " ") }

    public static func portfolioFile(_ input: AgentExportInput, now: Date) -> AgentPortfolioFile { portfolioFile(input, now: now, stamp: now) }

    static func portfolioFile(_ input: AgentExportInput, now: Date, stamp: Date) -> AgentPortfolioFile {
        let shared = sharedProjects(input), ids = Set(shared.map(\.id))
        var p = input.portfolio
        p.generatedAt = stamp
        p.attentionOrder = p.attentionOrder.filter { ids.contains($0) }
        p.nodes = p.nodes.filter { ids.contains($0.projectId) }
        p.manualOrder = nil; p.manualOrderStamp = nil; p.appliedEdits = nil
        p.urgentCount = urgentCount(shared)
        p.hidden = []; p.removed = []; p.macName = ""   // do not reveal excluded project ids or the computer name
        return AgentPortfolioFile(stale: isStale(scannedAt: input.portfolio.scannedAt, now: now), generatedAt: stamp, scannedAt: input.portfolio.scannedAt,
                                  writeEnabled: input.writeEnabled, approveFirst: input.approveFirst, pendingCount: input.pendingCount, portfolio: p,
                                  projectFiles: shared.map { projectPath($0) }.sorted())
    }

    static func projectPath(_ p: ProjectSnapshot) -> String { "projects/" + slug(p.name, id: p.id) + ".json" }

    public static func projectFile(_ p: ProjectSnapshot, input: AgentExportInput, now: Date) -> AgentProjectFile { projectFile(p, input: input, stamp: now) }

    static func projectFile(_ p: ProjectSnapshot, input: AgentExportInput, stamp: Date) -> AgentProjectFile {
        var q = p; q.icon = nil
        if !input.shareFinancials { q.revenue = nil; q.traffic = nil }
        let nodes = input.portfolio.nodes.filter { $0.projectId == p.id }.map { n in
            AgentProjectFile.Node(id: n.id, kind: n.kind, text: n.text, status: n.status, detail: n.detail, area: n.area, tag: n.tag,
                                  createdByBot: input.botNodeIDs.contains(n.id) || (n.detail?.hasPrefix(AgentLimits.botMarker) ?? false))
        }
        return AgentProjectFile(project: q, nodes: nodes, generatedAt: stamp)
    }

    private static var jsonEncoder: JSONEncoder {
        let e = SnapshotCoding.encoder; e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]; return e }

    // MARK: export

    @discardableResult
    public func export(_ input: AgentExportInput) throws -> AgentWriteResult {
        lock.lock(); defer { lock.unlock() }
        let now = clock(), epoch = Date(timeIntervalSince1970: 0)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for rel in ["projects", "inbox", "inbox/done", "inbox/rejected", "outbox"] {
            try Self.ensureRealDir(root.appendingPathComponent(rel, isDirectory: true), under: root, fm: fm)
        }
        struct Item { var rel: String; var bytes: Data; var norm: Data }
        var items: [Item] = []
        func text(_ s: String) -> Data { Data(s.utf8) }
        let guide = Self.renderAgentsGuide(writeEnabled: input.writeEnabled, approveFirst: input.approveFirst)
        items.append(Item(rel: "AGENTS.md", bytes: text(guide), norm: text(guide)))
        items.append(Item(rel: "SUMMARY.md", bytes: text(Self.summary(input, now: now, stamp: now)), norm: text(Self.summary(input, now: now, stamp: epoch))))
        let enc = Self.jsonEncoder
        items.append(Item(rel: "portfolio.json", bytes: try enc.encode(Self.portfolioFile(input, now: now, stamp: now)),
                          norm: try enc.encode(Self.portfolioFile(input, now: now, stamp: epoch))))
        let shared = Self.sharedProjects(input)
        for p in shared {
            items.append(Item(rel: Self.projectPath(p), bytes: try enc.encode(Self.projectFile(p, input: input, stamp: now)),
                              norm: try enc.encode(Self.projectFile(p, input: input, stamp: epoch))))
        }
        var written: [String] = [], unchanged: [String] = [], removed: [String] = []
        for it in items {
            let url = root.appendingPathComponent(it.rel)
            let h = Self.hash(it.norm)
            let exists = fm.fileExists(atPath: url.path)
            if exists, cache[it.rel] == h { unchanged.append(it.rel); continue }
            if exists, let cur = try? Data(contentsOf: url), cur == it.bytes { cache[it.rel] = h; unchanged.append(it.rel); continue }
            try atomicWrite(it.bytes, to: url)
            cache[it.rel] = h; written.append(it.rel)
        }
        // Orphans: project files no longer shared, plus leftover temp files.
        let keep = Set(shared.map { Self.projectPath($0) })
        for name in (try? fm.contentsOfDirectory(atPath: projectsDir.path)) ?? [] {
            let rel = "projects/" + name
            guard Self.isRegularFile(projectsDir.appendingPathComponent(name), fm: fm) else { continue }
            if name.hasPrefix(".tmp") || (name.hasSuffix(".json") && !keep.contains(rel)) {
                try? fm.removeItem(at: projectsDir.appendingPathComponent(name))
                cache[rel] = nil
                if !name.hasPrefix(".tmp") { removed.append(rel) }
            }
        }
        for name in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] where name.hasPrefix(".tmp") && Self.isRegularFile(root.appendingPathComponent(name), fm: fm) { try? fm.removeItem(at: root.appendingPathComponent(name)) }
        return AgentWriteResult(written: written, unchanged: unchanged, removed: removed.sorted(), at: now)
    }

    public func clearExport() throws {
        lock.lock(); defer { lock.unlock() }
        for n in ["AGENTS.md", "SUMMARY.md", "portfolio.json"] {
            let u = root.appendingPathComponent(n)
            if fm.fileExists(atPath: u.path) { try fm.removeItem(at: u) }
        }
        if (try? fm.attributesOfItem(atPath: projectsDir.path)) != nil { try fm.removeItem(at: projectsDir) }   // a symlink is removed as a link, never followed
        // Switching sharing off also clears the activity log and the results file (the inbox is left alone).
        for u in [activityURL, root.appendingPathComponent("outbox/results.json")] where (try? fm.attributesOfItem(atPath: u.path)) != nil { try? fm.removeItem(at: u) }
        cache.removeAll()
    }

    /// Writes through directory descriptors opened with O_NOFOLLOW, so a folder swapped for a symlink mid-write cannot redirect the file outside `root`.
    private func atomicWrite(_ data: Data, to url: URL) throws {
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard url.path.hasPrefix(prefix) else { throw CocoaError(.fileWriteInvalidFileName) }
        try Self.secureWrite(data, root: root, rel: String(url.path.dropFirst(prefix.count)))
    }

    static func secureWrite(_ data: Data, root: URL, rel: String) throws {
        var parts = rel.split(separator: "/").map(String.init)
        guard let name = parts.popLast(), !name.isEmpty, !parts.contains(".."), name != ".." else { throw CocoaError(.fileWriteInvalidFileName) }
        var dir = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard dir >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(dir) }
        for c in parts {
            let next = openat(dir, c, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard next >= 0 else { throw CocoaError(.fileWriteNoPermission) }
            close(dir); dir = next
        }
        let tmp = ".tmp-" + UUID().uuidString
        let fd = openat(dir, tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        var ok = true
        data.withUnsafeBytes { buf in
            var off = 0
            while off < buf.count {
                let n = write(fd, buf.baseAddress! + off, buf.count - off)
                if n <= 0 { ok = false; break }
                off += n
            }
        }
        if ok { ok = fsync(fd) == 0 }
        close(fd)
        if !ok || renameat(dir, tmp, dir, name) != 0 { unlinkat(dir, tmp, 0); throw CocoaError(.fileWriteUnknown) }   // rename replaces a link at `name`, never follows it
    }

    static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    // MARK: activity log

    /// The log is in a folder the bot can write to. Open it without following links and check the descriptor itself: a regular file, one link, owned by this user.
    private func readActivityText(dropIfNotRegular: Bool) -> String {
        let fd = open(activityURL.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)   // NONBLOCK so a FIFO planted here cannot hang the app
        if fd < 0 {
            if dropIfNotRegular, errno != ENOENT { unlink(activityURL.path) }   // removes a link itself, never its target
            return ""
        }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_nlink == 1, st.st_uid == getuid() else {
            close(fd)
            if dropIfNotRegular { unlink(activityURL.path) }
            return ""
        }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        return String(data: (try? h.readToEnd()) ?? Data(), encoding: .utf8) ?? ""
    }

    public func appendActivity(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let clean = line.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
            let existing = readActivityText(dropIfNotRegular: true)
            var lines = existing.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            lines.append(AgentText.isoString(clock()) + " " + clean)
            if lines.count > AgentLimits.activityMaxLines { lines.removeFirst(lines.count - AgentLimits.activityMaxLines) }
            try atomicWrite(Data((lines.joined(separator: "\n") + "\n").utf8), to: activityURL)
        } catch {}
    }

    public func recentActivity(limit: Int = 20) -> [AgentActivity] {
        lock.lock(); defer { lock.unlock() }
        let s = readActivityText(dropIfNotRegular: false)
        let lines = s.split(separator: "\n", omittingEmptySubsequences: true).suffix(max(0, limit))
        return lines.compactMap { l in
            guard let sp = l.firstIndex(of: " "), let d = AgentText.parseISO(String(l[..<sp])) else { return nil }
            return AgentActivity(at: d, text: String(l[l.index(after: sp)...]))
        }.reversed()
    }
}
