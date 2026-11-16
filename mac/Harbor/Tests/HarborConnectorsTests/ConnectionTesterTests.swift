import XCTest
@testable import HarborConnectors

private struct FakeRunner: CommandRunner { var results: [String: (Int32, String)]
    func run(_ launch: String, _ args: [String]) -> (status: Int32, out: String) { let r = results[launch] ?? (127, ""); return (r.0, r.1) } }

final class ConnectionTesterTests: XCTestCase {
    func tester(_ routes: [MockHTTP.Route] = [], keys: [String: String] = [:], runner: [String: (Int32, String)] = [:], dir: URL? = nil) -> (ConnectionTester, MockHTTP) {
        let h = MockHTTP(routes)
        return (ConnectionTester(http: h, runner: FakeRunner(results: runner), secret: { keys[$0] }, claudeProjectsDir: dir ?? URL(fileURLWithPath: "/nonexistent")), h)
    }
    func testClaudeCountsConversationsAndFailsWhenMissing() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), sub = d.appendingPathComponent("p")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data().write(to: sub.appendingPathComponent("a.jsonl")); try Data().write(to: sub.appendingPathComponent("b.jsonl"))
        let ok = await tester(dir: d).0.test("claude"); XCTAssertTrue(ok.ok); XCTAssertTrue(ok.message.contains("2"))
        let bad = await tester().0.test("claude"); XCTAssertFalse(bad.ok)
    }
    func testFolders() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: d.appendingPathComponent("Proj"), withIntermediateDirectories: true)
        let t = tester(runner: ["python3": (0, "Python 3.9")]).0
        let r1 = await t.test("folders", root: d.path); XCTAssertTrue(r1.ok)
        let r2 = await t.test("folders", root: d.path + "/nope"); XCTAssertFalse(r2.ok)
        let r3 = await tester(runner: [:]).0.test("folders", root: d.path); XCTAssertFalse(r3.ok); XCTAssertTrue(r3.message.contains("python3"))
    }
    func testGitHubViaGhAndToken() async {
        let a = await tester(runner: ["gh": (0, "Logged in")]).0.test("github"); XCTAssertTrue(a.ok)
        let b = await tester(runner: ["gh": (1, "not logged in")]).0.test("github"); XCTAssertFalse(b.ok); XCTAssertTrue(b.message.contains("not signed in"))
        let c = await tester().0.test("github"); XCTAssertFalse(c.ok); XCTAssertTrue(c.message.contains("not installed"))
        let (t, h) = tester([MockHTTP.json("/user", ["login": "octo"])], keys: ["github": "ghp_SECRETSECRET"])
        let d = await t.test("github"); XCTAssertTrue(d.ok); XCTAssertTrue(d.message.contains("octo"))
        XCTAssertFalse(h.requests[0].url!.absoluteString.contains("SECRET")); XCTAssertEqual(h.requests[0].httpMethod, "GET")
        let (t2, _) = tester([MockHTTP.json("/user", status: 401, ["message": "Bad credentials"])], keys: ["github": "x"])
        let e = await t2.test("github"); XCTAssertFalse(e.ok)
    }
    func testStripeReportsMissingPermissions() async {
        let routes: [MockHTTP.Route] = [MockHTTP.json("/v1/subscriptions", ["data": []]), MockHTTP.json("/v1/charges", status: 403, ["error": [:]]), MockHTTP.json("/v1/refunds", ["data": []]), MockHTTP.json("/v1/products", status: 403, ["error": [:]])]
        let r = await tester(routes, keys: ["stripe": "rk_live_SECRET"]).0.test("stripe")
        XCTAssertFalse(r.ok); XCTAssertTrue(r.message.contains("Charges")); XCTAssertTrue(r.message.contains("Products")); XCTAssertFalse(r.message.contains("SECRET"))
        let all = await tester(["subscriptions", "charges", "refunds", "products"].map { MockHTTP.json("/v1/\($0)", ["data": []]) }, keys: ["stripe": "rk_x"]).0.test("stripe"); XCTAssertTrue(all.ok)
        let bad = await tester([MockHTTP.json("/v1/subscriptions", status: 401, ["error": [:]])], keys: ["stripe": "rk_x"]).0.test("stripe"); XCTAssertFalse(bad.ok)
        let none = await tester().0.test("stripe"); XCTAssertFalse(none.ok)
    }
    func testLemonSqueezyAndPlausible() async {
        let ls = await tester([MockHTTP.json("/v1/users/me", ["data": [:]])], keys: ["lemonsqueezy": "k"]).0.test("lemonsqueezy"); XCTAssertTrue(ls.ok)
        let ls401 = await tester([MockHTTP.json("/v1/users/me", status: 401, ["errors": []])], keys: ["lemonsqueezy": "k"]).0.test("lemonsqueezy"); XCTAssertFalse(ls401.ok)
        let noRef = await tester(keys: ["plausible": "k"]).0.test("plausible"); XCTAssertFalse(noRef.ok); XCTAssertTrue(noRef.message.contains("site domain"))
        let pl = await tester([MockHTTP.json("/api/v1/stats/aggregate", ["results": [:]])], keys: ["plausible": "k"]).0.test("plausible", ref: "example.com"); XCTAssertTrue(pl.ok)
        let pl404 = await tester([MockHTTP.json("/api/v1/stats/aggregate", status: 400, ["error": "x"])], keys: ["plausible": "k"]).0.test("plausible", ref: "nope.com"); XCTAssertFalse(pl404.ok)
    }
    func testGAGuardsBeforeNetwork() async {
        let bad = await tester(keys: ["ga": "not json"]).0.test("ga", ref: "123"); XCTAssertFalse(bad.ok); XCTAssertTrue(bad.message.contains("service account"))
        let none = await tester().0.test("ga"); XCTAssertFalse(none.ok)
    }
}
