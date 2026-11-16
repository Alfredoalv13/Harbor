import Foundation

// Plausible traffic connector (read-only, GET only).
// Docs: https://plausible.io/docs/stats-api-v1 (legacy v1 Stats API: /api/v1/stats/aggregate, /timeseries, /breakdown)
//       https://plausible.io/docs/stats-api (auth and keys: "Authorization: Bearer <key>")
//
// ref format (required): the site domain registered in Plausible (site_id), e.g. "example.com".
// Self-hosted Plausible: "https://analytics.example.org|example.com" (base URL, a pipe, then the site domain).
// Without a base URL the hosted service https://plausible.io is used.
//
// Requests:
//   aggregate  period=30d, metrics=visitors,bounce_rate,visit_duration
//   timeseries period=custom, date=<today-83d>,<today> (84 days = 12 whole weeks), interval=day, metrics=visitors
//   breakdown  property=visit:source, period=30d, metrics=visitors, limit=6
// Units: bounce_rate arrives as a percentage (0...100) and is converted to 0...1; visit_duration is seconds.
// The key is only sent in the Authorization header. Nothing about individual visitors is requested or stored.
// Pagination: breakdown is limited to 6 rows by design (one page, no paging needed); timeseries/aggregate are unpaged.

public struct PlausibleConnector: TrafficConnector {
    public static let source = "plausible"
    public init() {}

    public func fetch(ref: String?, secret: String, now: Date, http: HTTPClient) async throws -> TrafficMetrics {
        let name = Self.source, label = "Plausible"
        let (base, site) = try Self.parse(ref)

        let agg = try await get(base, "aggregate", [("period", "30d"), ("metrics", "visitors,bounce_rate,visit_duration")], site, secret, http)
        guard let aggResults = agg["results"] as? [String: Any] else { throw ConnectorError.badResponse(label) }
        guard let visitors = Self.metricValue(aggResults["visitors"]) else { throw ConnectorError.badResponse(label) }
        let bounce = Self.metricValue(aggResults["bounce_rate"]).map { max(0, min(1, $0 / 100)) }
        let duration = Self.metricValue(aggResults["visit_duration"])

        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let today = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -83, to: today)!
        let fmt = DateFormatter(); fmt.calendar = cal; fmt.timeZone = cal.timeZone; fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "yyyy-MM-dd"
        let ts = try await get(base, "timeseries", [("period", "custom"), ("date", "\(fmt.string(from: start)),\(fmt.string(from: today))"), ("interval", "day"), ("metrics", "visitors")], site, secret, http)
        guard let rows = ts["results"] as? [[String: Any]] else { throw ConnectorError.badResponse(label) }
        var sums = [Double](repeating: 0, count: 12)
        for row in rows {
            guard let ds = row["date"] as? String, let d = fmt.date(from: ds) else { throw ConnectorError.badResponse(label) }
            let v = (row["visitors"] as? NSNumber)?.doubleValue ?? 0
            if let i = weekIndex(of: d, now: now) { sums[i] += v }
        }
        let weekly = sums.map { $0 / 7 }

        let bd = try await get(base, "breakdown", [("property", "visit:source"), ("period", "30d"), ("metrics", "visitors"), ("limit", "6")], site, secret, http)
        guard let bRows = bd["results"] as? [[String: Any]] else { throw ConnectorError.badResponse(label) }
        var sources: [SourceShare] = []
        if visitors > 0 {
            for r in bRows {
                guard let s = r["source"] as? String, let v = (r["visitors"] as? NSNumber)?.doubleValue else { throw ConnectorError.badResponse(label) }
                let n = s.contains("Direct / None") ? "Direct" : s
                sources.append(SourceShare(name: n, share: min(1, v / visitors)))
            }
            sources.sort { $0.share > $1.share }
            sources = Array(sources.prefix(6))
            // keep the total at or below 1
            let total = sources.reduce(0) { $0 + $1.share }
            if total > 1 { sources = sources.map { SourceShare(name: $0.name, share: $0.share / total) } }
        }

        return TrafficMetrics(source: name, visitors30d: Int(visitors.rounded()), visitorsPerDay: visitors / 30, weeklyVisitorsPerDay: weekly,
                              sources: sources, bounceRate: bounce, avgVisitSeconds: duration)
    }

    static func parse(_ ref: String?) throws -> (String, String) {
        guard let raw = ref?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { throw ConnectorError.missingRef("Plausible") }
        var base = "https://plausible.io", site = raw
        if let bar = raw.lastIndex(of: "|") {
            base = String(raw[..<bar]).trimmingCharacters(in: .whitespaces)
            site = String(raw[raw.index(after: bar)...]).trimmingCharacters(in: .whitespaces)
            while base.hasSuffix("/") { base.removeLast() }
            if base.isEmpty { base = "https://plausible.io" }
        }
        guard !site.isEmpty else { throw ConnectorError.missingRef("Plausible") }
        return (base, site)
    }

    static func metricValue(_ any: Any?) -> Double? {
        if let d = any as? [String: Any] { return (d["value"] as? NSNumber)?.doubleValue }
        return nil
    }

    private func get(_ base: String, _ endpoint: String, _ items: [(String, String)], _ site: String, _ secret: String, _ http: HTTPClient) async throws -> [String: Any] {
        guard var c = URLComponents(string: base + "/api/v1/stats/" + endpoint) else { throw ConnectorError.missingRef("Plausible") }
        c.queryItems = [URLQueryItem(name: "site_id", value: site)] + items.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = c.url else { throw ConnectorError.missingRef("Plausible") }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await http.send(req)
        if resp.statusCode == 401 || resp.statusCode == 403 { throw ConnectorError.unauthorized("Plausible") }
        guard (200..<300).contains(resp.statusCode) else { throw ConnectorError.http("Plausible", resp.statusCode) }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ConnectorError.badResponse("Plausible") }
        return obj
    }
}
