import XCTest
import HarborSync
import HarborConnectors
@testable import Harbor

final class SnapshotBuilderTests: XCTestCase {
    private func project(_ id: String, claude: Int = 0, ci: String = "ok", question: String? = nil) -> Project {
        let q = question.map { #"{"text":"\#($0)","sessionId":"s1","desktopId":null,"cwd":"/Users/me/secret","title":"T","ts":"2026-10-16T10:00:00Z","file":"/Users/me/.claude/x.jsonl","branch":"main"}"# } ?? ""
        let json = """
        {"id":"\(id)","name":"P\(id)","stage":"building","kind":"mac","claude":\(claude),"tasks":1,"prs":null,"ci":"\(ci)","dirty":false,"staleDays":2,
         "commits":1,"commits30d":3,"sessions30d":1,"merged30d":0,"mrr":null,"visitors":null,"gist":"g","last":"","now":"","next":"","prev":"","questions":[\(q)],"conversations":[]}
        """
        return try! JSONDecoder().decode(Project.self, from: Data(json.utf8))
    }
    private func build(_ ps: [Project], hidden: [String] = [], removed: [String] = [], text: Bool = true, metrics: [String: ProjectMetrics] = [:]) -> (projects: [ProjectSnapshot], portfolio: PortfolioSnapshot) {
        SnapshotBuilder.build(projects: ps, metrics: metrics, nodes: [], hidden: hidden, removed: removed, scannedAt: nil, includeQuestionText: text, macName: "Mac", appVersion: "t", now: Date())
    }

    func testNoPathsOrFilesLeakIntoPayload() throws {
        let b = build([project("a", claude: 1, question: "Which paywall?")])
        let json = String(data: try SnapshotCoding.encoder.encode(b.projects[0]), encoding: .utf8)!
        XCTAssertFalse(json.contains("/Users/")); XCTAssertFalse(json.contains("jsonl")); XCTAssertTrue(json.contains("Which paywall?"))
    }

    func testQuestionTextCanBeWithheld() {
        let b = build([project("a", claude: 1, question: "Secret plan?")], text: false)
        XCTAssertNil(b.projects[0].questions[0].text)
        XCTAssertEqual(b.projects[0].questions[0].title, "T")
    }

    func testRemovedDroppedHiddenKeptAndOrdering() {
        let b = build([project("a"), project("b", claude: 2), project("c", ci: "fail"), project("d")], hidden: ["c"], removed: ["d"])
        XCTAssertEqual(b.projects.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(b.portfolio.attentionOrder.first, "b")
        XCTAssertFalse(b.portfolio.attentionOrder.contains("c"))
        XCTAssertEqual(b.portfolio.urgentCount, 2)
        XCTAssertEqual(b.portfolio.removed, ["d"])
    }

    func testSharedOrderIsPublishedWithoutHiddenOrRemovedApps() {
        let ps = [project("a"), project("b"), project("c"), project("d")]
        let b = SnapshotBuilder.build(projects: ps, metrics: [:], nodes: [], hidden: ["c"], removed: ["d"], scannedAt: nil, includeQuestionText: true,
                                      macName: "Mac", appVersion: "t", now: Date(), sharedOrder: ["d", "c", "b", "a"], orderStamp: 42)
        XCTAssertEqual(b.portfolio.manualOrder, ["b", "a"]); XCTAssertEqual(b.portfolio.manualOrderStamp, 42)
    }

    func testMetricsMappedAndMissingStaysNil() {
        let rev = RevenueMetrics(source: "stripe", currency: "USD", mrr: 99, subscribers: 4, newCustomers30d: 1, churned30d: 0, refunds30d: 0, plans: [PlanShare(name: "Pro", mrr: 99)], weeklyRevenue: Array(repeating: 1, count: 12))
        let m = ProjectMetrics(projectId: "a", revenue: rev, traffic: nil, fetchedAt: Date())
        let b = build([project("a"), project("b")], metrics: ["a": m])
        XCTAssertEqual(b.projects[0].revenue?.mrr, 99); XCTAssertEqual(b.projects[0].revenue?.plans.first?.name, "Pro")
        XCTAssertNil(b.projects[0].traffic); XCTAssertNil(b.projects[1].revenue)
    }
}
