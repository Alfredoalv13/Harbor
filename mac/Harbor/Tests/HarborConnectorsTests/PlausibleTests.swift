import XCTest
@testable import HarborConnectors

final class PlausibleTests: XCTestCase {
    let key = "plk_SECRET_123"

    // testNow = 2026-10-15 12:00Z. 84 days: 2026-07-24 ... 2026-10-15.
    func series(_ f: (Int) -> Int) -> [[String: Any]] {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let start = cal.date(byAdding: .day, value: -83, to: cal.startOfDay(for: testNow))!
        let fmt = DateFormatter(); fmt.calendar = cal; fmt.timeZone = cal.timeZone; fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "yyyy-MM-dd"
        return (0..<84).map { ["date": fmt.string(from: cal.date(byAdding: .day, value: $0, to: start)!), "visitors": f($0)] }
    }
    func routes(visitors: Int = 3000, series s: [[String: Any]]? = nil, extra: [MockHTTP.Route] = []) -> MockHTTP {
        let p = "/api/v1/stats/"
        return MockHTTP(extra + [
            MockHTTP.json(p + "aggregate", ["results": ["visitors": ["value": visitors], "bounce_rate": ["value": 54.0], "visit_duration": ["value": 81]]]),
            MockHTTP.json(p + "timeseries", ["results": s ?? series { $0 < 77 ? 7 : 14 }]),
            MockHTTP.json(p + "breakdown", ["results": [
                ["source": "Google", "visitors": 1200], ["source": "Direct / None", "visitors": 900],
                ["source": "twitter.com", "visitors": 300]]]),
        ])
    }

    func testHappyPath() async throws {
        let http = routes()
        let m = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: http)
        XCTAssertEqual(m.source, "plausible")
        XCTAssertEqual(m.visitors30d, 3000)
        XCTAssertEqual(m.visitorsPerDay, 100, accuracy: 1e-9)
        XCTAssertEqual(m.bounceRate!, 0.54, accuracy: 1e-9)
        XCTAssertEqual(m.avgVisitSeconds, 81)
        XCTAssertEqual(m.weeklyVisitorsPerDay.count, 12)
        XCTAssertEqual(m.weeklyVisitorsPerDay[0], 7, accuracy: 1e-9)
        XCTAssertEqual(m.weeklyVisitorsPerDay[10], 7, accuracy: 1e-9)
        XCTAssertEqual(m.weeklyVisitorsPerDay[11], 14, accuracy: 1e-9)
        XCTAssertEqual(m.sources.map(\.name), ["Google", "Direct", "twitter.com"])
        XCTAssertEqual(m.sources[0].share, 0.4, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(m.sources.reduce(0) { $0 + $1.share }, 1)
        let ts = http.requests.first { $0.url!.path.hasSuffix("timeseries") }!.url!.query!
        XCTAssertTrue(ts.contains("date=2026-07-24,2026-10-15") || ts.contains("date=2026-07-24%2C2026-10-15"))
        XCTAssertTrue(http.requests.first { $0.url!.path.hasSuffix("breakdown") }!.url!.query!.contains("limit=6"))
    }

    func testRequestsAreGetAndSecretOnlyInHeader() async throws {
        let http = routes()
        _ = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: http)
        XCTAssertEqual(http.requests.count, 3)
        for r in http.requests {
            XCTAssertEqual(r.httpMethod, "GET")
            XCTAssertFalse(r.url!.absoluteString.contains(key))
            XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer \(key)")
            XCTAssertNil(r.httpBody)
            XCTAssertEqual(r.url!.host, "plausible.io")
            XCTAssertTrue(r.url!.query!.contains("site_id=example.com"))
        }
    }

    func testSelfHostedRef() async throws {
        let http = routes()
        _ = try await PlausibleConnector().fetch(ref: "https://stats.myhost.org/|example.com", secret: key, now: testNow, http: http)
        for r in http.requests { XCTAssertEqual(r.url!.host, "stats.myhost.org"); XCTAssertTrue(r.url!.query!.contains("site_id=example.com")) }
    }

    func testMissingRef() async {
        for ref in [nil, "", "  ", "https://h.org|"] as [String?] {
            do { _ = try await PlausibleConnector().fetch(ref: ref, secret: key, now: testNow, http: routes()); XCTFail() }
            catch { XCTAssertEqual(error as? ConnectorError, .missingRef("Plausible")) }
        }
    }

    func testEmptyAccount() async throws {
        let http = MockHTTP([
            MockHTTP.json("/api/v1/stats/aggregate", ["results": ["visitors": ["value": 0], "bounce_rate": ["value": NSNull()], "visit_duration": ["value": NSNull()]]]),
            MockHTTP.json("/api/v1/stats/timeseries", ["results": series { _ in 0 }]),
            MockHTTP.json("/api/v1/stats/breakdown", ["results": []]),
        ])
        let m = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: http)
        XCTAssertEqual(m.visitors30d, 0)
        XCTAssertEqual(m.weeklyVisitorsPerDay, [Double](repeating: 0, count: 12))
        XCTAssertTrue(m.sources.isEmpty)
        XCTAssertNil(m.bounceRate); XCTAssertNil(m.avgVisitSeconds)
    }

    func testDirectNoneWithParensAndSixLimit() async throws {
        let http = MockHTTP([
            MockHTTP.json("/api/v1/stats/aggregate", ["results": ["visitors": ["value": 100], "bounce_rate": ["value": 10], "visit_duration": ["value": 5]]]),
            MockHTTP.json("/api/v1/stats/timeseries", ["results": series { _ in 1 }]),
            MockHTTP.json("/api/v1/stats/breakdown", ["results": (0..<8).map { ["source": $0 == 0 ? "(Direct / None)" : "s\($0)", "visitors": 20 - $0] }]),
        ])
        let m = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: http)
        XCTAssertEqual(m.sources.count, 6)
        XCTAssertEqual(m.sources[0].name, "Direct")
    }

    func test401And403() async {
        for code in [401, 403] {
            let http = MockHTTP([MockHTTP.json("/api/v1/stats/aggregate", status: code, ["error": "no"])])
            do { _ = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: http); XCTFail() }
            catch { XCTAssertEqual(error as? ConnectorError, .unauthorized("Plausible")); XCTAssertFalse("\(error)".contains(key)) }
        }
    }

    func test500() async {
        let http = MockHTTP([MockHTTP.json("/api/v1/stats/aggregate", status: 500, ["error": "boom"])])
        do { _ = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: http); XCTFail() }
        catch { XCTAssertEqual(error as? ConnectorError, .http("Plausible", 500)) }
    }

    func testMalformedBody() async {
        let bad = MockHTTP([MockHTTP.Route(path: "/api/v1/stats/aggregate", body: Data("<html>".utf8))])
        do { _ = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: bad); XCTFail() }
        catch { XCTAssertEqual(error as? ConnectorError, .badResponse("Plausible")) }
        let wrongShape = MockHTTP([MockHTTP.json("/api/v1/stats/aggregate", ["results": ["nope": 1]])])
        do { _ = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: wrongShape); XCTFail() }
        catch { XCTAssertEqual(error as? ConnectorError, .badResponse("Plausible")) }
    }

    func testFailureLaterInSequenceIsReported() async {
        let http = MockHTTP([
            MockHTTP.json("/api/v1/stats/aggregate", ["results": ["visitors": ["value": 5], "bounce_rate": ["value": 1], "visit_duration": ["value": 1]]]),
            MockHTTP.json("/api/v1/stats/timeseries", status: 500, ["error": "x"]),
        ])
        do { _ = try await PlausibleConnector().fetch(ref: "example.com", secret: key, now: testNow, http: http); XCTFail() }
        catch { XCTAssertEqual(error as? ConnectorError, .http("Plausible", 500)) }
    }
}
