import XCTest
@testable import HarborSync

final class FakeStore: SnapshotStore, @unchecked Sendable {
    var saved: [[SnapshotRecord]] = [], deleted: [[String]] = [], failNextSave = false, prepared = 0
    func prepare() async throws { prepared += 1 }
    func save(_ r: [SnapshotRecord]) async throws {
        if failNextSave { failNextSave = false; throw URLError(.notConnectedToInternet) }
        saved.append(r)
    }
    func delete(_ r: [(kind: SnapshotRecord.Kind, name: String)]) async throws { deleted.append(r.map(\.name)) }
}

final class PublisherTests: XCTestCase {
    func project(_ id: String, tasks: Int = 0, revenue: RevenueSnapshot? = nil) -> ProjectSnapshot {
        ProjectSnapshot(id: id, name: "P\(id)", kind: "mac", stage: "building", gist: "g", last: "", now: "", next: "", claudeQuestions: 0, tasks: tasks, prs: nil, ci: "ok",
                        dirty: false, staleDays: 0, commits30d: 1, sessions30d: 1, merged30d: 0, attention: tasks, questions: [], conversations: [], revenue: revenue, traffic: nil)
    }
    func portfolio(at t: Date = Date(), urgent: Int = 0) -> PortfolioSnapshot {
        PortfolioSnapshot(generatedAt: t, scannedAt: nil, macName: "Mac", appVersion: "0.1", attentionOrder: [], urgentCount: urgent, hidden: [], removed: [], nodes: [])
    }
    func publisher(_ store: FakeStore) -> SnapshotPublisher {
        SnapshotPublisher(store: store, stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"))
    }

    func testFirstPublishSendsEverythingThenNothing() async throws {
        let store = FakeStore(), pub = publisher(store)
        let r1 = try await pub.publish(projects: [project("a"), project("b")], portfolio: portfolio())
        XCTAssertEqual(r1, PublishResult(saved: 3, deleted: 0, unchanged: 0))
        // later timestamp only: generatedAt must not trigger a republish
        let r2 = try await pub.publish(projects: [project("a"), project("b")], portfolio: portfolio(at: Date().addingTimeInterval(500)))
        XCTAssertEqual(r2, PublishResult(saved: 0, deleted: 0, unchanged: 3))
        XCTAssertEqual(store.saved.count, 1); XCTAssertEqual(store.prepared, 1)
    }

    func testMarketingRecordIsSentOnlyWhenItChanges() async throws {
        let store = FakeStore(), pub = publisher(store)
        let a = MarketingBlob(payload: Data("v1 at 10:00".utf8), stable: Data("v1".utf8))
        let r1 = try await pub.publish(projects: [project("a")], portfolio: portfolio(), marketing: a)
        XCTAssertEqual(r1.saved, 3)
        XCTAssertTrue(store.saved[0].contains { $0.name == "marketing" && $0.kind == .portfolio })
        let sameButLater = MarketingBlob(payload: Data("v1 at 11:00".utf8), stable: Data("v1".utf8))
        let r2 = try await pub.publish(projects: [project("a")], portfolio: portfolio(), marketing: sameButLater)
        XCTAssertEqual(r2.saved, 0, "build time alone must not republish")
        let r3 = try await pub.publish(projects: [project("a")], portfolio: portfolio(), marketing: MarketingBlob(payload: Data("v2".utf8), stable: Data("v2".utf8)))
        XCTAssertEqual(r3.saved, 1)
        let r4 = try await pub.publish(projects: [project("a")], portfolio: portfolio(), marketing: nil)   // switched off: the record is removed
        XCTAssertEqual(r4.deleted, 1)
    }

    func testOnlyChangedProjectIsSent() async throws {
        let store = FakeStore(), pub = publisher(store)
        try await pub.publish(projects: [project("a"), project("b")], portfolio: portfolio())
        let r = try await pub.publish(projects: [project("a", tasks: 2), project("b")], portfolio: portfolio())
        XCTAssertEqual(r.saved, 1)
        XCTAssertEqual(store.saved.last?.map(\.name), ["project.a"])
    }

    func testDocsRecordsAreSentOnceChangedAndDeletedWhenGone() async throws {
        let store = FakeStore(), pub = publisher(store)
        let ev = ChangeEvent(id: "e1", when: "2026-10-27T10:00:00Z", actor: "Claude", app: "Pa", type: "fix", event: "Fixed")
        let d = AppDocsSnapshot(projectId: "a", changes: [ev], product: "# Doc")
        let r1 = try await pub.publish(projects: [project("a")], portfolio: portfolio(), docs: [d])
        XCTAssertEqual(r1.saved, 3); XCTAssertEqual(Set(store.saved[0].map(\.name)), ["project.a", "portfolio", "docs.a"])
        XCTAssertEqual(store.saved[0].first { $0.name == "docs.a" }?.kind, .portfolio, "reuses the Portfolio record type: no new CloudKit schema")
        let r2 = try await pub.publish(projects: [project("a")], portfolio: portfolio(), docs: [d])
        XCTAssertEqual(r2.saved, 0)
        var d2 = d; d2.changes.insert(ChangeEvent(id: "e2", when: "2026-10-27T11:00:00Z", actor: "Claude", app: "Pa", event: "More"), at: 0)
        let r3 = try await pub.publish(projects: [project("a")], portfolio: portfolio(), docs: [d2])
        XCTAssertEqual(store.saved.last?.map(\.name), ["docs.a"]); XCTAssertEqual(r3.saved, 1)
        let r4 = try await pub.publish(projects: [project("a")], portfolio: portfolio(), docs: [])
        XCTAssertEqual(r4.deleted, 1); XCTAssertEqual(store.deleted.last, ["docs.a"])
    }

    func testRemovedProjectIsDeleted() async throws {
        let store = FakeStore(), pub = publisher(store)
        try await pub.publish(projects: [project("a"), project("b")], portfolio: portfolio())
        let r = try await pub.publish(projects: [project("a")], portfolio: portfolio())
        XCTAssertEqual(r.deleted, 1); XCTAssertEqual(store.deleted.last, ["project.b"])
    }

    func testFailedSaveIsRetriedNextTime() async throws {
        let store = FakeStore(), pub = publisher(store)
        store.failNextSave = true
        do { try await pub.publish(projects: [project("a")], portfolio: portfolio()); XCTFail("expected error") } catch {}
        let r = try await pub.publish(projects: [project("a")], portfolio: portfolio())
        XCTAssertEqual(r.saved, 2)
    }

    func testStateSurvivesRelaunch() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let store = FakeStore()
        try await SnapshotPublisher(store: store, stateURL: url).publish(projects: [project("a")], portfolio: portfolio())
        let r = try await SnapshotPublisher(store: store, stateURL: url).publish(projects: [project("a")], portfolio: portfolio())
        XCTAssertEqual(r.saved, 0)
    }

    func testPayloadRoundTripKeepsNilAsNotConnected() throws {
        let p = project("a")
        let back = try SnapshotCoding.decoder.decode(ProjectSnapshot.self, from: SnapshotCoding.encoder.encode(p))
        XCTAssertEqual(back, p); XCTAssertNil(back.prs); XCTAssertNil(back.revenue)
    }
}
