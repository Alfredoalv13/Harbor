import XCTest
@testable import HarborSync

final class AgentExporterTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("agent-" + UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func proj(_ id: String, _ name: String, attention: Int = 0, q: Int = 0, ci: String = "ok") -> ProjectSnapshot {
        ProjectSnapshot(id: id, name: name, kind: "mac", stage: "building", gist: "g", last: "", now: "now-\(id)", next: "", claudeQuestions: q, tasks: 0, prs: nil, ci: ci,
                        dirty: false, staleDays: 0, commits30d: 0, sessions30d: 0, merged30d: 0, attention: attention, questions: [], conversations: [],
                        revenue: nil, traffic: nil, icon: Data([1, 2, 3]))
    }
    func input(_ ps: [ProjectSnapshot], order: [String] = [], scanned: Date? = nil, nodes: [NodeSnapshot] = [], hidden: [String] = [], removed: [String] = [],
               excluded: Set<String> = [], bot: Set<String> = []) -> AgentExportInput {
        let pf = PortfolioSnapshot(generatedAt: t0, scannedAt: scanned ?? t0, macName: "Mac", appVersion: "1", attentionOrder: order, urgentCount: 1, hidden: hidden, removed: removed, nodes: nodes,
                                   appliedEdits: ["e1"], manualOrder: ["a"], manualOrderStamp: 5)
        return AgentExportInput(projects: ps, portfolio: pf, excludedProjectIDs: excluded, botNodeIDs: bot, writeEnabled: true, approveFirst: true, pendingCount: 2)
    }
    func exporter(_ clock: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_800_000_000) }) -> AgentExporter { AgentExporter(root: dir, now: clock) }

    func testSummaryOrderingFollowsAttentionOrderThenAttentionThenName() {
        let i = input([proj("a", "Alpha", attention: 1), proj("b", "Bravo", attention: 9), proj("c", "Charlie", attention: 9), proj("d", "Delta", attention: 5)], order: ["d"])
        let s = AgentExporter.renderSummary(i, now: t0)
        let pos = ["Delta", "Bravo", "Charlie", "Alpha"].map { s.range(of: "## ")!.lowerBound < s.endIndex ? s.range(of: $0)!.lowerBound : s.startIndex }
        XCTAssertEqual(pos, pos.sorted())
    }

    func testStaleFlagAndWarning() {
        XCTAssertTrue(AgentExporter.isStale(scannedAt: nil, now: t0))
        XCTAssertFalse(AgentExporter.isStale(scannedAt: t0.addingTimeInterval(-60), now: t0))
        XCTAssertTrue(AgentExporter.isStale(scannedAt: t0.addingTimeInterval(-31 * 60), now: t0))
        let old = input([proj("a", "Alpha")], scanned: t0.addingTimeInterval(-3600))
        XCTAssertTrue(AgentExporter.renderSummary(old, now: t0).contains("STALE"))
        XCTAssertTrue(AgentExporter.portfolioFile(old, now: t0).stale)
        let fresh = input([proj("a", "Alpha")])
        XCTAssertFalse(AgentExporter.renderSummary(fresh, now: t0).contains("STALE"))
        XCTAssertFalse(AgentExporter.portfolioFile(fresh, now: t0).stale)
    }

    func testSummaryShowsQuestionsFailingCIAndOpenBotTasks() {
        let nodes = [NodeSnapshot(id: "n1", projectId: "a", kind: "task", text: "Open one", status: "open"),
                     NodeSnapshot(id: "n2", projectId: "a", kind: "task", text: "Done one", status: "done"),
                     NodeSnapshot(id: "bot-1", projectId: "a", kind: "idea", text: "Bot idea", status: "open")]
        let s = AgentExporter.renderSummary(input([proj("a", "Alpha", q: 3, ci: "fail")], nodes: nodes, bot: ["bot-1"]), now: t0)
        XCTAssertTrue(s.contains("questions waiting: 3")); XCTAssertTrue(s.contains("FAILING"))
        XCTAssertTrue(s.contains("Open one")); XCTAssertFalse(s.contains("Done one"))
        XCTAssertTrue(s.contains("Bot idea \(AgentLimits.botMarker)"))
    }

    func testExclusionsHiddenRemoved() {
        let i = input([proj("a", "Alpha"), proj("b", "Bravo"), proj("c", "Charlie"), proj("d", "Delta")], hidden: ["b"], removed: ["c"], excluded: ["d"])
        XCTAssertEqual(AgentExporter.sharedProjects(i).map(\.id), ["a"])
        let s = AgentExporter.renderSummary(i, now: t0)
        for n in ["Bravo", "Charlie", "Delta"] { XCTAssertFalse(s.contains(n)) }
    }

    func testPortfolioFileStripsExcludedNodesAndPrivateFields() {
        let nodes = [NodeSnapshot(id: "n1", projectId: "a", kind: "task", text: "keep", status: "open"), NodeSnapshot(id: "n2", projectId: "d", kind: "task", text: "drop", status: "open")]
        let f = AgentExporter.portfolioFile(input([proj("a", "Alpha"), proj("d", "Delta")], order: ["d", "a"], nodes: nodes, excluded: ["d"]), now: t0)
        XCTAssertEqual(f.portfolio.nodes.map(\.id), ["n1"]); XCTAssertEqual(f.portfolio.attentionOrder, ["a"])
        XCTAssertNil(f.portfolio.manualOrder); XCTAssertNil(f.portfolio.appliedEdits)
        XCTAssertEqual(f.projectFiles.count, 1)
    }

    func testProjectFileFlagsBotNodesAndDropsIcon() {
        let nodes = [NodeSnapshot(id: "n1", projectId: "a", kind: "task", text: "mine", status: "open"),
                     NodeSnapshot(id: "bot-1", projectId: "a", kind: "task", text: "bot", status: "open"),
                     NodeSnapshot(id: "x", projectId: "a", kind: "note", text: "marked", status: "open", detail: AgentLimits.botMarker + "\nhi")]
        let i = input([proj("a", "Alpha")], nodes: nodes, bot: ["bot-1"])
        let f = AgentExporter.projectFile(i.projects[0], input: i, now: t0)
        XCTAssertNil(f.project.icon)
        XCTAssertEqual(f.nodes.map(\.createdByBot), [false, true, true])
    }

    func testSlugIsAsciiStableAndPrefixedByID() {
        XCTAssertEqual(AgentExporter.slug("My App: Café!", id: "1a2b3c4d-9999"), "my-app-caf-1a2b3c4d")
        XCTAssertEqual(AgentExporter.slug("日本", id: "ab"), "project-ab")
        XCTAssertEqual(AgentExporter.slug("Foo", id: "id1"), AgentExporter.slug("Foo", id: "id1"))
    }

    func testExportWritesAllFilesAndRemovesOrphans() throws {
        let ex = exporter()
        let r = try ex.export(input([proj("a1111111", "Alpha"), proj("b2222222", "Bravo")]))
        XCTAssertEqual(Set(r.written), ["AGENTS.md", "SUMMARY.md", "portfolio.json", "projects/alpha-a1111111.json", "projects/bravo-b2222222.json"])
        for sub in ["inbox/done", "inbox/rejected", "outbox", "projects"] { XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(sub).path), sub) }
        // hide Bravo: its file goes away, a leftover temp file is cleaned up
        try Data().write(to: dir.appendingPathComponent("projects/.tmp-junk"))
        let r2 = try ex.export(input([proj("a1111111", "Alpha"), proj("b2222222", "Bravo")], hidden: ["b2222222"]))
        XCTAssertEqual(r2.removed, ["projects/bravo-b2222222.json"])
        let left = try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("projects").path)
        XCTAssertEqual(left, ["alpha-a1111111.json"])
    }

    func testHashSkipIgnoresTimestampButNotContent() throws {
        let clock = Box(t0)
        let ex = AgentExporter(root: dir, now: { clock.value })
        let i = input([proj("a1111111", "Alpha")])
        _ = try ex.export(i)
        clock.value = t0.addingTimeInterval(60)   // still fresh (scannedAt = t0)
        let r2 = try ex.export(i)
        XCTAssertTrue(r2.written.isEmpty, "only timestamps changed: \(r2.written)")
        XCTAssertEqual(r2.unchanged.count, 4)
        var changed = i; changed.projects[0].claudeQuestions = 4
        let r3 = try ex.export(changed)
        XCTAssertEqual(Set(r3.written), ["SUMMARY.md", "portfolio.json", "projects/alpha-a1111111.json"])   // portfolio.json carries the urgent count
        // staleness flipping is a content change
        clock.value = t0.addingTimeInterval(3600)
        let r4 = try ex.export(changed)
        XCTAssertTrue(r4.written.contains("portfolio.json")); XCTAssertTrue(r4.written.contains("SUMMARY.md"))
    }

    func testWriteLeavesNoTempFiles() throws {
        _ = try exporter().export(input([proj("a1111111", "Alpha")]))
        let all = FileManager.default.enumerator(atPath: dir.path)!.compactMap { $0 as? String }
        XCTAssertFalse(all.contains { $0.contains(".tmp") })
    }

    func testNoSecretsOrPathsInAnyFile() throws {
        _ = try exporter().export(input([proj("a1111111", "Alpha")], nodes: [NodeSnapshot(id: "n", projectId: "a1111111", kind: "task", text: "t", status: "open")]))
        let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey])!
        var n = 0
        for case let u as URL in e where (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            let s = try String(contentsOf: u, encoding: .utf8); n += 1
            for bad in ["/Users/", ".jsonl", "apiKey", "secret", "Secret"] { XCTAssertFalse(s.contains(bad), "\(u.lastPathComponent) contains \(bad)") }
        }
        XCTAssertGreaterThanOrEqual(n, 4)
    }

    func testClearExportKeepsInboxButClearsActivityAndResults() throws {
        let ex = exporter()
        _ = try ex.export(input([proj("a1111111", "Alpha")]))
        ex.appendActivity("hello")
        try ex.clearExport()
        let fm = FileManager.default
        for n in ["AGENTS.md", "SUMMARY.md", "portfolio.json", "projects"] { XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent(n).path), n) }
        for n in ["inbox", "outbox"] { XCTAssertTrue(fm.fileExists(atPath: dir.appendingPathComponent(n).path), n) }
        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent("activity.log").path))
        // a cleared export rewrites everything next time
        XCTAssertEqual(try ex.export(input([proj("a1111111", "Alpha")])).written.count, 4)
    }

    func testActivityLogAppendsAndTrims() {
        let ex = exporter()
        for i in 0..<(AgentLimits.activityMaxLines + 25) { ex.appendActivity("line \(i)") }
        let all = ex.recentActivity(limit: 10_000)
        XCTAssertEqual(all.count, AgentLimits.activityMaxLines)
        XCTAssertEqual(all.first?.text, "line \(AgentLimits.activityMaxLines + 24)")   // newest first
        XCTAssertEqual(ex.recentActivity(limit: 3).count, 3)
        XCTAssertEqual(all.first?.at, t0)
    }

    func testGuideReflectsMode() {
        XCTAssertTrue(AgentExporter.renderAgentsGuide(writeEnabled: false, approveFirst: true).contains("READ ONLY"))
        XCTAssertTrue(AgentExporter.renderAgentsGuide(writeEnabled: true, approveFirst: true).contains("WITH APPROVAL"))
        XCTAssertTrue(AgentExporter.renderAgentsGuide(writeEnabled: true, approveFirst: false).contains("applied right away"))
    }

    // MARK: hardening

    func testFinancialsAreOmittedUnlessEnabled() throws {
        var p = proj("a", "Alpha")
        p.revenue = RevenueSnapshot(currency: "USD", mrr: 123, subscribers: 4, newCustomers30d: 1, churned30d: 0, refunds30d: 0, plans: [], weeklyRevenue: [])
        p.traffic = TrafficSnapshot(visitors30d: 9, visitorsPerDay: 1, weeklyVisitorsPerDay: [], sources: [], bounceRate: nil, avgVisitSeconds: nil)
        var off = input([p]); off.shareFinancials = false
        XCTAssertNil(AgentExporter.projectFile(p, input: off, now: t0).project.revenue)
        XCTAssertNil(AgentExporter.projectFile(p, input: off, now: t0).project.traffic)
        var on = off; on.shareFinancials = true
        XCTAssertEqual(AgentExporter.projectFile(p, input: on, now: t0).project.revenue?.mrr, 123)
    }

    func testSymlinkedActivityLogIsNeverReadThrough() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let secret = fm.temporaryDirectory.appendingPathComponent("secret-" + UUID().uuidString)
        try "2026-01-01T00:00:00Z TOP SECRET\n".write(to: secret, atomically: true, encoding: .utf8)
        defer { try? fm.removeItem(at: secret) }
        try fm.createSymbolicLink(at: dir.appendingPathComponent("activity.log"), withDestinationURL: secret)
        let e = exporter()
        XCTAssertTrue(e.recentActivity().isEmpty)
        e.appendActivity("hello")
        let log = try String(contentsOf: dir.appendingPathComponent("activity.log"), encoding: .utf8)
        XCTAssertFalse(log.contains("TOP SECRET"))
        XCTAssertTrue(log.contains("hello"))
        XCTAssertEqual(try String(contentsOf: secret, encoding: .utf8), "2026-01-01T00:00:00Z TOP SECRET\n")   // target untouched
    }

    func testHardLinkedActivityLogIsNotRead() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let other = fm.temporaryDirectory.appendingPathComponent("hl-" + UUID().uuidString)
        try "2026-01-01T00:00:00Z LEAK\n".write(to: other, atomically: true, encoding: .utf8)
        defer { try? fm.removeItem(at: other) }
        try fm.linkItem(at: other, to: dir.appendingPathComponent("activity.log"))
        XCTAssertTrue(exporter().recentActivity().isEmpty)
    }

    func testFifoActivityLogDoesNotHang() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        XCTAssertEqual(mkfifo(dir.appendingPathComponent("activity.log").path, 0o644), 0)
        XCTAssertTrue(exporter().recentActivity().isEmpty)   // would block forever without O_NONBLOCK
    }

    func testWriteRefusesASymlinkedSubfolder() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let outside = fm.temporaryDirectory.appendingPathComponent("out-" + UUID().uuidString)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: outside) }
        try fm.createSymbolicLink(at: dir.appendingPathComponent("projects"), withDestinationURL: outside)
        XCTAssertThrowsError(try AgentExporter.secureWrite(Data("x".utf8), root: dir, rel: "projects/a.json"))
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: outside.path).isEmpty)
    }
}

final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }
