import XCTest
@testable import HarborConnectors

final class HubTests: XCTestCase {
    func testWeekIndex() {
        XCTAssertEqual(weekIndex(of: testNow.addingTimeInterval(-3 * 86_400), now: testNow), 11)
        XCTAssertEqual(weekIndex(of: testNow.addingTimeInterval(-8 * 86_400), now: testNow), 10)
        XCTAssertEqual(weekIndex(of: testNow.addingTimeInterval(-83 * 86_400), now: testNow), 0)
        XCTAssertNil(weekIndex(of: testNow.addingTimeInterval(-90 * 86_400), now: testNow))
    }
    func testMissingKeyIsReportedNotThrown() async {
        let hub = ConnectorHub(secret: { _ in nil }, http: MockHTTP([]))
        let r = await hub.refresh(["p": ProjectMapping(revenue: "stripe")], now: testNow)
        XCTAssertEqual(r.count, 1); XCTAssertNil(r[0].revenue); XCTAssertEqual(r[0].errors.count, 1)
    }
    func testStoreRoundTripAndDailyHistory() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let s = MetricsStore(dir: dir)
        let rev = RevenueMetrics(source: "stripe", currency: "USD", mrr: 10, subscribers: 1, newCustomers30d: 0, churned30d: 0, refunds30d: 0, plans: [], weeklyRevenue: Array(repeating: 0, count: 12))
        let m = ProjectMetrics(projectId: "p", revenue: rev, fetchedAt: testNow)
        s.saveLatest(["p": m]); XCTAssertEqual(s.loadLatest()["p"], m)
        s.appendHistory([m], now: testNow); s.appendHistory([m], now: testNow)
        XCTAssertEqual(s.history().count, 1)
    }
}
