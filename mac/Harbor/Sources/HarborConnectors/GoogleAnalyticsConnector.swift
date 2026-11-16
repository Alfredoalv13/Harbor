import Foundation
import Security

// Google Analytics 4 traffic connector (Data API v1beta), read-only.
// Docs:
//   https://developers.google.com/analytics/devguides/reporting/data/v1/rest/v1beta/properties/runReport
//   https://developers.google.com/analytics/devguides/reporting/data/v1/api-schema
//   https://developers.google.com/identity/protocols/oauth2/service-account  (JWT bearer flow, RS256)
//   https://developers.google.com/identity/protocols/oauth2/scopes#analyticsdata  (analytics.readonly)
//
// The secret is a service-account JSON key. Its email must be added as a Viewer on the GA4 property.
// Requests: one POST to the token endpoint (JWT bearer grant, the only non-report POST) and POSTs to
// properties/{id}:runReport, which is a read-only report call despite the verb.
// The private key only ever signs the JWT locally; it is never sent. The access token goes in the Authorization header.
// Report paging: capped at 20 pages (offset/limit) per report to bound work on huge accounts.

public struct GoogleAnalyticsConnector: TrafficConnector {
    public static let source = "ga"
    static let scope = "https://www.googleapis.com/auth/analytics.readonly"
    static let defaultTokenURI = "https://oauth2.googleapis.com/token"
    static let maxPages = 20
    let pageSize: Int

    public init() { self.pageSize = 10_000 }
    init(pageSize: Int) { self.pageSize = pageSize }

    public func fetch(ref: String?, secret: String, now: Date, http: HTTPClient) async throws -> TrafficMetrics {
        let name = Self.source
        guard let ref = ref?.trimmingCharacters(in: .whitespaces), !ref.isEmpty, ref.allSatisfy(\.isASCII), ref.allSatisfy(\.isNumber)
        else { throw ConnectorError.missingRef(name) }

        let key = try Self.parseKey(secret)
        let token = try await accessToken(key: key, now: now, http: http)
        let reportURL = URL(string: "https://analyticsdata.googleapis.com/v1beta/properties/\(ref):runReport")!

        // 1. Totals, last 30 days (no dimension: a single row).
        let totalsRows = try await report(reportURL, token, http, [
            "dateRanges": [["startDate": "29daysAgo", "endDate": "today"]],
            "metrics": [["name": "totalUsers"], ["name": "bounceRate"], ["name": "averageSessionDuration"]],
        ]).rows
        var visitors = 0; var bounce: Double? = nil; var avg: Double? = nil
        if let row = totalsRows.first {
            guard row.metrics.count >= 3 else { throw ConnectorError.badResponse(name) }
            visitors = Int(row.metrics[0].rounded()); bounce = row.metrics[1]; avg = row.metrics[2]
        }

        // 2. Users per day over 84 days, bucketed into 12 weeks.
        // GA4 "date" values are calendar days in the property's reporting time zone (response metadata.timeZone), and
        // "today" is that zone's today. So bucket by whole calendar days in that zone, not by UTC instants.
        let dayReport = try await report(reportURL, token, http, [
            "dateRanges": [["startDate": "83daysAgo", "endDate": "today"]],
            "dimensions": [["name": "date"]],
            "metrics": [["name": "totalUsers"]],
        ])
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = dayReport.timeZone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "UTC")!
        let today = cal.startOfDay(for: now)
        var weeks = [Double](repeating: 0, count: 12)
        for row in dayReport.rows {
            guard let d = row.dims.first, let date = Self.parseDate(d, calendar: cal), let m = row.metrics.first else { throw ConnectorError.badResponse(name) }
            guard let days = cal.dateComponents([.day], from: date, to: today).day, days >= 0 else { continue }
            let w = days / 7
            if w < 12 { weeks[11 - w] += m }
        }
        weeks = weeks.map { $0 / 7 }

        // 3. Users by default channel group, last 30 days.
        let chanRows = try await report(reportURL, token, http, [
            "dateRanges": [["startDate": "29daysAgo", "endDate": "today"]],
            "dimensions": [["name": "sessionDefaultChannelGroup"]],
            "metrics": [["name": "totalUsers"]],
            "orderBys": [["metric": ["metricName": "totalUsers"], "desc": true]],
        ]).rows
        var channels: [(String, Double)] = []
        for row in chanRows {
            guard let n = row.dims.first, let m = row.metrics.first else { throw ConnectorError.badResponse(name) }
            channels.append((n.isEmpty ? "(unknown)" : n, m))
        }
        // A user can appear in several channels, so normalise by the channel sum to keep shares <= 1.
        let sum = channels.reduce(0) { $0 + $1.1 }
        let sources: [SourceShare] = sum > 0
            ? channels.sorted { $0.1 > $1.1 }.prefix(6).map { SourceShare(name: $0.0, share: $0.1 / sum) } : []

        return TrafficMetrics(source: name, visitors30d: visitors, visitorsPerDay: Double(visitors) / 30, weeklyVisitorsPerDay: weeks,
                              sources: sources, bounceRate: bounce, avgVisitSeconds: avg)
    }

    // MARK: Reports

    struct Row { var dims: [String]; var metrics: [Double] }

    private func report(_ url: URL, _ token: String, _ http: HTTPClient, _ base: [String: Any]) async throws -> (rows: [Row], timeZone: String?) {
        var out: [Row] = []
        var tz: String? = nil
        var offset = 0
        for _ in 0..<Self.maxPages {
            var body = base; body["limit"] = pageSize; body["offset"] = offset
            var req = URLRequest(url: url); req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let data = try Self.check(await http.send(req))
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw ConnectorError.badResponse(Self.source) }
            if tz == nil { tz = (obj["metadata"] as? [String: Any])?["timeZone"] as? String }
            let rows = obj["rows"] as? [[String: Any]] ?? []   // GA omits "rows" entirely when there is no data
            for r in rows {
                let dims = (r["dimensionValues"] as? [[String: Any]] ?? []).map { $0["value"] as? String ?? "" }
                var ms: [Double] = []
                for m in r["metricValues"] as? [[String: Any]] ?? [] {
                    guard let s = m["value"] as? String, let v = Double(s) else { throw ConnectorError.badResponse(Self.source) }
                    ms.append(v)
                }
                out.append(Row(dims: dims, metrics: ms))
            }
            offset += rows.count
            let total = (obj["rowCount"] as? Int) ?? (obj["rowCount"] as? Double).map(Int.init) ?? offset
            if rows.isEmpty || offset >= total { break }
        }
        return (out, tz)
    }

    private static func check(_ result: (Data, HTTPURLResponse)) throws -> Data {
        switch result.1.statusCode {
        case 200..<300: return result.0
        case 401, 403: throw ConnectorError.unauthorized(source)
        default: throw ConnectorError.http(source, result.1.statusCode)
        }
    }

    // MARK: Auth

    struct ServiceKey { var email: String; var privateKey: SecKey; var tokenURI: URL }

    private func accessToken(key: ServiceKey, now: Date, http: HTTPClient) async throws -> String {
        let iat = Int(now.timeIntervalSince1970)
        let jwt = try Self.makeJWT(key: key, iat: iat)
        var req = URLRequest(url: key.tokenURI); req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        let grant = "urn:ietf:params:oauth:grant-type:jwt-bearer".addingPercentEncoding(withAllowedCharacters: allowed)!
        req.httpBody = Data("grant_type=\(grant)&assertion=\(jwt)".utf8)
        let (data, resp) = try await http.send(req)
        // 400 (invalid_grant / invalid_client) from the token endpoint means the key is bad: report as unauthorized.
        if resp.statusCode == 400 { throw ConnectorError.unauthorized(Self.source) }
        let body = try Self.check((data, resp))
        guard let obj = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let t = obj["access_token"] as? String, !t.isEmpty else { throw ConnectorError.badResponse(Self.source) }
        return t
    }

    static func makeJWT(key: ServiceKey, iat: Int) throws -> String {
        let header: [String: Any] = ["alg": "RS256", "typ": "JWT"]
        let claims: [String: Any] = ["iss": key.email, "scope": scope, "aud": key.tokenURI.absoluteString, "iat": iat, "exp": iat + 3600]
        let h = b64url(try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys]))
        let c = b64url(try JSONSerialization.data(withJSONObject: claims, options: [.sortedKeys]))
        let signingInput = "\(h).\(c)"
        var err: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(key.privateKey, .rsaSignatureMessagePKCS1v15SHA256, Data(signingInput.utf8) as CFData, &err) as Data?
        else { throw ConnectorError.badResponse(source) }
        return "\(signingInput).\(b64url(sig))"
    }

    static func parseKey(_ secret: String) throws -> ServiceKey {
        guard let data = secret.data(using: .utf8), let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let email = obj["client_email"] as? String, let pem = obj["private_key"] as? String
        else { throw ConnectorError.badResponse(source) }
        // Only send the signed assertion to a Google host; otherwise fall back to the standard endpoint.
        var uri = URL(string: defaultTokenURI)!
        if let s = obj["token_uri"] as? String, let u = URL(string: s), u.scheme == "https", let h = u.host, h == "googleapis.com" || h.hasSuffix(".googleapis.com") { uri = u }
        let b64 = pem.components(separatedBy: .newlines).filter { !$0.hasPrefix("-----") }.joined()
        guard let der = Data(base64Encoded: b64), let pkcs1 = unwrapPKCS8(der) else { throw ConnectorError.badResponse(source) }
        let attrs: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        guard let sk = SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, nil) else { throw ConnectorError.badResponse(source) }
        return ServiceKey(email: email, privateKey: sk, tokenURI: uri)
    }

    /// PKCS#8 PrivateKeyInfo -> inner PKCS#1 RSAPrivateKey bytes (what SecKeyCreateWithData wants). Passes PKCS#1 through.
    static func unwrapPKCS8(_ der: Data) -> Data? {
        let b = [UInt8](der); var i = 0
        func readLen() -> Int? {
            guard i < b.count else { return nil }
            let f = Int(b[i]); i += 1
            if f < 0x80 { return f }
            let n = f & 0x7f; guard n > 0, n <= 4, i + n <= b.count else { return nil }
            var v = 0; for _ in 0..<n { v = v << 8 | Int(b[i]); i += 1 }
            return v
        }
        func expect(_ tag: UInt8) -> Int? { guard i < b.count, b[i] == tag else { return nil }; i += 1; return readLen() }
        guard expect(0x30) != nil else { return nil }
        let afterSeq = i
        guard let vl = expect(0x02), i + vl <= b.count else { return nil }
        if vl > 1 || b[i] != 0 { return der }            // first INTEGER is the RSA modulus: already PKCS#1
        i += vl
        guard let al = expect(0x30), i + al <= b.count else { return nil }
        i += al
        guard let ol = expect(0x04), i + ol <= b.count else { return nil }
        _ = afterSeq
        return Data(b[i..<(i + ol)])
    }

    static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// GA "date" dimension: YYYYMMDD, taken as local midnight in the given calendar's (property) time zone.
    static func parseDate(_ s: String, calendar cal: Calendar) -> Date? {
        guard s.count == 8, let n = Int(s) else { return nil }
        var c = DateComponents(); c.year = n / 10000; c.month = n / 100 % 100; c.day = n % 100
        return cal.date(from: c)
    }
}
