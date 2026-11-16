import Foundation

// Stripe revenue connector (read-only: GET requests only, restricted key sent only in the Authorization header).
//
// API docs:
//   https://docs.stripe.com/api/subscriptions/list          (status=active|trialing|canceled|all, created[gte]; default excludes canceled; items.data[].price, quantity, ended_at)
//   https://docs.stripe.com/api/charges/list                (weekly net revenue: amount - amount_refunded)
//   https://docs.stripe.com/api/refunds/list                (30 day refunds)
//   https://docs.stripe.com/api/products/list               (product id -> name for the plan breakdown)
//   https://docs.stripe.com/api/pagination                  (cursor pagination: limit, starting_after, has_more)
//   https://docs.stripe.com/currencies#zero-decimal         (zero and three decimal currencies)
//
// Key permissions: a restricted key (rk_) needs read access to Subscriptions, Charges and Refunds. Read access to Products
// is optional: without it, plans whose price has no nickname are grouped under "Other".
// Currency note: UGX (like ISK) is zero-decimal in practice but Stripe requires it as a two-decimal amount (5 UGX = 500),
// so it uses the default divisor of 100. See the "Special cases" table on the currencies page.
//
// Assumptions:
//  - `ref` is an optional product id. It filters subscriptions (MRR, subscribers, new, churned, plans). Charges and refunds
//    are not linked to a product, so weekly revenue and refunds are account wide whatever the ref.
//  - Only one currency is reported: the one with the highest MRR (or the first charge's currency when there are no
//    subscriptions, else USD). Amounts in other currencies are ignored; there is no FX conversion.
//  - Metered usage prices and tiered prices with no flat unit amount cannot be priced up front and are skipped. Discounts are ignored.
//  - Pagination is capped at 20 pages of 100 objects per list (2000 objects), to bound work and rate limit use.
//  - Only counts and plan/product names are kept. Customer ids, names and emails are never read into the result.

public struct StripeConnector: RevenueConnector {
    public static let source = "stripe"
    public init() {}

    static let base = "https://api.stripe.com"
    static let maxPages = 20
    static let zeroDecimal: Set<String> = ["bif", "clp", "djf", "gnf", "jpy", "kmf", "krw", "mga", "pyg", "rwf", "vnd", "vuv", "xaf", "xof", "xpf"]
    static let threeDecimal: Set<String> = ["bhd", "jod", "kwd", "omr", "tnd"]

    static func divisor(_ currency: String) -> Double {
        let c = currency.lowercased()
        return zeroDecimal.contains(c) ? 1 : (threeDecimal.contains(c) ? 1000 : 100)
    }

    private struct LineItem { var product: String?; var name: String?; var needsProductName: Bool; var monthly: Double; var currency: String }

    public func fetch(ref: String?, secret: String, now: Date, http: HTTPClient) async throws -> RevenueMetrics {
        let ref = (ref?.isEmpty ?? true) ? nil : ref
        let s = Self.source
        let cutoff30 = now.addingTimeInterval(-30 * 86_400)

        // 1. Subscriptions. Fetched as separate lists so the 20 page cap cannot cut off live subscriptions:
        //  - status=active and status=trialing hold all MRR and subscriber data (each capped at 2000, far above live counts)
        //  - status=all with created[gte]=30 days ago holds every new subscription (small, bounded by recent signups)
        //  - status=canceled (newest created first) feeds churn. Its cap can only miss subscriptions created long ago that
        //    were cancelled recently, in an account with more than 2000 cancelled subscriptions; MRR is never affected.
        let matchRef: ([String: Any]) -> [LineItem]? = { sub in
            let items = ((sub["items"] as? [String: Any])?["data"] as? [[String: Any]]) ?? []
            let parsed = items.compactMap(Self.parseItem)
            let matching = ref == nil ? parsed : parsed.filter { $0.product == ref }
            return (ref == nil || !matching.isEmpty) ? matching : nil
        }
        var activeItems: [LineItem] = []
        var subscribers: [(currency: String?, counted: Bool)] = []
        for status in ["active", "trialing"] {
            for sub in try await list("/v1/subscriptions", [URLQueryItem(name: "status", value: status)], secret, http) {
                guard let matching = matchRef(sub) else { continue }
                activeItems.append(contentsOf: matching)
                subscribers.append((matching.first?.currency, true))
            }
        }
        var newCount = 0, churned = 0
        let recent = try await list("/v1/subscriptions", [URLQueryItem(name: "status", value: "all"),
                                                          URLQueryItem(name: "created[gte]", value: String(Int(cutoff30.timeIntervalSince1970)))], secret, http)
        for sub in recent {
            let status = sub["status"] as? String ?? ""
            guard matchRef(sub) != nil, status != "incomplete", status != "incomplete_expired",
                  let created = Self.num(sub["created"]), Date(timeIntervalSince1970: created) >= cutoff30 else { continue }
            newCount += 1
        }
        for sub in try await list("/v1/subscriptions", [URLQueryItem(name: "status", value: "canceled")], secret, http) {
            guard matchRef(sub) != nil, let t = Self.num(sub["ended_at"]) ?? Self.num(sub["canceled_at"]) else { continue }
            let d = Date(timeIntervalSince1970: t)
            if d >= cutoff30 && d <= now { churned += 1 }
        }

        // 2. Primary currency
        var mrrByCurrency: [String: Double] = [:]
        for i in activeItems { mrrByCurrency[i.currency, default: 0] += i.monthly }
        var currency = mrrByCurrency.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key

        // 3. Charges for the 12 weekly buckets
        let since = now.addingTimeInterval(-84 * 86_400)
        let charges = try await list("/v1/charges", [URLQueryItem(name: "created[gte]", value: String(Int(since.timeIntervalSince1970)))], secret, http)
        if currency == nil { currency = (charges.compactMap { $0["currency"] as? String }.first)?.lowercased() }
        let cur = currency ?? "usd"
        var weekly = [Double](repeating: 0, count: 12)
        for c in charges {
            guard (c["currency"] as? String)?.lowercased() == cur,
                  (c["status"] as? String) == "succeeded" || (c["paid"] as? Bool) == true,
                  let amount = Self.num(c["amount"]), let created = Self.num(c["created"]),
                  let idx = weekIndex(of: Date(timeIntervalSince1970: created), now: now) else { continue }
            weekly[idx] += (amount - (Self.num(c["amount_refunded"]) ?? 0)) / Self.divisor(cur)
        }

        // 4. Refunds, last 30 days
        let refunds = try await list("/v1/refunds", [URLQueryItem(name: "created[gte]", value: String(Int(cutoff30.timeIntervalSince1970)))], secret, http)
        var refunded = 0.0
        for r in refunds {
            guard (r["currency"] as? String)?.lowercased() == cur, (r["status"] as? String) == "succeeded", let a = Self.num(r["amount"]) else { continue }
            refunded += a / Self.divisor(cur)
        }

        // 5. Plans (product names only fetched when a price has no nickname)
        let inCur = activeItems.filter { $0.currency == cur }
        var productNames: [String: String] = [:]
        if inCur.contains(where: { $0.needsProductName }) {
            do {
                for p in try await list("/v1/products", [], secret, http) {
                    if let id = p["id"] as? String, let n = p["name"] as? String { productNames[id] = n }
                }
            } catch ConnectorError.http {
                // names are cosmetic; fall back to "Other"
            } catch ConnectorError.unauthorized {
                // a restricted key without Products read permission gets a 403 here; the rest already succeeded
            }
        }
        var byPlan: [String: Double] = [:]
        for i in inCur {
            let name = i.name ?? i.product.flatMap { productNames[$0] } ?? "Other"
            byPlan[name, default: 0] += i.monthly
        }
        let plans = byPlan.map { PlanShare(name: $0.key, mrr: $0.value) }.sorted { $0.mrr != $1.mrr ? $0.mrr > $1.mrr : $0.name < $1.name }

        return RevenueMetrics(source: s, currency: cur.uppercased(), mrr: inCur.reduce(0) { $0 + $1.monthly },
                              subscribers: subscribers.filter { $0.currency == nil || $0.currency == cur }.count,
                              newCustomers30d: newCount, churned30d: churned, refunds30d: refunded, plans: plans, weeklyRevenue: weekly)
    }

    // MARK: parsing

    private static func num(_ v: Any?) -> Double? {
        if let n = v as? NSNumber, !(v is Bool) { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private static func parseItem(_ item: [String: Any]) -> LineItem? {
        guard let price = item["price"] as? [String: Any], let rec = price["recurring"] as? [String: Any],
              let interval = rec["interval"] as? String else { return nil }
        if (rec["usage_type"] as? String) == "metered" { return nil }
        guard let cur = (price["currency"] as? String)?.lowercased(),
              let unit = num(price["unit_amount"]) ?? num(price["unit_amount_decimal"]) else { return nil }
        let count = max(1, num(rec["interval_count"]) ?? 1)
        let months: Double
        switch interval {
        case "day": months = count / (365.0 / 12)
        case "week": months = count * 12 / 52   // 52 weeks per year
        case "month": months = count
        case "year": months = count * 12
        default: return nil
        }
        let qty = num(item["quantity"]) ?? 1
        let monthly = unit / divisor(cur) * qty / months
        var productId: String?
        var productName: String?
        if let p = price["product"] as? String { productId = p }
        else if let p = price["product"] as? [String: Any] { productId = p["id"] as? String; productName = p["name"] as? String }
        let nick = (price["nickname"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let name = nick ?? productName
        return LineItem(product: productId, name: name, needsProductName: name == nil, monthly: monthly, currency: cur)
    }

    // MARK: HTTP

    /// Lists every object of a Stripe list endpoint, following `starting_after` while `has_more`, up to `maxPages` pages.
    private func list(_ path: String, _ extra: [URLQueryItem], _ secret: String, _ http: HTTPClient) async throws -> [[String: Any]] {
        var out: [[String: Any]] = []
        var after: String?
        for _ in 0..<Self.maxPages {
            var comps = URLComponents(string: Self.base + path)!
            var q = extra + [URLQueryItem(name: "limit", value: "100")]
            if let a = after { q.append(URLQueryItem(name: "starting_after", value: a)) }
            comps.queryItems = q
            var req = URLRequest(url: comps.url!)
            req.httpMethod = "GET"
            req.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await http.send(req)
            if resp.statusCode == 401 || resp.statusCode == 403 { throw ConnectorError.unauthorized(Self.source) }
            guard (200..<300).contains(resp.statusCode) else { throw ConnectorError.http(Self.source, resp.statusCode) }
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let page = obj["data"] as? [[String: Any]]
            else { throw ConnectorError.badResponse(Self.source) }
            out.append(contentsOf: page)
            guard (obj["has_more"] as? Bool) == true, let last = page.last?["id"] as? String else { break }
            after = last
        }
        return out
    }
}
