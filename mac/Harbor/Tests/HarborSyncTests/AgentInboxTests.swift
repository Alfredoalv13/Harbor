import XCTest
@testable import HarborSync

final class Recorder: @unchecked Sendable {
    private let l = NSLock()
    private var _edits: [NodeEdit] = [], _refresh = 0, _nodes: Set<String> = []
    var edits: [NodeEdit] { l.lock(); defer { l.unlock() }; return _edits }
    var refreshes: Int { l.lock(); defer { l.unlock() }; return _refresh }
    var nodes: Set<String> { get { l.lock(); defer { l.unlock() }; return _nodes } set { l.lock(); _nodes = newValue; l.unlock() } }
    func apply(_ e: NodeEdit) -> Bool {
        l.lock(); defer { l.unlock() }
        _edits.append(e)
        switch e.op { case .add: _nodes.insert(e.nodeId); case .delete: _nodes.remove(e.nodeId); case .update: break }
        return true
    }
    func refresh() { l.lock(); _refresh += 1; l.unlock() }
}

final class AgentInboxTests: XCTestCase {
    var dir: URL!, store: AgentStore!, rec: Recorder!, inbox: AgentInbox!, exporter: AgentExporter!
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let projects: [(id: String, name: String)] = [("p1", "Alpha"), ("p2", "Bravo")]
    let write = AgentPolicy(writeEnabled: true, approveFirst: false), approve = AgentPolicy(writeEnabled: true, approveFirst: true)

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("inbox-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("inbox"), withIntermediateDirectories: true)
        build(projects: projects)
    }
    func build(projects ps: [(id: String, name: String)], statePath: String = "state.json") {
        let t = t0, r = Recorder(); r.nodes = rec?.nodes ?? ["user-1"]
        rec = r
        store = AgentStore(url: dir.appendingPathComponent(statePath))
        exporter = AgentExporter(root: dir, now: { t })
        inbox = AgentInbox(root: dir, store: store, env: AgentInboxEnv(projects: { ps }, nodeExists: { r.nodes.contains($0) }, apply: { r.apply($0) }, onRefresh: { r.refresh() }), now: { t }, exporter: exporter)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    @discardableResult func drop(_ name: String, _ json: String) -> URL {
        let u = dir.appendingPathComponent("inbox/\(name)"); try! json.write(to: u, atomically: true, encoding: .utf8); return u
    }
    func exists(_ rel: String) -> Bool { FileManager.default.fileExists(atPath: dir.appendingPathComponent(rel).path) }
    func resultsFile() throws -> [[String: Any]] {
        let d = try Data(contentsOf: dir.appendingPathComponent("outbox/results.json"))
        return (try JSONSerialization.jsonObject(with: d) as! [String: Any])["results"] as! [[String: Any]]
    }
    func item(_ op: AgentInboxItem.Op, id: String = "i1", project: String? = nil, nodeId: String? = nil, text: String? = nil, status: String? = nil, kind: String? = nil, detail: String? = nil, area: String? = nil) -> AgentInboxItem {
        AgentInboxItem(id: id, op: op, project: project, nodeId: nodeId, kind: kind, text: text, detail: detail, status: status, area: area)
    }
    func validate(_ i: AgentInboxItem, bot: Set<String> = [], live: Set<String> = ["user-1", "bot-1"]) -> Result<NodeEdit, AgentRejection> {
        AgentInbox.validate(i, projects: projects, botNodeIDs: bot, nodeExists: { live.contains($0) })
    }
    func reason(_ r: Result<NodeEdit, AgentRejection>) -> String? { if case .failure(let e) = r { return e.reason }; return nil }

    // MARK: validation

    func testAddResolvesProjectByIDThenExactName() throws {
        let a = try validate(item(.add, project: "p1", text: "Hi")).get()
        XCTAssertEqual(a.projectId, "p1"); XCTAssertTrue(a.nodeId.hasPrefix("bot-")); XCTAssertEqual(a.kind, "task"); XCTAssertEqual(a.status, "open"); XCTAssertEqual(a.id, "i1")
        XCTAssertEqual(try validate(item(.add, project: "Bravo", text: "Hi")).get().projectId, "p2")
        XCTAssertEqual(reason(validate(item(.add, project: "bravo", text: "Hi"))), "unknown project")
        XCTAssertEqual(reason(validate(item(.add, text: "Hi"))), "missing project")
        let amb = AgentInbox.validate(item(.add, project: "Dup", text: "x"), projects: [("a", "Dup"), ("b", "Dup")], botNodeIDs: [], nodeExists: { _ in true })
        XCTAssertEqual(reason(amb), "ambiguous project name")
        // an id match wins over a name that happens to equal another project's id
        let tricky = AgentInbox.validate(item(.add, project: "p2", text: "x"), projects: [("p1", "p2"), ("p2", "Other")], botNodeIDs: [], nodeExists: { _ in true })
        XCTAssertEqual(try tricky.get().projectId, "p2")
    }

    func testAddFieldRules() throws {
        XCTAssertEqual(reason(validate(item(.add, project: "p1", text: "  "))), "missing text")
        XCTAssertEqual(reason(validate(item(.add, project: "p1", text: String(repeating: "x", count: 2001)))), "text too long")
        XCTAssertEqual(reason(validate(item(.add, project: "p1", text: "x", kind: "bug"))), "kind not allowed")
        XCTAssertEqual(reason(validate(item(.add, project: "p1", text: "x", kind: "question"))), "kind not allowed")
        XCTAssertEqual(try validate(item(.add, project: "p1", text: "x", kind: "Idea")).get().kind, "idea")
        XCTAssertEqual(reason(validate(item(.add, project: "p1", text: "x", area: "sales"))), "invalid area")
        XCTAssertEqual(try validate(item(.add, project: "p1", text: "x", area: "marketing")).get().area, "marketing")
        XCTAssertEqual(reason(validate(item(.add, project: "p1", text: "x", status: "weird"))), "invalid status")
        XCTAssertEqual(try validate(item(.add, project: "p1", text: "x", status: "done")).get().status, "open")   // add is always open
        XCTAssertEqual(reason(validate(item(.add, id: "", project: "p1", text: "x"))), "invalid id")
        XCTAssertEqual(reason(validate(item(.add, id: String(repeating: "i", count: 129), project: "p1", text: "x"))), "invalid id")
        XCTAssertEqual(reason(validate(item(.add, project: "p1", text: "x", detail: String(repeating: "d", count: 8001)))), "detail too long")
    }

    func testControlCharsStrippedAndMarkerAlwaysFirstLine() throws {
        let e = try validate(item(.add, project: "p1", text: "he\u{0007}llo\nworld", detail: "\(AgentLimits.botMarker)\nnote \(AgentLimits.botMarker) more\u{0000}")).get()
        XCTAssertEqual(e.text, "hello world")
        XCTAssertEqual(e.detail, "\(AgentLimits.botMarker)\nnote  more")
        XCTAssertEqual(try validate(item(.add, project: "p1", text: "x")).get().detail, AgentLimits.botMarker)
    }

    func testOwnership() throws {
        XCTAssertEqual(reason(validate(item(.update, nodeId: "user-1", text: "x"))), "not created by Grok Bot")
        XCTAssertEqual(reason(validate(item(.delete, nodeId: "user-1"))), "not created by Grok Bot")
        XCTAssertEqual(reason(validate(item(.update, nodeId: "ghost", text: "x"))), "unknown node")
        XCTAssertEqual(reason(validate(item(.update, nodeId: "bot-1", text: "x"), bot: ["bot-1"], live: ["user-1"])), "unknown node")  // bot node deleted by the user
        XCTAssertEqual(reason(validate(item(.update, nodeId: "bot-1"), bot: ["bot-1"])), "nothing to update")
        XCTAssertEqual(reason(validate(item(.update))), "missing nodeId")
        let u = try validate(item(.update, nodeId: "bot-1", status: "done", detail: "more"), bot: ["bot-1"]).get()
        XCTAssertEqual(u.op, .update); XCTAssertEqual(u.status, "done"); XCTAssertEqual(u.detail, "\(AgentLimits.botMarker)\nmore"); XCTAssertNil(u.text)
        XCTAssertEqual(reason(validate(item(.update, nodeId: "bot-1", kind: "bug"), bot: ["bot-1"])), "kind not allowed")
        XCTAssertEqual(try validate(item(.delete, nodeId: "bot-1"), bot: ["bot-1"]).get().op, .delete)
    }

    func testParseLenient() throws {
        let ok = AgentInbox.parse(Data(#"{"id":7,"op":"ADD","project":"Alpha","text":"x","extra":{"a":1},"kind":5}"#.utf8), fallbackID: "f")
        let it = try ok.get()
        XCTAssertEqual(it.id, "7"); XCTAssertEqual(it.op, .add); XCTAssertNil(it.kind)
        XCTAssertEqual((try? AgentInbox.parse(Data("[1]".utf8), fallbackID: "f").get()) == nil, true)
        if case .failure(let f) = AgentInbox.parse(Data(#"{"id":"z","op":"explode"}"#.utf8), fallbackID: "f") { XCTAssertEqual(f.id, "z"); XCTAssertEqual(f.reason.reason, "unknown op") } else { XCTFail() }
        if case .failure(let f) = AgentInbox.parse(Data(#"{"op":"add"}"#.utf8), fallbackID: "file-stem") { XCTFail("\(f)") }   // missing id falls back to the file name
    }

    // MARK: scan

    func testAppliesAddAndRecordsOwnershipAndResult() throws {
        drop("a.json", #"{"id":"req-1","op":"add","project":"Alpha","kind":"idea","text":"Ship it"}"#)
        let rs = inbox.scan(policy: write)
        XCTAssertEqual(rs.count, 1); XCTAssertEqual(rs[0].status, .applied)
        let e = try XCTUnwrap(rec.edits.first)
        XCTAssertEqual(e.id, "req-1"); XCTAssertEqual(e.projectId, "p1"); XCTAssertEqual(e.kind, "idea"); XCTAssertEqual(e.detail, AgentLimits.botMarker)
        XCTAssertEqual(rs[0].nodeId, e.nodeId); XCTAssertTrue(store.isBotNode(e.nodeId))
        XCTAssertFalse(exists("inbox/a.json")); XCTAssertTrue(exists("inbox/done/a.json"))
        let f = try resultsFile()
        XCTAssertEqual(f.count, 1); XCTAssertEqual(f[0]["id"] as? String, "req-1"); XCTAssertEqual(f[0]["status"] as? String, "applied"); XCTAssertEqual(f[0]["nodeId"] as? String, e.nodeId)
    }

    func testUpdateAndDeleteOnlyOwnNodes() throws {
        drop("1.json", #"{"id":"add","op":"add","project":"p1","text":"mine"}"#)
        inbox.scan(policy: write)
        let nid = try XCTUnwrap(rec.edits.first?.nodeId)
        drop("2.json", #"{"id":"upd","op":"update","nodeId":"\#(nid)","status":"done"}"#)
        drop("3.json", #"{"id":"bad","op":"delete","nodeId":"user-1"}"#)
        let rs = inbox.scan(policy: write)
        XCTAssertEqual(rs.map(\.status), [.applied, .rejected]); XCTAssertEqual(rs[1].reason, "not created by Grok Bot")
        XCTAssertTrue(exists("inbox/rejected/3.json"))
        XCTAssertEqual(rec.edits.map(\.op), [.add, .update])
        drop("4.json", #"{"id":"del","op":"delete","nodeId":"\#(nid)"}"#)
        inbox.scan(policy: write)
        XCTAssertFalse(store.isBotNode(nid)); XCTAssertEqual(rec.edits.last?.op, .delete)
    }

    func testIdempotentReplay() {
        let json = #"{"id":"same","op":"add","project":"p1","text":"once"}"#
        drop("a.json", json); inbox.scan(policy: write)
        drop("b.json", json); let rs = inbox.scan(policy: write)
        XCTAssertEqual(rec.edits.count, 1); XCTAssertTrue(rs.isEmpty)
        XCTAssertTrue(exists("inbox/done/b.json")); XCTAssertFalse(exists("inbox/b.json"))
        XCTAssertEqual(store.results.filter { $0.id == "same" }.count, 1)
    }

    func testIdempotencySurvivesRelaunch() {
        drop("a.json", #"{"id":"same","op":"add","project":"p1","text":"once"}"#); inbox.scan(policy: write)
        build(projects: projects)   // new store object reading the same state file
        drop("b.json", #"{"id":"same","op":"add","project":"p1","text":"once"}"#); inbox.scan(policy: write)
        XCTAssertTrue(rec.edits.isEmpty)   // fresh recorder after relaunch: nothing re-applied
        XCTAssertTrue(exists("inbox/done/b.json"))
    }

    func testWriteDisabledRejectsButRefreshStillWorks() throws {
        drop("a.json", #"{"id":"x","op":"add","project":"p1","text":"t"}"#)
        drop("b.json", #"{"id":"r","op":"refresh"}"#)
        let rs = inbox.scan(policy: AgentPolicy(writeEnabled: false, approveFirst: true))
        XCTAssertEqual(rs.map(\.status), [.rejected, .applied]); XCTAssertEqual(rs[0].reason, "write disabled")
        XCTAssertTrue(rec.edits.isEmpty); XCTAssertEqual(rec.refreshes, 1); XCTAssertTrue(exists("inbox/rejected/a.json"))
        // not marked handled: after the owner enables writing the bot can resend the same id
        drop("a2.json", #"{"id":"x","op":"add","project":"p1","text":"t"}"#); inbox.scan(policy: write)
        XCTAssertEqual(rec.edits.count, 1)
    }

    func testRefreshFileTriggersOnceAndIsDeleted() {
        drop("refresh", "")
        drop("z.json", #"{"id":"r2","op":"refresh"}"#)
        inbox.scan(policy: AgentPolicy(writeEnabled: false, approveFirst: true))
        XCTAssertEqual(rec.refreshes, 1)      // one rescan per pass, however many requests
        XCTAssertFalse(exists("inbox/refresh"))
        XCTAssertEqual(store.results.map(\.status), [.applied, .applied])
    }

    func testRejectionsAndFileMoves() throws {
        drop("big.json", #"{"id":"big","op":"add","project":"p1","text":"\#(String(repeating: "x", count: AgentLimits.maxFileBytes))"}"#)
        drop("junk.json", "not json")
        drop("noproj.json", #"{"id":"np","op":"add","project":"Nope","text":"t"}"#)
        drop("ignored.txt", "hi")
        let rs = inbox.scan(policy: write)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: rs.map { ($0.id, $0.reason ?? "") }), ["big": "too large", "junk": "invalid JSON", "np": "unknown project"])
        for n in ["big", "junk", "noproj"] { XCTAssertTrue(exists("inbox/rejected/\(n).json"), n) }
        XCTAssertTrue(exists("inbox/ignored.txt"))
        XCTAssertTrue(rec.edits.isEmpty)
        let f = try resultsFile(); XCTAssertEqual(f.count, 3); XCTAssertTrue(f.allSatisfy { $0["status"] as? String == "rejected" && $0["reason"] != nil })
    }

    func testProcessesInFileNameOrderAndCapsPerScan() {
        for i in 0..<(AgentLimits.maxFilesPerScan + 5) { drop(String(format: "f%03d.json", i), #"{"id":"id\#(i)","op":"add","project":"p1","text":"t\#(i)"}"#) }
        inbox.scan(policy: write)
        XCTAssertEqual(rec.edits.count, AgentLimits.maxFilesPerScan)
        XCTAssertEqual(rec.edits.first?.id, "id0"); XCTAssertEqual(rec.edits.last?.id, "id\(AgentLimits.maxFilesPerScan - 1)")
        inbox.scan(policy: write)
        XCTAssertEqual(rec.edits.count, AgentLimits.maxFilesPerScan + 5)
    }

    func testResultsFileOnlyRewrittenWhenChanged() throws {
        drop("a.json", #"{"id":"a","op":"add","project":"p1","text":"t"}"#); inbox.scan(policy: write)
        let url = dir.appendingPathComponent("outbox/results.json")
        let m1 = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as! Date
        Thread.sleep(forTimeInterval: 1.1)
        inbox.scan(policy: write)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as! Date, m1)
    }

    func testActivityLinesLogged() {
        drop("a.json", #"{"id":"a","op":"add","project":"p1","text":"t"}"#); drop("b.json", #"{"id":"b","op":"delete","nodeId":"user-1"}"#)
        inbox.scan(policy: write)
        let lines = exporter.recentActivity().map(\.text)
        XCTAssertTrue(lines.contains { $0.hasPrefix("applied: Add task 't' to Alpha") }); XCTAssertTrue(lines.contains { $0.contains("rejected b: not created by Grok Bot") })
    }

    // MARK: approve first

    func testApproveFirstQueuesThenApproves() throws {
        drop("a.json", #"{"id":"a","op":"add","project":"Alpha","text":"Write docs"}"#)
        let rs = inbox.scan(policy: approve)
        XCTAssertEqual(rs.map(\.status), [.pending]); XCTAssertTrue(rec.edits.isEmpty)
        XCTAssertTrue(exists("inbox/done/a.json"))
        let p = try XCTUnwrap(store.pending.first)
        XCTAssertEqual(p.summary, "Add task 'Write docs' to Alpha"); XCTAssertEqual(p.projectName, "Alpha")
        XCTAssertFalse(store.isBotNode(p.edit.nodeId))
        XCTAssertEqual(try resultsFile()[0]["status"] as? String, "pending")
        // a replay while pending does not queue twice
        drop("a2.json", #"{"id":"a","op":"add","project":"Alpha","text":"Write docs"}"#); inbox.scan(policy: approve)
        XCTAssertEqual(store.pending.count, 1)

        let r = try XCTUnwrap(inbox.approve("a"))
        XCTAssertEqual(r.status, .applied); XCTAssertEqual(rec.edits.map(\.id), ["a"]); XCTAssertEqual(rec.edits[0].nodeId, p.edit.nodeId)
        XCTAssertTrue(store.isBotNode(p.edit.nodeId)); XCTAssertTrue(store.pending.isEmpty)
        XCTAssertEqual(try resultsFile()[0]["status"] as? String, "applied")
        XCTAssertNil(inbox.approve("a"))   // already handled
        XCTAssertEqual(rec.edits.count, 1)
    }

    func testRejectAndBulkActions() throws {
        for i in 1...4 { drop("f\(i).json", #"{"id":"i\#(i)","op":"add","project":"p1","text":"t\#(i)"}"#) }
        inbox.scan(policy: approve)
        XCTAssertEqual(store.pending.count, 4)
        let r = try XCTUnwrap(inbox.reject("i1"))
        XCTAssertEqual(r.status, .rejected); XCTAssertEqual(r.reason, "rejected by user")
        XCTAssertEqual(inbox.approveAll().map(\.status), [.applied, .applied, .applied]); XCTAssertEqual(rec.edits.count, 3)
        XCTAssertTrue(store.pending.isEmpty)
        for i in 5...6 { drop("g\(i).json", #"{"id":"i\#(i)","op":"add","project":"p1","text":"t"}"#) }
        inbox.scan(policy: approve)
        XCTAssertEqual(inbox.rejectAll().count, 2); XCTAssertEqual(rec.edits.count, 3)
        XCTAssertEqual(Set(try resultsFile().compactMap { $0["status"] as? String }), ["applied", "rejected"])
    }

    func testApprovalRevalidatesProjectAndNode() throws {
        drop("a.json", #"{"id":"a","op":"add","project":"p1","text":"t"}"#); inbox.scan(policy: approve)
        build(projects: [("p2", "Bravo")])   // Alpha disappeared (hidden/removed) before approval; same state file keeps the pending item
        let r = try XCTUnwrap(inbox.approve("a"))
        XCTAssertEqual(r.status, .rejected); XCTAssertEqual(r.reason, "unknown project"); XCTAssertTrue(rec.edits.isEmpty); XCTAssertTrue(store.pending.isEmpty)
    }

    func testPendingSurvivesRelaunchAndWriteOffLeavesItPending() throws {
        drop("a.json", #"{"id":"a","op":"add","project":"p1","text":"t"}"#); inbox.scan(policy: approve)
        build(projects: projects)
        XCTAssertEqual(store.pending.count, 1)
        inbox.scan(policy: AgentPolicy(writeEnabled: false, approveFirst: true))
        XCTAssertEqual(store.pending.count, 1); XCTAssertTrue(rec.edits.isEmpty)
    }

    func testPendingUpdateAppliesToOwnNode() throws {
        drop("1.json", #"{"id":"add","op":"add","project":"p1","text":"mine"}"#); inbox.scan(policy: write)
        let nid = try XCTUnwrap(rec.edits.first?.nodeId)
        drop("2.json", #"{"id":"u","op":"update","nodeId":"\#(nid)","text":"renamed"}"#); inbox.scan(policy: approve)
        XCTAssertEqual(store.pending.first?.summary, "Update \(nid): text 'renamed'")
        XCTAssertEqual(inbox.approveAll().first?.status, .applied)
        XCTAssertEqual(rec.edits.last?.text, "renamed")
    }

    func testStoreCapsAndRoundTrips() {
        let s = AgentStore(url: dir.appendingPathComponent("s.json"))
        for i in 0..<(AgentLimits.resultsMax + 10) { s.record(AgentResult(id: "r\(i)", status: .applied, at: t0)) }
        s.record(AgentResult(id: "r\(AgentLimits.resultsMax + 9)", status: .rejected, reason: "x", at: t0))   // replaces, no duplicate
        XCTAssertEqual(s.results.count, AgentLimits.resultsMax); XCTAssertEqual(s.results.last?.status, .rejected)
        for i in 0..<1100 { s.markHandled("h\(i)") }
        XCTAssertFalse(s.hasHandled("h0")); XCTAssertTrue(s.hasHandled("h1099"))
        s.addBotNode("bot-z")
        let s2 = AgentStore(url: dir.appendingPathComponent("s.json"))
        XCTAssertTrue(s2.isBotNode("bot-z")); XCTAssertTrue(s2.hasHandled("h1099")); XCTAssertEqual(s2.results.count, AgentLimits.resultsMax)
        XCTAssertTrue(AgentStore(url: dir.appendingPathComponent("missing/none.json")).results.isEmpty)
    }
}
