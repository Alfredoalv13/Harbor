import Foundation

// Lemon Squeezy REST API v1 (JSON:API). Read-only: GET only.
// Docs:
//   https://docs.lemonsqueezy.com/api/getting-started/requests
//   https://docs.lemonsqueezy.com/api/subscriptions/the-subscription-object
//   https://docs.lemonsqueezy.com/api/subscriptions/list-all-subscriptions
//   https://docs.lemonsqueezy.com/api/prices/the-price-object
//   https://docs.lemonsqueezy.com/api/prices/list-all-prices
//   https://docs.lemonsqueezy.com/api/prices/retrieve-price
//   https://docs.lemonsqueezy.com/api/orders/the-order-object
//   https://docs.lemonsqueezy.com/api/orders/list-all-orders
//   https://docs.lemonsqueezy.com/api/subscription-invoices/the-subscription-invoice-object
//
// Endpoints: /v1/subscriptions, /v1/prices/{id} (the subscriber's own price, from first_subscription_item.price_id),
// /v1/prices?filter[variant_id] (trials only, where first_subscription_item is null), /v1/orders, /v1/subscription-invoices
// (lists optionally filtered by filter[store_id] = ref).
// Assumptions:
//  - Money fields are integer cents; converted to major units. Revenue and refunds use total_usd/tax_usd/refunded_amount_usd (always USD),
//    falling back to total/tax/refunded_amount only if total_usd is missing, so the reported currency is always "USD". MRR comes from
//    price unit_price, which is in the store currency (assumed USD).
//  - MRR counts subscriptions with status active or on_trial; price is the subscription's actual price (GET /v1/prices/{first_subscription_item.price_id}, cached by price id);
//    trials (no subscription item) fall back to the variant's first standard/package subscription price. scheme standard = unit_price * quantity,
//    package = ceil(quantity / package_size) * unit_price. Graduated/volume pricing (unit_price null, tiers) and usage-based prices are NOT
//    evaluated and contribute 0 MRR. Normalised by renewal_interval_unit/quantity.
//  - Weekly revenue is net of tax and discounts: (total - tax) of paid orders + non-initial subscription invoices (initial invoices duplicate
//    the order), minus refunded_amount scaled by the same net/total ratio (refunded_amount is assumed tax-inclusive, like total).
//  - Refunds in the last 30 days = the net-scaled refunded_amount of orders/invoices created in that window (the API has no per-refund date).
//  - Churn = cancelled/expired subscriptions whose updated_at is in the last 30 days.
//  - Pagination is capped at 20 pages of 100 per list; order and invoice lists stop early once past 12 weeks.
//  - Sort order: the docs state both /v1/orders and /v1/subscription-invoices are ordered by created_at descending by default, so the early
//    stop is safe. sort=-createdAt is only shown in example links and is not a documented parameter, so it is deliberately not sent.

public struct LemonSqueezyConnector: RevenueConnector {
    public static let source = "lemonsqueezy"
    public init() {}

    private static let base = "https://api.lemonsqueezy.com"
    private static let maxPages = 20 // hard cap on pages per list endpoint

    public func fetch(ref: String?, secret: String, now: Date, http: HTTPClient) async throws -> RevenueMetrics {
        let (store, products) = Self.parseRef(ref)
        let cutoff12w = now.addingTimeInterval(-84 * 86_400)
        let cutoff30d = now.addingTimeInterval(-30 * 86_400)

        // Subscriptions
        var subs = try await pages(path: "/v1/subscriptions", store: store, secret: secret, http: http, stopBefore: nil)
        // One account can sell several apps: a "product:ID" ref keeps only that product's subscriptions, orders and invoices.
        var subIDs = Set<String>()
        if let products {
            subs = subs.filter { products.contains(Self.idString(($0["attributes"] as? [String: Any])?["product_id"]) ?? "") }
            subIDs = Set(subs.compactMap { Self.idString($0["id"]) })
        }
        var priceCache: [String: PriceInfo?] = [:]
        var mrr = 0.0, subscribers = 0, newCustomers = 0, churned = 0
        var planMRR: [String: Double] = [:]
        for s in subs {
            let a = s["attributes"] as? [String: Any] ?? [:]
            let status = a["status"] as? String ?? ""
            if let c = Self.date(a["created_at"]), c >= cutoff30d { newCustomers += 1 }
            if status == "cancelled" || status == "expired" {
                if let u = Self.date(a["updated_at"]), u >= cutoff30d, u <= now { churned += 1 }
                continue
            }
            guard status == "active" || status == "on_trial" else { continue }
            subscribers += 1
            let item = a["first_subscription_item"] as? [String: Any]
            var monthly = 0.0
            var info: PriceInfo?
            if let pid = Self.idString(item?["price_id"]) {
                let key = "p:" + pid
                if !priceCache.keys.contains(key) { priceCache[key] = .some(try await price(id: pid, secret: secret, http: http)) }
                info = priceCache[key] ?? nil
            } else if let vid = Self.idString(a["variant_id"]) {
                // Trial: no subscription item yet, so use the variant's list price.
                let key = "v:" + vid
                if !priceCache.keys.contains(key) { priceCache[key] = .some(try await price(variant: vid, secret: secret, http: http)) }
                info = priceCache[key] ?? nil
            }
            if let p = info {
                let qty = max(item.flatMap { Self.double($0["quantity"]) } ?? 1, 1)
                monthly = p.monthlyCents(quantity: qty) / 100
            }
            mrr += monthly
            planMRR[Self.planName(a), default: 0] += monthly
        }

        // Orders and subscription invoices
        var weekly = [Double](repeating: 0, count: 12)
        var refunds = 0.0
        for (path, isInvoice) in [("/v1/orders", false), ("/v1/subscription-invoices", true)] {
            let rows = try await pages(path: path, store: store, secret: secret, http: http, stopBefore: cutoff12w)
            for r in rows {
                let a = r["attributes"] as? [String: Any] ?? [:]
                if let products {
                    let pid = isInvoice ? nil : Self.idString((a["first_order_item"] as? [String: Any])?["product_id"])
                    if isInvoice { guard subIDs.contains(Self.idString(a["subscription_id"]) ?? "") else { continue } }
                    else { guard products.contains(pid ?? "") else { continue } }
                }
                let status = a["status"] as? String ?? ""
                guard ["paid", "partial_refund", "refunded"].contains(status) else { continue }
                if isInvoice, (a["billing_reason"] as? String) == "initial" { continue }
                guard let created = Self.date(a["created_at"]) else { continue }
                // Net of tax: total - tax (discounts are already in total). refunded_amount is tax-inclusive, so scale it by net/total.
                // Use the *_usd fields (integer cents, always USD) so stores with local-currency checkout don't mix currencies.
                // Fall back to the order-currency fields only when total_usd is absent.
                let hasUSD = Self.double(a["total_usd"]) != nil
                let gross = (Self.double(a[hasUSD ? "total_usd" : "total"]) ?? 0) / 100
                let tax = (Self.double(a[hasUSD ? "tax_usd" : "tax"]) ?? 0) / 100
                let net = gross - tax
                let refundedGross = (Self.double(a[hasUSD ? "refunded_amount_usd" : "refunded_amount"]) ?? 0) / 100
                let refunded = gross > 0 ? refundedGross * net / gross : 0
                if let w = weekIndex(of: created, now: now) { weekly[w] += net - refunded }
                if created >= cutoff30d, created <= now { refunds += refunded }
            }
        }

        let plans = planMRR.map { PlanShare(name: $0.key, mrr: $0.value) }.sorted { $0.mrr != $1.mrr ? $0.mrr > $1.mrr : $0.name < $1.name }
        return RevenueMetrics(source: Self.source, currency: "USD", mrr: mrr, subscribers: subscribers,
                              newCustomers30d: newCustomers, churned30d: churned, refunds30d: refunds, plans: plans, weeklyRevenue: weekly)
    }

    // MARK: helpers

    /// A ref is a store id, or "product:123,456" to count only those products (one account, several apps).
    static func parseRef(_ ref: String?) -> (store: String?, products: Set<String>?) {
        let r = (ref ?? "").trimmingCharacters(in: .whitespaces)
        if r.isEmpty { return (nil, nil) }
        if r.lowercased().hasPrefix("product:") {
            let ids = r.dropFirst(8).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return (nil, ids.isEmpty ? nil : Set(ids))
        }
        return (r, nil)
    }

    public struct Product: Equatable { public let id: String; public let name: String; public let store: String }
    /// The products on the account, so you can tell which belongs to which app. GET only.
    public func products(secret: String, http: HTTPClient = URLSessionClient()) async throws -> [Product] {
        let rows = try await pages(path: "/v1/products", store: nil, secret: secret, http: http, stopBefore: nil)
        return rows.compactMap { r in
            guard let id = Self.idString(r["id"]), let a = r["attributes"] as? [String: Any] else { return nil }
            return Product(id: id, name: a["name"] as? String ?? "Product \(id)", store: Self.idString(a["store_id"]) ?? "")
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func get(_ pathAndQuery: String, secret: String, http: HTTPClient) async throws -> [String: Any] {
        guard let url = URL(string: Self.base + pathAndQuery) else { throw ConnectorError.badResponse(Self.source) }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.api+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await http.send(req)
        if resp.statusCode == 401 || resp.statusCode == 403 { throw ConnectorError.unauthorized(Self.source) }
        guard (200..<300).contains(resp.statusCode) else { throw ConnectorError.http(Self.source, resp.statusCode) }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ConnectorError.badResponse(Self.source) }
        return obj
    }

    /// Fetches up to `maxPages` pages (100 each). With `stopBefore`, stops once a page's last row is older (lists are newest first).
    private func pages(path: String, store: String?, secret: String, http: HTTPClient, stopBefore: Date?) async throws -> [[String: Any]] {
        var out: [[String: Any]] = []
        var page = 1
        while page <= Self.maxPages {
            var q = "page[number]=\(page)&page[size]=100"
            if let store { q += "&filter[store_id]=\(store.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }
            let obj = try await get("\(path)?\(q)", secret: secret, http: http)
            guard let data = obj["data"] as? [[String: Any]] else { throw ConnectorError.badResponse(Self.source) }
            out += data
            let last = ((obj["meta"] as? [String: Any])?["page"] as? [String: Any]).flatMap { Self.double($0["lastPage"]) } ?? 1
            if Double(page) >= last || data.isEmpty { break }
            if let stopBefore, let lastRow = data.last, let d = Self.date((lastRow["attributes"] as? [String: Any])?["created_at"]), d < stopBefore { break }
            page += 1
        }
        return out
    }

    struct PriceInfo {
        let unitCents: Double
        let packageSize: Double? // non-nil for scheme == package
        let monthsPerPeriod: Double
        func monthlyCents(quantity: Double) -> Double {
            let units = packageSize.map { ceil(quantity / max($0, 1)) } ?? quantity
            return unitCents * units / monthsPerPeriod
        }
    }

    /// Parses a price object's attributes. nil for non-subscription, usage-based/graduated/volume (unit_price null) or unknown intervals.
    private static func priceInfo(_ a: [String: Any]) -> PriceInfo? {
        guard (a["category"] as? String) == "subscription", let cents = double(a["unit_price"]) else { return nil }
        let scheme = a["scheme"] as? String ?? "standard"
        guard scheme == "standard" || scheme == "package" else { return nil }
        let qty = max(double(a["renewal_interval_quantity"]) ?? 1, 1)
        let perUnit: Double
        switch a["renewal_interval_unit"] as? String {
        case "day": perUnit = 12.0 / 365.0
        case "week": perUnit = 12.0 / 52.0
        case "month": perUnit = 1
        case "year": perUnit = 12
        default: return nil
        }
        return PriceInfo(unitCents: cents, packageSize: scheme == "package" ? (double(a["package_size"]) ?? 1) : nil, monthsPerPeriod: qty * perUnit)
    }

    /// The price a subscriber is actually on: GET /v1/prices/{id}.
    private func price(id: String, secret: String, http: HTTPClient) async throws -> PriceInfo? {
        let obj = try await get("/v1/prices/\(id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")", secret: secret, http: http)
        guard let d = obj["data"] as? [String: Any] else { throw ConnectorError.badResponse(Self.source) }
        return Self.priceInfo(d["attributes"] as? [String: Any] ?? [:])
    }

    /// Fallback for trials: the variant's first supported subscription price.
    private func price(variant: String, secret: String, http: HTTPClient) async throws -> PriceInfo? {
        let obj = try await get("/v1/prices?filter[variant_id]=\(variant.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")&page[size]=100", secret: secret, http: http)
        guard let data = obj["data"] as? [[String: Any]] else { throw ConnectorError.badResponse(Self.source) }
        for p in data { if let info = Self.priceInfo(p["attributes"] as? [String: Any] ?? [:]) { return info } }
        return nil
    }

    private static func planName(_ a: [String: Any]) -> String {
        let product = (a["product_name"] as? String) ?? "Unknown"
        let variant = (a["variant_name"] as? String) ?? ""
        return variant.isEmpty || variant == "Default" || variant == product ? product : "\(product) - \(variant)"
    }
    private static func idString(_ v: Any?) -> String? {
        if let i = v as? Int { return String(i) }
        if let s = v as? String, !s.isEmpty { return s }
        return nil
    }
    private static func double(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let s = v as? String { return Double(s) }
        return nil
    }
    private static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}
