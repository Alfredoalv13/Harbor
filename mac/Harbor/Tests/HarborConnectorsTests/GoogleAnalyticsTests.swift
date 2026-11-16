import XCTest
import Security
@testable import HarborConnectors

/// Dispatches on the request body (all GA reports share one URL), honouring limit/offset like the real API.
final class GAMock: HTTPClient {
    var totals: [String: Any]? = nil          // full response for the no-dimension report
    var dayRows: [[String: Any]] = []
    var channelRows: [[String: Any]] = []
    var timeZone = "America/New_York"         // metadata.timeZone returned by every report
    var tokenStatus = 200
    var reportStatus = 200
    var reportBody: Data? = nil               // overrides report bodies (malformed tests)
    private(set) var requests: [URLRequest] = []

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let url = request.url!
        func resp(_ code: Int, _ obj: Any) -> (Data, HTTPURLResponse) {
            (try! JSONSerialization.data(withJSONObject: obj), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
        if url.host == "oauth2.googleapis.com" {
            return tokenStatus == 200 ? resp(200, ["access_token": "ya29.test-token", "expires_in": 3599, "token_type": "Bearer"])
                                      : resp(tokenStatus, ["error": "invalid_grant"])
        }
        guard url.path == "/v1beta/properties/123456789:runReport" else { return resp(404, ["error": "no route"]) }
        if reportStatus != 200 { return resp(reportStatus, ["error": ["code": reportStatus]]) }
        if let b = reportBody { return (b, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!) }
        let body = try! JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let dims = (body["dimensions"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        let limit = body["limit"] as! Int, offset = body["offset"] as! Int
        func page(_ all: [[String: Any]], _ dh: [String], _ mh: [String]) -> (Data, HTTPURLResponse) {
            let slice = Array(all.dropFirst(offset).prefix(limit))
            var o: [String: Any] = ["dimensionHeaders": dh.map { ["name": $0] }, "metricHeaders": mh.map { ["name": $0, "type": "TYPE_INTEGER"] },
                                    "rowCount": all.count, "metadata": ["currencyCode": "USD", "timeZone": timeZone], "kind": "analyticsData#runReport"]
            if !slice.isEmpty { o["rows"] = slice }
            return resp(200, o)
        }
        switch dims {
        case []: return resp(200, totals ?? ["metricHeaders": [], "rowCount": 0, "kind": "analyticsData#runReport"])
        case ["date"]: return page(dayRows, ["date"], ["totalUsers"])
        case ["sessionDefaultChannelGroup"]: return page(channelRows, ["sessionDefaultChannelGroup"], ["totalUsers"])
        default: return resp(400, ["error": "unexpected"])
        }
    }
}

final class GoogleAnalyticsTests: XCTestCase {
    // MARK: fixtures

    static let (secret, pemBody, publicKey): (String, String, SecKey) = makeServiceAccount()

    static func derLen(_ n: Int) -> [UInt8] { n < 128 ? [UInt8(n)] : n < 256 ? [0x81, UInt8(n)] : [0x82, UInt8(n >> 8), UInt8(n & 0xff)] }

    static func makeServiceAccount() -> (String, String, SecKey) {
        let attrs: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048]
        let priv = SecKeyCreateRandomKey(attrs as CFDictionary, nil)!
        let pkcs1 = SecKeyCopyExternalRepresentation(priv, nil)! as Data
        let algId: [UInt8] = [0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00]
        let octet: [UInt8] = [0x04] + derLen(pkcs1.count) + [UInt8](pkcs1)
        let inner: [UInt8] = [0x02, 0x01, 0x00] + algId + octet
        let der = Data([0x30] + derLen(inner.count) + inner)
        let b64 = der.base64EncodedString()
        let chars = Array(b64)
        let lines = stride(from: 0, to: chars.count, by: 64).map { String(chars[$0..<min($0 + 64, chars.count)]) }
        let pem = "-----BEGIN PRIVATE KEY-----\n" + lines.joined(separator: "\n") + "\n-----END PRIVATE KEY-----\n"
        let json: [String: Any] = ["type": "service_account", "project_id": "harbor", "private_key_id": "abc123",
                                   "private_key": pem, "client_email": "reader@harbor.iam.gserviceaccount.com", "client_id": "1122334455",
                                   "token_uri": "https://oauth2.googleapis.com/token"]
        return (String(data: try! JSONSerialization.data(withJSONObject: json), encoding: .utf8)!, b64, SecKeyCopyPublicKey(priv)!)
    }

    static func ymd(daysAgo d: Int) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let date = cal.date(byAdding: .day, value: -d, to: testNow)!
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year!, c.month!, c.day!)
    }
    static func row(_ dim: String, _ v: Int) -> [String: Any] { ["dimensionValues": [["value": dim]], "metricValues": [["value": String(v)]]] }
    /// Oldest first like GA. Current week 10/day, previous week 20/day, everything older 1/day.
    static func dayRows() -> [[String: Any]] {
        (0..<84).reversed().map { d in row(ymd(daysAgo: d), d < 7 ? 10 : d < 14 ? 20 : 1) }
    }
    static let totalsFixture: [String: Any] = [
        "dimensionHeaders": [], "metricHeaders": [["name": "totalUsers", "type": "TYPE_INTEGER"], ["name": "bounceRate", "type": "TYPE_FLOAT"],
                                                   ["name": "averageSessionDuration", "type": "TYPE_SECONDS"]],
        "rows": [["metricValues": [["value": "3000"], ["value": "0.4231"], ["value": "95.5"]]]], "rowCount": 1,
        "metadata": ["currencyCode": "USD", "timeZone": "America/New_York"], "kind": "analyticsData#runReport"]

    func mock() -> GAMock {
        let m = GAMock(); m.totals = Self.totalsFixture; m.dayRows = Self.dayRows()
        m.channelRows = [Self.row("Direct", 1000), Self.row("Organic Search", 1500), Self.row("Referral", 300), Self.row("Organic Social", 200)]
        return m
    }
    func run(_ m: GAMock, ref: String? = "123456789", secret: String? = nil, pageSize: Int = 10_000) async throws -> TrafficMetrics {
        try await GoogleAnalyticsConnector(pageSize: pageSize).fetch(ref: ref, secret: secret ?? Self.secret, now: testNow, http: m)
    }
    func assertThrows(_ expected: ConnectorError, _ block: () async throws -> Any, file: StaticString = #filePath, line: UInt = #line) async {
        do { _ = try await block(); XCTFail("expected \(expected)", file: file, line: line) }
        catch let e as ConnectorError { XCTAssertEqual(e, expected, file: file, line: line) }
        catch { XCTFail("wrong error \(error)", file: file, line: line) }
    }

    // MARK: tests

    func testHappyPath() async throws {
        let t = try await run(mock())
        XCTAssertEqual(t.source, "ga")
        XCTAssertEqual(t.visitors30d, 3000)
        XCTAssertEqual(t.visitorsPerDay, 100, accuracy: 1e-9)
        XCTAssertEqual(t.bounceRate!, 0.4231, accuracy: 1e-9)
        XCTAssertEqual(t.avgVisitSeconds!, 95.5, accuracy: 1e-9)
        XCTAssertEqual(t.weeklyVisitorsPerDay.count, 12)
        XCTAssertEqual(t.weeklyVisitorsPerDay[11], 10, accuracy: 1e-9)
        XCTAssertEqual(t.weeklyVisitorsPerDay[10], 20, accuracy: 1e-9)
        XCTAssertEqual(t.weeklyVisitorsPerDay[0], 1, accuracy: 1e-9)
        XCTAssertEqual(t.sources.map(\.name), ["Organic Search", "Direct", "Referral", "Organic Social"])
        XCTAssertEqual(t.sources[0].share, 0.5, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(t.sources.reduce(0) { $0 + $1.share }, 1 + 1e-9)
    }

    func testPaginationFetchesAllPages() async throws {
        let m = mock()
        let t = try await run(m, pageSize: 20)   // 84 day rows -> 5 pages
        XCTAssertEqual(t.weeklyVisitorsPerDay[11], 10, accuracy: 1e-9)
        XCTAssertEqual(t.weeklyVisitorsPerDay[0], 1, accuracy: 1e-9)
        let dayPages = m.requests.filter { ($0.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? "").contains("\"date\"") }
        XCTAssertEqual(dayPages.count, 5)
    }

    func testPaginationIsCappedAt20Pages() async throws {
        let m = mock()
        m.dayRows = (0..<84).map { _ in Self.row(Self.ymd(daysAgo: 0), 1) }
        _ = try await run(m, pageSize: 1)
        let dayPages = m.requests.filter { ($0.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? "").contains("\"date\"") }
        XCTAssertEqual(dayPages.count, 20)
    }

    func testWeekBucketingIgnoresOldDaysAndPartialData() async throws {
        let m = mock()
        // A day outside the 84-day window is ignored; a single day in the oldest week yields users/7.
        m.dayRows = [Self.row(Self.ymd(daysAgo: 90), 500), Self.row(Self.ymd(daysAgo: 83), 14)]
        let t = try await run(m)
        XCTAssertEqual(t.weeklyVisitorsPerDay[0], 2, accuracy: 1e-9)
        XCTAssertEqual(t.weeklyVisitorsPerDay.dropFirst().reduce(0, +), 0, accuracy: 1e-9)
    }

    /// Property in Asia/Tokyo (UTC+9); `now` is 15:30Z, which is already the next calendar day (Oct 16, 00:30) there.
    /// The UTC instant for Tokyo's "today" midnight is 15:00Z, i.e. earlier than now, but the 7-day boundaries must
    /// follow Tokyo days, and rows for Tokyo-today must not be dropped.
    func testTimeZoneEastOfUTCKeepsTodayAndAlignsWeeks() async throws {
        let now = ISO8601DateFormatter().date(from: "2026-10-15T15:30:00Z")!
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        func tokyo(_ d: Int) -> String {
            let c = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: -d, to: now)!)
            return String(format: "%04d%02d%02d", c.year!, c.month!, c.day!)
        }
        XCTAssertEqual(tokyo(0), "20261016")
        let m = mock(); m.timeZone = "Asia/Tokyo"
        m.dayRows = (0..<84).reversed().map { d in Self.row(tokyo(d), d < 7 ? 10 : 1) }
        let t = try await GoogleAnalyticsConnector().fetch(ref: "123456789", secret: Self.secret, now: now, http: m)
        XCTAssertEqual(t.weeklyVisitorsPerDay[11], 10, accuracy: 1e-9)   // includes Tokyo-today (20261016)
        XCTAssertEqual(t.weeklyVisitorsPerDay[10], 1, accuracy: 1e-9)
        XCTAssertEqual(t.weeklyVisitorsPerDay[0], 1, accuracy: 1e-9)
    }

    /// A property west of UTC: `now` is 03:00Z Oct 16, but New York's today is still Oct 15.
    func testTimeZoneWestOfUTC() async throws {
        let now = ISO8601DateFormatter().date(from: "2026-10-16T03:00:00Z")!
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
        func ny(_ d: Int) -> String {
            let c = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: -d, to: now)!)
            return String(format: "%04d%02d%02d", c.year!, c.month!, c.day!)
        }
        XCTAssertEqual(ny(0), "20261015")
        let m = mock()
        m.dayRows = [Self.row(ny(0), 14), Self.row(ny(7), 21)]
        let t = try await GoogleAnalyticsConnector().fetch(ref: "123456789", secret: Self.secret, now: now, http: m)
        XCTAssertEqual(t.weeklyVisitorsPerDay[11], 2, accuracy: 1e-9)
        XCTAssertEqual(t.weeklyVisitorsPerDay[10], 3, accuracy: 1e-9)
    }

    func testChannelsCappedAtSixAndSharesNormalised() async throws {
        let m = mock()
        m.channelRows = (1...9).map { Self.row("Ch\($0)", 100 * $0) }
        let t = try await run(m)
        XCTAssertEqual(t.sources.count, 6)
        XCTAssertEqual(t.sources.first?.name, "Ch9")
        XCTAssertLessThanOrEqual(t.sources.reduce(0) { $0 + $1.share }, 1)
    }

    func testEmptyAccount() async throws {
        let m = GAMock()   // every report returns no "rows"
        let t = try await run(m)
        XCTAssertEqual(t.visitors30d, 0)
        XCTAssertEqual(t.visitorsPerDay, 0)
        XCTAssertEqual(t.weeklyVisitorsPerDay, [Double](repeating: 0, count: 12))
        XCTAssertTrue(t.sources.isEmpty)
        XCTAssertNil(t.bounceRate); XCTAssertNil(t.avgVisitSeconds)
    }

    func testMissingRef() async {
        await assertThrows(.missingRef("ga")) { try await self.run(self.mock(), ref: nil) }
        await assertThrows(.missingRef("ga")) { try await self.run(self.mock(), ref: "  ") }
        await assertThrows(.missingRef("ga")) { try await self.run(self.mock(), ref: "../evil") }
    }

    func testUnauthorizedOnReport() async {
        for code in [401, 403] {
            let m = mock(); m.reportStatus = code
            await assertThrows(.unauthorized("ga")) { try await self.run(m) }
        }
    }

    func testUnauthorizedOnTokenExchange() async {
        for code in [400, 401] {
            let m = mock(); m.tokenStatus = code
            await assertThrows(.unauthorized("ga")) { try await self.run(m) }
        }
    }

    func testServerError() async {
        let m = mock(); m.reportStatus = 500
        await assertThrows(.http("ga", 500)) { try await self.run(m) }
        let t = mock(); t.tokenStatus = 503
        await assertThrows(.http("ga", 503)) { try await self.run(t) }
    }

    func testMalformedBodies() async {
        let m = mock(); m.reportBody = Data("<html>nope</html>".utf8)
        await assertThrows(.badResponse("ga")) { try await self.run(m) }
        let n = mock(); n.totals = ["rows": [["metricValues": [["value": "abc"], ["value": "0"], ["value": "0"]]]]]
        await assertThrows(.badResponse("ga")) { try await self.run(n) }
        let o = mock(); o.dayRows = [Self.row("not-a-date", 3)]
        await assertThrows(.badResponse("ga")) { try await self.run(o) }
    }

    func testBadServiceAccountKey() async {
        await assertThrows(.badResponse("ga")) { try await self.run(self.mock(), secret: "not json") }
        await assertThrows(.badResponse("ga")) { try await self.run(self.mock(), secret: "{\"client_email\":\"a@b.c\",\"private_key\":\"-----BEGIN PRIVATE KEY-----\\nAAAA\\n-----END PRIVATE KEY-----\"}") }
    }

    func testMethodsAndSecretHygiene() async throws {
        let m = mock()
        _ = try await run(m)
        XCTAssertEqual(m.requests.count, 1 + 3)   // token + three reports
        var tokenPosts = 0
        for r in m.requests {
            XCTAssertEqual(r.httpMethod, "POST")
            let url = r.url!.absoluteString
            if r.url!.host == "oauth2.googleapis.com" { tokenPosts += 1 } else {
                XCTAssertTrue(url.hasPrefix("https://analyticsdata.googleapis.com/v1beta/properties/123456789:runReport"))
                XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer ya29.test-token")
            }
            // Secrets never in URLs, bodies or other headers.
            let body = r.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let hay = [url, body, r.allHTTPHeaderFields?.filter { $0.key != "Authorization" }.description ?? ""].joined(separator: "\n")
            let keyChunk = String(Self.pemBody.prefix(60))
            XCTAssertFalse(hay.contains(keyChunk))
            XCTAssertFalse(hay.contains("BEGIN PRIVATE KEY"))
            XCTAssertFalse(url.contains("ya29")); XCTAssertFalse(url.contains("assertion")); XCTAssertFalse(url.contains("private_key"))
        }
        XCTAssertEqual(tokenPosts, 1)
    }

    func testJWTShapeAndSignature() async throws {
        let m = mock()
        _ = try await run(m)
        let tokenReq = m.requests.first { $0.url!.host == "oauth2.googleapis.com" }!
        XCTAssertEqual(tokenReq.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        let body = String(data: tokenReq.httpBody!, encoding: .utf8)!
        XCTAssertTrue(body.hasPrefix("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion="))
        let jwt = String(body.dropFirst(body.range(of: "assertion=")!.upperBound.utf16Offset(in: body)))
        let parts = jwt.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(parts.count, 3)
        let urlSafe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        for p in parts { XCTAssertFalse(p.isEmpty); XCTAssertTrue(p.unicodeScalars.allSatisfy(urlSafe.contains), "not base64url: \(p)") }
        func decode(_ s: String) -> Data {
            var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while t.count % 4 != 0 { t += "=" }
            return Data(base64Encoded: t)!
        }
        let header = try JSONSerialization.jsonObject(with: decode(parts[0])) as! [String: Any]
        let claims = try JSONSerialization.jsonObject(with: decode(parts[1])) as! [String: Any]
        XCTAssertEqual(header["alg"] as? String, "RS256"); XCTAssertEqual(header["typ"] as? String, "JWT")
        XCTAssertEqual(claims["iss"] as? String, "reader@harbor.iam.gserviceaccount.com")
        XCTAssertEqual(claims["scope"] as? String, "https://www.googleapis.com/auth/analytics.readonly")
        XCTAssertEqual(claims["aud"] as? String, "https://oauth2.googleapis.com/token")
        let iat = claims["iat"] as! Int, exp = claims["exp"] as! Int
        XCTAssertEqual(iat, Int(testNow.timeIntervalSince1970)); XCTAssertEqual(exp - iat, 3600)
        // The signature must verify against the public half of the throwaway key.
        var err: Unmanaged<CFError>?
        XCTAssertTrue(SecKeyVerifySignature(Self.publicKey, .rsaSignatureMessagePKCS1v15SHA256, Data("\(parts[0]).\(parts[1])".utf8) as CFData, decode(parts[2]) as CFData, &err))
    }

    func testForeignTokenURIIsIgnored() async throws {
        let evil = Self.secret.replacingOccurrences(of: "https://oauth2.googleapis.com/token", with: "https://evil.example.com/steal")
        let m = mock()
        _ = try await run(m, secret: evil)
        XCTAssertFalse(m.requests.contains { $0.url!.host == "evil.example.com" })
        XCTAssertTrue(m.requests.contains { $0.url!.host == "oauth2.googleapis.com" })
    }

    func testErrorsNeverContainSecret() async {
        let m = mock(); m.reportStatus = 500
        do { _ = try await run(m) } catch {
            let s = "\(error)"
            XCTAssertFalse(s.contains(Self.pemBody.prefix(40))); XCTAssertFalse(s.contains("ya29"))
        }
    }
}
