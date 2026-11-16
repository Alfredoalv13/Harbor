import XCTest
@testable import HarborConnectors

final class LemonSqueezyTests: XCTestCase {
    let secret = "lsq_SECRET_KEY_123"

    /// priceId nil models a trial: first_subscription_item is null.
    func sub(_ id: Int, status: String, variant: Int, product: String, variantName: String = "Default", created: String = "2026-01-01T00:00:00.000000Z", updated: String = "2026-01-01T00:00:00.000000Z", qty: Int = 1, priceId: Int? = nil) -> [String: Any] {
        let item: Any = priceId.map { ["id": id, "price_id": $0, "quantity": qty] as [String: Any] } ?? NSNull()
        return ["type": "subscriptions", "id": "\(id)", "attributes": ["store_id": 1, "customer_id": 9, "variant_id": variant, "product_name": product, "variant_name": variantName,
            "user_name": "Jane Doe", "user_email": "jane@example.com", "status": status, "cancelled": status == "cancelled",
            "created_at": created, "updated_at": updated, "first_subscription_item": item]]
    }
    func priceAttrs(_ variant: Int, cents: Int?, unit: String, qty: Int = 1, scheme: String = "standard", packageSize: Int = 1, tiers: Any = NSNull()) -> [String: Any] {
        ["variant_id": variant, "category": "subscription", "scheme": scheme, "unit_price": cents as Any? ?? NSNull(), "package_size": packageSize, "tiers": tiers,
         "renewal_interval_unit": unit, "renewal_interval_quantity": qty]
    }
    /// GET /v1/prices/{id}
    func priceByIdRoute(_ id: Int, variant: Int, cents: Int?, unit: String, qty: Int = 1, scheme: String = "standard", packageSize: Int = 1, tiers: Any = NSNull()) -> MockHTTP.Route {
        MockHTTP.json("/v1/prices/\(id)", ["jsonapi": ["version": "1.0"], "data": ["type": "prices", "id": "\(id)", "attributes": priceAttrs(variant, cents: cents, unit: unit, qty: qty, scheme: scheme, packageSize: packageSize, tiers: tiers)]])
    }
    /// GET /v1/prices?filter[variant_id]=  (trial fallback)
    func priceRoute(_ variant: Int, cents: Int, unit: String, qty: Int = 1) -> MockHTTP.Route {
        MockHTTP.json("/v1/prices", query: "filter%5Bvariant_id%5D=\(variant)", ["data": [["type": "prices", "id": "p\(variant)", "attributes": priceAttrs(variant, cents: cents, unit: unit, qty: qty)]]])
    }
    func order(_ total: Int, tax: Int = 0, refunded: Int = 0, status: String = "paid", created: String) -> [String: Any] {
        ["type": "orders", "id": UUID().uuidString, "attributes": ["currency": "USD", "subtotal": total - tax, "tax": tax, "total": total, "refunded_amount": refunded, "status": status, "created_at": created, "user_email": "x@y.z"]]
    }
    func page(_ data: [[String: Any]], current: Int = 1, last: Int = 1) -> [String: Any] {
        ["meta": ["page": ["currentPage": current, "lastPage": last]], "jsonapi": ["version": "1.0"], "data": data]
    }
    func empty(_ path: String) -> MockHTTP.Route { MockHTTP.json(path, page([])) }
    func run(_ routes: [MockHTTP.Route], ref: String? = nil) async throws -> (RevenueMetrics, MockHTTP) {
        let m = MockHTTP(routes)
        return (try await LemonSqueezyConnector().fetch(ref: ref, secret: secret, now: testNow, http: m), m)
    }

    func testHappyPathNormalisationRefundsAndPlans() async throws {
        let subs = page([
            sub(1, status: "active", variant: 10, product: "Pro", variantName: "Monthly", priceId: 101),
            sub(2, status: "on_trial", variant: 11, product: "Pro", variantName: "Yearly", created: "2026-10-10T00:00:00.000000Z"), // trial: no subscription item
            sub(3, status: "active", variant: 12, product: "Weekly Pass", qty: 2, priceId: 103),
            sub(4, status: "cancelled", variant: 10, product: "Pro", updated: "2026-10-05T00:00:00.000000Z"),
            sub(5, status: "expired", variant: 10, product: "Pro", updated: "2025-01-05T00:00:00.000000Z"),
        ])
        let orders = page([
            order(2900, tax: 400, created: "2026-10-14T00:00:00.000000Z"),
            order(5000, refunded: 5000, status: "refunded", created: "2026-10-01T00:00:00.000000Z"),
            order(1000, status: "pending", created: "2026-10-14T00:00:00.000000Z"),
            order(1000, created: "2026-07-30T00:00:00.000000Z"),
        ])
        let invoices = page([
            ["type": "subscription-invoices", "id": "1", "attributes": ["currency": "USD", "subtotal": 2500, "tax": 400, "total": 2900, "refunded_amount": 1160, "status": "partial_refund", "billing_reason": "renewal", "created_at": "2026-10-08T00:00:00.000000Z"]],
            ["type": "subscription-invoices", "id": "2", "attributes": ["currency": "USD", "subtotal": 2500, "tax": 400, "total": 2900, "refunded_amount": 0, "status": "paid", "billing_reason": "initial", "created_at": "2026-10-08T00:00:00.000000Z"]],
        ])
        let (r, m) = try await run([MockHTTP.json("/v1/subscriptions", subs), MockHTTP.json("/v1/orders", orders), MockHTTP.json("/v1/subscription-invoices", invoices),
            priceByIdRoute(101, variant: 10, cents: 2900, unit: "month"), priceRoute(11, cents: 24000, unit: "year"), priceByIdRoute(103, variant: 12, cents: 500, unit: "week")])
        // 29 + 240/12=20 + 2 * 5*52/12 (=43.333)
        let weeklyMonthly: Double = 2.0 * 5.0 * 52.0 / 12.0
        let expectedMRR: Double = 29.0 + 20.0 + weeklyMonthly
        XCTAssertEqual(r.mrr, expectedMRR, accuracy: 0.001)
        XCTAssertEqual(r.subscribers, 3)
        XCTAssertEqual(r.newCustomers30d, 1)
        XCTAssertEqual(r.churned30d, 1)
        XCTAssertEqual(r.refunds30d, 60, accuracy: 0.001) // 50 order + 11.60 * 25/29 = 10 net-scaled invoice refund
        XCTAssertEqual(r.currency, "USD")
        XCTAssertEqual(r.plans.map(\.name), ["Weekly Pass", "Pro - Monthly", "Pro - Yearly"])
        XCTAssertEqual(r.weeklyRevenue.count, 12)
        XCTAssertEqual(r.weeklyRevenue[11], 25.0, accuracy: 0.001) // order 29 gross - 4 tax (14 Oct)
        XCTAssertEqual(r.weeklyRevenue[10], 15.0, accuracy: 0.001) // invoice 25 net - 10 scaled refund (8 Oct); refunded order nets 0
        XCTAssertTrue(m.requests.contains { $0.url!.path == "/v1/prices/101" })
        XCTAssertEqual(r.weeklyRevenue[0], 10, accuracy: 0.001) // 30 Jul order falls in oldest bucket
        assertSafe(m)
    }

    func testStoreFilterAndHeaders() async throws {
        let (_, m) = try await run([empty("/v1/subscriptions"), empty("/v1/orders"), empty("/v1/subscription-invoices")], ref: "42")
        XCTAssertTrue(m.requests.allSatisfy { ($0.url!.absoluteString.removingPercentEncoding ?? "").contains("filter[store_id]=42") })
        XCTAssertEqual(m.requests[0].value(forHTTPHeaderField: "Accept"), "application/vnd.api+json")
        XCTAssertEqual(m.requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer \(secret)")
    }

    func testPagination() async throws {
        let p1 = MockHTTP.json("/v1/subscriptions", query: "page%5Bnumber%5D=1", page([sub(1, status: "active", variant: 10, product: "Pro", priceId: 101)], current: 1, last: 2))
        let p2 = MockHTTP.json("/v1/subscriptions", query: "page%5Bnumber%5D=2", page([sub(2, status: "active", variant: 10, product: "Pro", priceId: 101)], current: 2, last: 2))
        let (r, m) = try await run([p1, p2, empty("/v1/orders"), empty("/v1/subscription-invoices"), priceByIdRoute(101, variant: 10, cents: 1000, unit: "month")])
        XCTAssertEqual(r.subscribers, 2)
        XCTAssertEqual(r.mrr, 20, accuracy: 0.001)
        XCTAssertEqual(m.requests.filter { $0.url!.path == "/v1/prices/101" }.count, 1) // price cached per price id
    }

    func testGrandfatheredPricesAreReadPerSubscription() async throws {
        // Same variant, two different price ids: old subscriber stays on 10.00, new one pays 20.00.
        let subs = page([sub(1, status: "active", variant: 10, product: "Pro", priceId: 201), sub(2, status: "active", variant: 10, product: "Pro", priceId: 202)])
        let (r, m) = try await run([MockHTTP.json("/v1/subscriptions", subs), empty("/v1/orders"), empty("/v1/subscription-invoices"),
            priceByIdRoute(201, variant: 10, cents: 1000, unit: "month"), priceByIdRoute(202, variant: 10, cents: 2000, unit: "month")])
        XCTAssertEqual(r.mrr, 30, accuracy: 0.001)
        XCTAssertFalse(m.requests.contains { $0.url!.path == "/v1/prices" }) // no variant lookup when a price id exists
        assertSafe(m)
    }

    func testPackageGraduatedAndVolumePricing() async throws {
        let tiers: [[String: Any]] = [["last_unit": 10, "unit_price": 100, "unit_price_decimal": NSNull(), "fixed_fee": NSNull()], ["last_unit": "inf", "unit_price": 50, "unit_price_decimal": NSNull(), "fixed_fee": NSNull()]]
        let subs = page([
            sub(1, status: "active", variant: 10, product: "Seats", variantName: "Pack", qty: 25, priceId: 301),   // package of 10 -> ceil(25/10)=3 * 5.00 = 15
            sub(2, status: "active", variant: 11, product: "Tiered", variantName: "Graduated", qty: 5, priceId: 302), // unit_price null -> 0
            sub(3, status: "active", variant: 12, product: "Tiered", variantName: "Volume", qty: 5, priceId: 303),   // 0
        ])
        let (r, _) = try await run([MockHTTP.json("/v1/subscriptions", subs), empty("/v1/orders"), empty("/v1/subscription-invoices"),
            priceByIdRoute(301, variant: 10, cents: 500, unit: "month", scheme: "package", packageSize: 10),
            priceByIdRoute(302, variant: 11, cents: nil, unit: "month", scheme: "graduated", tiers: tiers),
            priceByIdRoute(303, variant: 12, cents: nil, unit: "month", scheme: "volume", tiers: tiers)])
        XCTAssertEqual(r.mrr, 15, accuracy: 0.001)
        XCTAssertEqual(r.subscribers, 3)
    }

    func testRevenueIsNetOfTax() async throws {
        // total 12.00 incl. 2.00 tax; refund of 6.00 (tax-inclusive) -> net 10, refund scaled to 5.
        let orders = page([order(1200, tax: 200, refunded: 600, status: "partial_refund", created: "2026-10-14T00:00:00.000000Z")])
        let (r, _) = try await run([empty("/v1/subscriptions"), MockHTTP.json("/v1/orders", orders), empty("/v1/subscription-invoices")])
        XCTAssertEqual(r.refunds30d, 5, accuracy: 0.001)
        XCTAssertEqual(r.weeklyRevenue[11], 5, accuracy: 0.001)
    }

    func testEarlyStopRelyingOnDefaultNewestFirst() async throws {
        // Page 1 ends with an order older than 12 weeks: page 2 must not be requested.
        let p1 = MockHTTP.json("/v1/orders", query: "page%5Bnumber%5D=1", page([order(1000, created: "2026-10-14T00:00:00.000000Z"), order(1000, created: "2026-01-01T00:00:00.000000Z")], current: 1, last: 3))
        let (r, m) = try await run([empty("/v1/subscriptions"), p1, empty("/v1/subscription-invoices")])
        XCTAssertEqual(r.weeklyRevenue[11], 10, accuracy: 0.001)
        XCTAssertFalse(m.requests.contains { ($0.url!.query ?? "").contains("page%5Bnumber%5D=2") || ($0.url!.absoluteString.removingPercentEncoding ?? "").contains("page[number]=2") })
    }

    func testMixedCurrenciesUseUSDFields() async throws {
        // EUR order: total 9.00 EUR but total_usd 10.00; tax_usd 2.00; refunded_amount_usd 4.00. Fallback order has no *_usd fields.
        let eur: [String: Any] = ["type": "orders", "id": "e1", "attributes": ["currency": "EUR", "total": 900, "tax": 150, "refunded_amount": 300,
            "total_usd": 1000, "tax_usd": 200, "refunded_amount_usd": 400, "status": "partial_refund", "created_at": "2026-10-14T00:00:00.000000Z"]]
        let (r, _) = try await run([empty("/v1/subscriptions"), MockHTTP.json("/v1/orders", page([eur, order(2000, created: "2026-10-14T00:00:00.000000Z")])), empty("/v1/subscription-invoices")])
        XCTAssertEqual(r.currency, "USD")
        // EUR: net 8, refund 4*8/10 = 3.2 -> 4.8; fallback USD order: 20
        XCTAssertEqual(r.weeklyRevenue[11], 24.8, accuracy: 0.001)
        XCTAssertEqual(r.refunds30d, 3.2, accuracy: 0.001)
    }

    func testEmptyAccount() async throws {
        let (r, _) = try await run([empty("/v1/subscriptions"), empty("/v1/orders"), empty("/v1/subscription-invoices")])
        XCTAssertEqual(r.mrr, 0); XCTAssertEqual(r.subscribers, 0); XCTAssertEqual(r.refunds30d, 0)
        XCTAssertEqual(r.weeklyRevenue, [Double](repeating: 0, count: 12)); XCTAssertTrue(r.plans.isEmpty)
    }

    func testUnauthorized() async {
        for code in [401, 403] {
            do { _ = try await run([MockHTTP.json("/v1/subscriptions", status: code, ["errors": []])]); XCTFail() }
            catch { XCTAssertEqual(error as? ConnectorError, .unauthorized("lemonsqueezy")); XCTAssertFalse("\(error)".contains(secret)) }
        }
    }

    func testServerError() async {
        do { _ = try await run([MockHTTP.json("/v1/subscriptions", status: 500, ["errors": []])]); XCTFail() }
        catch { XCTAssertEqual(error as? ConnectorError, .http("lemonsqueezy", 500)) }
    }

    func testMalformedBody() async {
        let bad = MockHTTP.Route(path: "/v1/subscriptions", body: Data("<html>nope".utf8))
        do { _ = try await run([bad]); XCTFail() } catch { XCTAssertEqual(error as? ConnectorError, .badResponse("lemonsqueezy")) }
        do { _ = try await run([MockHTTP.json("/v1/subscriptions", ["data": "x"])]); XCTFail() } catch { XCTAssertEqual(error as? ConnectorError, .badResponse("lemonsqueezy")) }
    }

    func assertSafe(_ m: MockHTTP, file: StaticString = #filePath, line: UInt = #line) {
        for r in m.requests {
            XCTAssertEqual(r.httpMethod, "GET", file: file, line: line)
            XCTAssertFalse(r.url!.absoluteString.contains(secret), file: file, line: line)
        }
    }

    func testRefIsAStoreOrAProductList() {
        XCTAssertNil(LemonSqueezyConnector.parseRef(nil).store)
        XCTAssertEqual(LemonSqueezyConnector.parseRef(" 42 ").store, "42")
        let p = LemonSqueezyConnector.parseRef("Product: 7, 8")
        XCTAssertNil(p.store); XCTAssertEqual(p.products, ["7", "8"])
        XCTAssertNil(LemonSqueezyConnector.parseRef("product:").products)
    }
}
