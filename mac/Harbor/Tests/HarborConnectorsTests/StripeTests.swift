import XCTest
@testable import HarborConnectors

final class StripeTests: XCTestCase {
    let key = "rk_live_SECRET123abc"
    func ago(_ days: Double) -> Int { Int(testNow.timeIntervalSince1970 - days * 86_400) }

    func sub(_ id: String, status: String, created: Int, interval: String = "month", count: Int = 1, amount: Int = 1000, qty: Int = 1,
             nickname: String? = nil, product: String = "prod_pro", currency: String = "usd", ended: Int? = nil, usage: String = "licensed") -> [String: Any] {
        var price: [String: Any] = ["id": "price_\(id)", "object": "price", "currency": currency, "product": product, "type": "recurring",
                                    "unit_amount": amount, "unit_amount_decimal": "\(amount)",
                                    "recurring": ["interval": interval, "interval_count": count, "usage_type": usage]]
        price["nickname"] = nickname ?? NSNull()
        var s: [String: Any] = ["id": id, "object": "subscription", "status": status, "created": created, "currency": currency,
                                "customer": "cus_PRIVATE", "canceled_at": ended ?? NSNull(), "ended_at": ended ?? NSNull(),
                                "items": ["object": "list", "has_more": false, "data": [["id": "si_\(id)", "object": "subscription_item", "quantity": qty, "price": price]]]]
        s["livemode"] = true
        return s
    }
    func list(_ data: [[String: Any]], more: Bool = false) -> [String: Any] { ["object": "list", "has_more": more, "data": data] }
    func charge(_ id: String, _ amount: Int, refunded: Int = 0, at: Int, status: String = "succeeded", currency: String = "usd") -> [String: Any] {
        ["id": id, "object": "charge", "amount": amount, "amount_refunded": refunded, "created": at, "status": status, "paid": status == "succeeded", "currency": currency, "refunded": refunded > 0]
    }
    func refund(_ id: String, _ amount: Int, at: Int, status: String = "succeeded", currency: String = "usd") -> [String: Any] {
        ["id": id, "object": "refund", "amount": amount, "created": at, "status": status, "currency": currency, "charge": "ch_x"]
    }
    func routes(subs: [[String: Any]] = [], charges: [[String: Any]] = [], refunds: [[String: Any]] = [], products: [[String: Any]] = [["id": "prod_team", "name": "Team"], ["id": "prod_pro", "name": "Pro Product"]]) -> [MockHTTP.Route] {
        subRoutes(subs) + [MockHTTP.json("/v1/charges", list(charges)),
         MockHTTP.json("/v1/refunds", list(refunds)), MockHTTP.json("/v1/products", list(products))]
    }
    /// Mirrors Stripe: one list per status filter, plus status=all limited by created[gte].
    func subRoutes(_ subs: [[String: Any]]) -> [MockHTTP.Route] {
        let cutoff = ago(30)
        func by(_ st: String) -> [[String: Any]] { subs.filter { ($0["status"] as? String) == st } }
        return [MockHTTP.json("/v1/subscriptions", query: "status=active", list(by("active"))),
                MockHTTP.json("/v1/subscriptions", query: "status=trialing", list(by("trialing"))),
                MockHTTP.json("/v1/subscriptions", query: "status=canceled", list(by("canceled"))),
                MockHTTP.json("/v1/subscriptions", query: "status=all", list(subs.filter { ($0["created"] as? Int ?? 0) >= cutoff }))]
    }
    func run(_ mock: MockHTTP, ref: String? = nil) async throws -> RevenueMetrics {
        try await StripeConnector().fetch(ref: ref, secret: key, now: testNow, http: mock)
    }
    var fullSubs: [[String: Any]] {
        [sub("sub_1", status: "active", created: ago(200), amount: 1000, qty: 3, nickname: "Pro"),
         sub("sub_2", status: "active", created: ago(5), interval: "year", amount: 12000, product: "prod_team"),
         sub("sub_3", status: "trialing", created: ago(100), interval: "week", amount: 500, nickname: "Weekly"),
         sub("sub_4", status: "canceled", created: ago(300), amount: 1000, nickname: "Pro", ended: ago(10)),
         sub("sub_5", status: "canceled", created: ago(400), amount: 1000, nickname: "Pro", ended: ago(60)),
         sub("sub_6", status: "past_due", created: ago(150), amount: 9900, nickname: "Pro")]
    }

    func testHappyPathNumbers() async throws {
        let m = try await run(MockHTTP(routes(
            subs: fullSubs,
            charges: [charge("ch_1", 5000, refunded: 1000, at: ago(1)), charge("ch_2", 2000, at: ago(8)), charge("ch_3", 9000, at: ago(2), status: "failed"),
                      charge("ch_4", 7000, at: ago(2), currency: "eur"), charge("ch_5", 1000, at: ago(83))],
            refunds: [refund("re_1", 500, at: ago(3)), refund("re_2", 1500, at: ago(20)), refund("re_3", 700, at: ago(4), status: "failed"), refund("re_4", 900, at: ago(4), currency: "eur")])))
        XCTAssertEqual(m.source, "stripe"); XCTAssertEqual(m.currency, "USD")
        XCTAssertEqual(m.mrr, 30 + 10 + 5.0 * 52 / 12, accuracy: 0.001)
        XCTAssertEqual(m.subscribers, 3)
        XCTAssertEqual(m.newCustomers30d, 1)
        XCTAssertEqual(m.churned30d, 1)
        XCTAssertEqual(m.refunds30d, 20, accuracy: 0.001)
        XCTAssertEqual(m.plans.map { $0.name }, ["Pro", "Weekly", "Team"])
        XCTAssertEqual(m.plans[0].mrr, 30, accuracy: 0.001)
        XCTAssertEqual(m.plans[2].mrr, 10, accuracy: 0.001)
        XCTAssertEqual(m.weeklyRevenue.count, 12)
        XCTAssertEqual(m.weeklyRevenue[11], 40, accuracy: 0.001)
        XCTAssertEqual(m.weeklyRevenue[10], 20, accuracy: 0.001)
        XCTAssertEqual(m.weeklyRevenue[0], 10, accuracy: 0.001)
        XCTAssertEqual(m.weeklyRevenue.reduce(0, +), 70, accuracy: 0.001)
    }

    func testYearlyAndWeeklyNormalisation() async throws {
        let m = try await run(MockHTTP(routes(subs: [
            sub("a", status: "active", created: ago(50), interval: "year", amount: 24000, nickname: "Annual"),
            sub("b", status: "active", created: ago(50), interval: "week", amount: 1200, nickname: "Weekly"),
            sub("c", status: "active", created: ago(50), interval: "month", count: 3, amount: 3000, nickname: "Quarterly")])))
        let by = Dictionary(uniqueKeysWithValues: m.plans.map { ($0.name, $0.mrr) })
        XCTAssertEqual(by["Annual"]!, 20, accuracy: 0.001)
        XCTAssertEqual(by["Weekly"]!, 12.0 * 52 / 12, accuracy: 0.001)
        XCTAssertEqual(by["Quarterly"]!, 10, accuracy: 0.001)
    }

    func testZeroDecimalCurrency() async throws {
        let m = try await run(MockHTTP(routes(subs: [sub("j", status: "active", created: ago(40), amount: 1500, nickname: "Pro JPY", currency: "jpy")],
                                              charges: [charge("ch_j", 3000, refunded: 500, at: ago(1), currency: "jpy")],
                                              refunds: [refund("re_j", 500, at: ago(2), currency: "jpy")])))
        XCTAssertEqual(m.currency, "JPY"); XCTAssertEqual(m.mrr, 1500, accuracy: 0.001)
        XCTAssertEqual(m.weeklyRevenue[11], 2500, accuracy: 0.001); XCTAssertEqual(m.refunds30d, 500, accuracy: 0.001)
    }

    func testUgxIsTwoDecimal() async throws {
        let m = try await run(MockHTTP(routes(subs: [sub("u", status: "active", created: ago(40), amount: 500000, nickname: "Pro UGX", currency: "ugx")],
                                              charges: [charge("ch_u", 500000, refunded: 100000, at: ago(1), currency: "ugx")],
                                              refunds: [refund("re_u", 100000, at: ago(2), currency: "ugx")])))
        XCTAssertEqual(m.currency, "UGX"); XCTAssertEqual(m.mrr, 5000, accuracy: 0.001)
        XCTAssertEqual(m.weeklyRevenue[11], 4000, accuracy: 0.001); XCTAssertEqual(m.refunds30d, 1000, accuracy: 0.001)
    }

    func testThreeDecimalCurrency() async throws {
        let m = try await run(MockHTTP(routes(subs: [sub("k", status: "active", created: ago(40), amount: 5000, nickname: "Pro KWD", currency: "kwd")])))
        XCTAssertEqual(m.mrr, 5, accuracy: 0.001)
    }

    func testProductsForbiddenStillReturnsPlans() async throws {
        for status in [403, 401, 500] {
            let mock = MockHTTP(subRoutes([sub("p", status: "active", created: ago(40), amount: 2000)]) + [
                                 MockHTTP.json("/v1/charges", list([])), MockHTTP.json("/v1/refunds", list([])),
                                 MockHTTP.json("/v1/products", status: status, ["error": ["message": "denied"]])])
            let m = try await run(mock)
            XCTAssertEqual(m.mrr, 20, accuracy: 0.001)
            XCTAssertEqual(m.plans, [PlanShare(name: "Other", mrr: 20)])
        }
    }

    func testProductRefFilter() async throws {
        let m = try await run(MockHTTP(routes(subs: fullSubs)), ref: "prod_team")
        XCTAssertEqual(m.mrr, 10, accuracy: 0.001); XCTAssertEqual(m.subscribers, 1)
        XCTAssertEqual(m.plans, [PlanShare(name: "Team", mrr: 10)])
        XCTAssertEqual(m.newCustomers30d, 1); XCTAssertEqual(m.churned30d, 0)
    }

    func testMeteredPricesSkipped() async throws {
        let m = try await run(MockHTTP(routes(subs: [sub("m", status: "active", created: ago(40), nickname: "Usage", usage: "metered")])))
        XCTAssertEqual(m.mrr, 0)
    }

    func testPaginationFollowsCursor() async throws {
        let mock = MockHTTP([
            MockHTTP.json("/v1/subscriptions", query: "starting_after=sub_a", list([sub("sub_b", status: "active", created: ago(40), amount: 2000, nickname: "Pro")])),
            MockHTTP.json("/v1/subscriptions", query: "status=active", list([sub("sub_a", status: "active", created: ago(40), amount: 1000, nickname: "Pro")], more: true)),
            MockHTTP.json("/v1/subscriptions", list([])),
            MockHTTP.json("/v1/charges", list([])), MockHTTP.json("/v1/refunds", list([]))])
        let m = try await run(mock)
        XCTAssertEqual(m.subscribers, 2); XCTAssertEqual(m.mrr, 30, accuracy: 0.001)
        XCTAssertEqual(mock.requests.filter { $0.url!.path == "/v1/subscriptions" && $0.url!.query!.contains("status=active") }.count, 2)
    }

    func testPaginationCappedAtTwentyPages() async throws {
        let mock = MockHTTP([MockHTTP.json("/v1/subscriptions", query: "status=active", list([sub("sub_x", status: "active", created: ago(40), nickname: "Pro")], more: true)),
                             MockHTTP.json("/v1/subscriptions", list([])),
                             MockHTTP.json("/v1/charges", list([])), MockHTTP.json("/v1/refunds", list([]))])
        _ = try await run(mock)
        XCTAssertEqual(mock.requests.filter { $0.url!.query!.contains("status=active") }.count, 20)
    }

    /// Finding 1: a long canceled history must not hide live subscriptions. Live subs come from their own status filtered lists.
    func testCanceledHistoryDoesNotTruncateLiveSubscriptions() async throws {
        let canceled = (0..<100).map { sub("old_\($0)", status: "canceled", created: ago(900 - Double($0)), ended: ago(500)) }
        let mock = MockHTTP([
            MockHTTP.json("/v1/subscriptions", query: "status=canceled", list(canceled, more: true)),
            MockHTTP.json("/v1/subscriptions", query: "status=active", list([sub("live", status: "active", created: ago(800), amount: 1000, nickname: "Pro")])),
            MockHTTP.json("/v1/subscriptions", list([])),
            MockHTTP.json("/v1/charges", list([])), MockHTTP.json("/v1/refunds", list([]))])
        let m = try await run(mock)
        XCTAssertEqual(m.subscribers, 1); XCTAssertEqual(m.mrr, 10, accuracy: 0.001)
        XCTAssertEqual(mock.requests.filter { $0.url!.query!.contains("status=active") }.count, 1)
        XCTAssertEqual(mock.requests.filter { $0.url!.query!.contains("status=trialing") }.count, 1)
    }

    func testNewCountComesFromCreatedFilteredList() async throws {
        let mock = MockHTTP(routes(subs: fullSubs))
        _ = try await run(mock)
        let allReq = mock.requests.filter { $0.url!.query!.contains("status=all") }
        XCTAssertEqual(allReq.count, 1)
        let q = allReq[0].url!.query!.removingPercentEncoding!
        XCTAssertTrue(q.contains("created[gte]=\(ago(30))"), q)
    }

    func testRefundsReducePaidWeek() async throws {
        let m = try await run(MockHTTP(routes(charges: [charge("ch_1", 10000, refunded: 10000, at: ago(1))])))
        XCTAssertEqual(m.weeklyRevenue[11], 0, accuracy: 0.001)
        XCTAssertEqual(m.currency, "USD")
    }

    func testEmptyAccount() async throws {
        let m = try await run(MockHTTP(routes()))
        XCTAssertEqual(m.currency, "USD"); XCTAssertEqual(m.mrr, 0); XCTAssertEqual(m.subscribers, 0)
        XCTAssertEqual(m.newCustomers30d, 0); XCTAssertEqual(m.churned30d, 0); XCTAssertEqual(m.refunds30d, 0)
        XCTAssertTrue(m.plans.isEmpty); XCTAssertEqual(m.weeklyRevenue, [Double](repeating: 0, count: 12))
    }

    func testUnauthorized() async {
        for status in [401, 403] {
            let mock = MockHTTP([MockHTTP.json("/v1/subscriptions", status: status, ["error": ["type": "invalid_request_error", "message": "Invalid API Key provided: rk_live_****"]])])
            do { _ = try await run(mock); XCTFail("expected throw") }
            catch { XCTAssertEqual(error as? ConnectorError, .unauthorized("stripe")); XCTAssertFalse("\(error)".contains(key)) }
        }
    }

    func testServerError() async {
        let mock = MockHTTP([MockHTTP.json("/v1/subscriptions", status: 500, ["error": ["message": "boom"]])])
        do { _ = try await run(mock); XCTFail("expected throw") } catch { XCTAssertEqual(error as? ConnectorError, .http("stripe", 500)) }
    }

    func testMalformedBody() async {
        let bad = MockHTTP([MockHTTP.Route(path: "/v1/subscriptions", body: Data("<html>nope".utf8))])
        do { _ = try await run(bad); XCTFail("expected throw") } catch { XCTAssertEqual(error as? ConnectorError, .badResponse("stripe")) }
        let noData = MockHTTP([MockHTTP.json("/v1/subscriptions", ["object": "list"])])
        do { _ = try await run(noData); XCTFail("expected throw") } catch { XCTAssertEqual(error as? ConnectorError, .badResponse("stripe")) }
    }

    func testOnlyGetAndSecretOnlyInHeader() async throws {
        let mock = MockHTTP(routes(subs: fullSubs, charges: [charge("ch_1", 1000, at: ago(1))], refunds: [refund("re_1", 100, at: ago(1))]))
        _ = try await run(mock)
        XCTAssertFalse(mock.requests.isEmpty)
        for r in mock.requests {
            XCTAssertEqual(r.httpMethod, "GET"); XCTAssertNil(r.httpBody)
            XCTAssertEqual(r.url!.host, "api.stripe.com")
            XCTAssertFalse(r.url!.absoluteString.contains(key)); XCTAssertFalse(r.url!.absoluteString.contains("SECRET123"))
            XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer \(key)")
        }
    }

    func testResultNeverContainsCustomerData() async throws {
        let m = try await run(MockHTTP(routes(subs: fullSubs)))
        let json = String(data: try JSONEncoder().encode(m), encoding: .utf8)!
        XCTAssertFalse(json.contains("cus_PRIVATE")); XCTAssertFalse(json.contains(key))
    }
}
