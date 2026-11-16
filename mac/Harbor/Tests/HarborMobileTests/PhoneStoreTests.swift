import XCTest
import HarborSync
import HarborMarketing
@testable import HarborMobile

final class FakeSource: PhoneSnapshotSource, @unchecked Sendable {
    var batches: [SnapshotChanges] = [], error: Error?, tokens: [Data?] = []
    func account() async -> AccountState { .available }
    func changes(since token: Data?) async throws -> SnapshotChanges {
        tokens.append(token)
        if let e = error { throw e }
        return batches.isEmpty ? SnapshotChanges() : batches.removeFirst()
    }
}

@MainActor
final class PhoneStoreTests: XCTestCase {
    var url: URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json") }
    let sample = SampleData.make()

    func testRefreshAppliesChangesAndKeepsToken() async {
        let src = FakeSource(); let store = PhoneStore(source: src, cacheURL: url)
        XCTAssertFalse(store.isPaired)
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: sample.portfolio, token: Data([1]))]
        await store.refresh()
        XCTAssertTrue(store.isPaired); XCTAssertEqual(store.projects.count, 4)
        await store.refresh()
        XCTAssertEqual(src.tokens.last!, Data([1]))
    }

    func testMarketingArrivesAndSurvivesRelaunch() async throws {
        let u = url, src = FakeSource(); let store = PhoneStore(source: src, cacheURL: u)
        XCTAssertNil(store.marketing)
        let snap = SampleMarketing.make()
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: sample.portfolio, marketing: try snap.data(), token: Data([1]))]
        await store.refresh()
        XCTAssertEqual(store.marketing?.ideas.count, snap.ideas.count)
        XCTAssertEqual(PhoneStore(source: FakeSource(), cacheURL: u).marketing?.queue, snap.queue, "cached for offline use")
        src.batches = [SnapshotChanges(marketing: Data("not json".utf8))]   // a bad record never wipes the last good copy
        await store.refresh()
        XCTAssertEqual(store.marketing?.ideas.count, snap.ideas.count)
    }

    func testDocsArriveUpdateDeleteAndSurviveRelaunch() async {
        let u = url, src = FakeSource(); let store = PhoneStore(source: src, cacheURL: u)
        let ev = ChangeEvent(id: "e1", when: "2026-10-27T10:00:00Z", actor: "Claude", app: "Lumen", type: "fix", event: "Fixed")
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: sample.portfolio, docs: [AppDocsSnapshot(projectId: "lumen", changes: [ev], product: "# Doc")], token: Data([1]))]
        await store.refresh()
        XCTAssertEqual(store.appDocs("lumen")?.changes.map(\.id), ["e1"])
        XCTAssertNil(store.appDocs("tempo"))
        let again = PhoneStore(source: FakeSource(), cacheURL: u)
        XCTAssertEqual(again.appDocs("lumen")?.product, "# Doc", "cached for offline use")
        src.batches = [SnapshotChanges(docs: [AppDocsSnapshot(projectId: "lumen", changes: [ev], product: "# Doc 2")])]   // a later batch with no portfolio keeps the rest
        await store.refresh()
        XCTAssertEqual(store.appDocs("lumen")?.product, "# Doc 2"); XCTAssertEqual(store.projects.count, 4)
        src.batches = [SnapshotChanges(deletedDocs: ["lumen"])]
        await store.refresh()
        XCTAssertNil(store.appDocs("lumen"))
    }

    func testSampleDataHasDocsForTheSampleApp() {
        let store = PhoneStore(source: FakeSource(), cacheURL: url); store.useSampleData()
        XCTAssertFalse(store.appDocs("lumen")?.changes.isEmpty ?? true); XCTAssertNotNil(store.appDocs("lumen")?.product)
    }

    func testTodayLiftsWaitingAgentsFirstAndSkipsHiddenAndQuiet() async {
        let src = FakeSource(); let store = PhoneStore(source: src, cacheURL: url)
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: sample.portfolio)]
        await store.refresh()
        XCTAssertEqual(store.today.map(\.id), ["lumen", "tempo"])   // atlas is only uncommitted (all clear), voice is quiet
        var pf = sample.portfolio; pf.hidden = ["tempo"]
        let s2 = FakeSource(); let store2 = PhoneStore(source: s2, cacheURL: url)
        s2.batches = [SnapshotChanges(projects: sample.projects, portfolio: pf)]
        await store2.refresh()
        XCTAssertEqual(store2.today.map(\.id), ["lumen"])
    }

    func testDeletionsAndIncrementalUpdate() async {
        let src = FakeSource(); let store = PhoneStore(source: src, cacheURL: url)
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: sample.portfolio)]
        await store.refresh()
        var changed = sample.projects[0]; changed.tasks = 9
        src.batches = [SnapshotChanges(projects: [changed], deleted: ["voice"])]
        await store.refresh()
        XCTAssertEqual(store.projects.count, 3); XCTAssertEqual(store.project(changed.id)?.tasks, 9)
        XCTAssertNotNil(store.portfolio)   // an update without a portfolio keeps the old one
    }

    func testResetReplacesEverything() async {
        let src = FakeSource(); let store = PhoneStore(source: src, cacheURL: url)
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: sample.portfolio)]
        await store.refresh()
        src.batches = [SnapshotChanges(projects: [sample.projects[0]], reset: true)]
        await store.refresh()
        XCTAssertEqual(store.projects.count, 1)
    }

    func testCacheSurvivesRelaunchAndOfflineKeepsData() async {
        let u = url, src = FakeSource()
        let a = PhoneStore(source: src, cacheURL: u)
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: sample.portfolio, token: Data([7]))]
        await a.refresh()
        src.error = URLError(.notConnectedToInternet)
        let b = PhoneStore(source: src, cacheURL: u)
        XCTAssertEqual(b.projects.count, 4); XCTAssertTrue(b.isPaired)
        await b.refresh()
        XCTAssertEqual(b.projects.count, 4)
        if case .failed = b.syncState {} else { XCTFail("expected failed state") }
    }

    func testSampleModeAndForget() async {
        let u = url; let store = PhoneStore(source: FakeSource(), cacheURL: u)
        store.useSampleData()
        XCTAssertTrue(store.isPaired); XCTAssertTrue(store.sample)
        XCTAssertTrue(PhoneStore(source: FakeSource(), cacheURL: u).sample)
        store.forgetMac()
        XCTAssertFalse(store.isPaired); XCTAssertTrue(store.projects.isEmpty)
        XCTAssertFalse(PhoneStore(source: FakeSource(), cacheURL: u).isPaired)
    }

    func testNewerSchemaAsksForUpdate() async {
        let src = FakeSource(); let store = PhoneStore(source: src, cacheURL: url)
        var pf = sample.portfolio; pf.minReader = SnapshotSchema.version + 1
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: pf)]
        await store.refresh()
        XCTAssertTrue(store.needsUpdate)
    }

    func testRemovedProjectsAreNotVisible() async {
        let src = FakeSource(); let store = PhoneStore(source: src, cacheURL: url)
        var pf = sample.portfolio; pf.removed = ["atlas"]
        src.batches = [SnapshotChanges(projects: sample.projects, portfolio: pf)]
        await store.refresh()
        XCTAssertFalse(store.visible.contains { $0.id == "atlas" })
    }

    func testSummaryLine() {
        XCTAssertEqual(sample.projects[0].summaryLine, "1 question · 3 tasks")
        XCTAssertEqual(sample.projects[0].card.shipped?.kind, .feature)
        XCTAssertEqual(sample.projects[0].card.chips.first?.text, "1 ask")
        XCTAssertEqual(sample.projects[3].summaryLine, "Quiet for 74 days")
    }
}

@MainActor
final class PhoneEditTests: XCTestCase {
    var url: URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json") }
    let sample = SampleData.make()

    final class PushSource: PhoneSnapshotSource, @unchecked Sendable {
        var pushed: [EditBatch] = [], fail = false
        func account() async -> AccountState { .available }
        func changes(since token: Data?) async throws -> SnapshotChanges { SnapshotChanges() }
        func push(_ batch: EditBatch) async throws { if fail { throw URLError(.notConnectedToInternet) }; pushed.append(batch) }
    }

    private func paired(_ src: PushSource) async -> PhoneStore {
        let store = PhoneStore(source: src, cacheURL: url)
        store.apply(SnapshotChanges(projects: sample.projects, portfolio: sample.portfolio, token: Data([1])))
        return store
    }

    func testAddShowsAtOnceAndIsPushed() async {
        let src = PushSource(); let store = await paired(src)
        let pid = sample.projects[0].id
        let id = store.addNode(project: pid, text: "  Ship it  ", kind: "task")
        XCTAssertNotNil(id)
        XCTAssertTrue(store.nodes(for: pid).contains { $0.id == id && $0.text == "Ship it" && $0.status == "open" })
        await store.pushEdits()
        XCTAssertEqual(src.pushed.last?.edits.count, 1)
        XCTAssertTrue(store.syncPending)
    }

    func testEmptyTextIsIgnored() async {
        let store = await paired(PushSource())
        XCTAssertNil(store.addNode(project: sample.projects[0].id, text: "   ", kind: "task"))
        XCTAssertTrue(store.outbox.isEmpty)
    }

    func testSendingANodeToMarketingAndBack() async {
        let src = PushSource(); let store = await paired(src)
        guard let n = sample.portfolio.nodes.first else { return XCTFail("sample has no nodes") }
        store.setNode(n.id, area: "marketing")
        XCTAssertEqual(store.allNodes.first { $0.id == n.id }?.area, "marketing")
        store.setNode(n.id, area: "product")
        XCTAssertNil(store.allNodes.first { $0.id == n.id }?.area)
    }

    func testUpdateAndDeleteOverlayTheMacsNodes() async {
        let src = PushSource(); let store = await paired(src)
        guard let n = sample.portfolio.nodes.first else { return XCTFail("sample has no nodes") }
        store.setNode(n.id, status: "done", detail: "context")
        XCTAssertEqual(store.allNodes.first { $0.id == n.id }?.status, "done")
        XCTAssertEqual(store.allNodes.first { $0.id == n.id }?.detail, "context")
        store.deleteNode(n.id)
        XCTAssertFalse(store.allNodes.contains { $0.id == n.id })
    }

    func testOfflineEditsStayQueuedUntilTheMacConfirmsThem() async {
        let src = PushSource(); src.fail = true; let store = await paired(src)
        let pid = sample.projects[0].id
        store.addNode(project: pid, text: "Offline", kind: "note")
        await store.pushEdits()
        XCTAssertTrue(src.pushed.isEmpty); XCTAssertEqual(store.outbox.count, 1)
        // The Mac confirms the edit: it is dropped from the queue, and the node now comes from the Mac's list.
        let e = store.outbox[0]
        var pf = sample.portfolio
        pf.nodes.append(NodeSnapshot(id: e.nodeId, projectId: pid, kind: "note", text: "Offline", status: "open"))
        pf.appliedEdits = [e.id]
        store.apply(SnapshotChanges(portfolio: pf))
        XCTAssertTrue(store.outbox.isEmpty); XCTAssertFalse(store.syncPending)
        XCTAssertEqual(store.nodes(for: pid).filter { $0.text == "Offline" }.count, 1)
    }

    func testManualOrderFollowsTheMacAndPhoneReorderIsQueuedUntilConfirmed() async {
        let src = PushSource(); let store = await paired(src)
        let ids = sample.projects.map(\.id)
        var pf = sample.portfolio; pf.manualOrder = ids; pf.manualOrderStamp = 100
        store.apply(SnapshotChanges(portfolio: pf))
        XCTAssertEqual(store.inManualOrder(store.visible).map(\.id), ids)
        // Drag the last app to the front.
        let shown = store.inManualOrder(store.visible)
        store.moveProject(ids.last!, before: ids[0], in: shown)
        XCTAssertEqual(store.inManualOrder(store.visible).first?.id, ids.last); XCTAssertTrue(store.syncPending)
        await store.pushEdits()
        XCTAssertEqual(src.pushed.last?.order?.first, ids.last)
        XCTAssertGreaterThan(src.pushed.last?.orderStamp ?? 0, 100)
        // The Mac confirms with a stamp at least as new: the queue empties and the Mac's order shows.
        pf.manualOrder = [ids.last!] + ids.dropLast(); pf.manualOrderStamp = src.pushed.last!.orderStamp
        store.apply(SnapshotChanges(portfolio: pf))
        XCTAssertFalse(store.syncPending)
        XCTAssertEqual(store.manualOrder, pf.manualOrder)
        // Another device later sets a newer order: this phone follows it.
        pf.manualOrder = ids; pf.manualOrderStamp = pf.manualOrderStamp! + 1000
        store.apply(SnapshotChanges(portfolio: pf))
        XCTAssertEqual(store.inManualOrder(store.visible).map(\.id), ids)
    }

    func testOldSnapshotsWithoutNewFieldsStillDecode() throws {
        let json = #"{"id":"a","projectId":"p","kind":"task","text":"t","status":"open"}"#
        let n = try SnapshotCoding.decoder.decode(NodeSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(n.detail); XCTAssertNil(n.area)
    }
}
