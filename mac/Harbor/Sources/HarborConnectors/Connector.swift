import Foundation

// Contract for every connector. Read-only: connectors only ever issue GET requests (plus the OAuth token POST for Google).
// Secrets come from the Keychain and are passed in; nothing here logs or returns them. Customer names, emails and other
// personal data are never stored: only totals, plan names and traffic source names.

public struct PlanShare: Codable, Equatable { public var name: String; public var mrr: Double
    public init(name: String, mrr: Double) { self.name = name; self.mrr = mrr } }
public struct SourceShare: Codable, Equatable { public var name: String; public var share: Double // 0...1
    public init(name: String, share: Double) { self.name = name; self.share = share } }

public struct RevenueMetrics: Codable, Equatable {
    public var source: String                 // "lemonsqueezy" | "stripe"
    public var currency: String               // ISO code, upper case, e.g. "USD"
    public var mrr: Double                    // normalised to one month, in major units (dollars, not cents)
    public var subscribers: Int               // active (and trialing) subscriptions
    public var newCustomers30d: Int           // subscriptions created in the last 30 days
    public var churned30d: Int                // subscriptions cancelled/expired in the last 30 days
    public var refunds30d: Double             // refunded amount in the last 30 days, major units
    public var plans: [PlanShare]             // MRR by plan or product, biggest first
    public var weeklyRevenue: [Double]        // exactly 12 values, oldest first, last = current week; net of refunds, major units
    public init(source: String, currency: String, mrr: Double, subscribers: Int, newCustomers30d: Int, churned30d: Int, refunds30d: Double, plans: [PlanShare], weeklyRevenue: [Double]) {
        self.source = source; self.currency = currency; self.mrr = mrr; self.subscribers = subscribers; self.newCustomers30d = newCustomers30d
        self.churned30d = churned30d; self.refunds30d = refunds30d; self.plans = plans; self.weeklyRevenue = weeklyRevenue }
}

public struct TrafficMetrics: Codable, Equatable {
    public var source: String                 // "plausible" | "ga"
    public var visitors30d: Int
    public var visitorsPerDay: Double         // visitors30d / 30
    public var weeklyVisitorsPerDay: [Double] // exactly 12 values, oldest first: average visitors per day in each week
    public var sources: [SourceShare]         // top referrers/channels, biggest first, at most 6, shares sum to <= 1
    public var bounceRate: Double?            // 0...1
    public var avgVisitSeconds: Double?
    public init(source: String, visitors30d: Int, visitorsPerDay: Double, weeklyVisitorsPerDay: [Double], sources: [SourceShare], bounceRate: Double?, avgVisitSeconds: Double?) {
        self.source = source; self.visitors30d = visitors30d; self.visitorsPerDay = visitorsPerDay; self.weeklyVisitorsPerDay = weeklyVisitorsPerDay
        self.sources = sources; self.bounceRate = bounceRate; self.avgVisitSeconds = avgVisitSeconds }
}

public struct ProjectMetrics: Codable, Equatable {
    public var projectId: String
    public var revenue: RevenueMetrics?
    public var traffic: TrafficMetrics?
    public var fetchedAt: Date
    public var errors: [String]               // one human sentence per failed source, never containing a secret
    public init(projectId: String, revenue: RevenueMetrics? = nil, traffic: TrafficMetrics? = nil, fetchedAt: Date, errors: [String] = []) {
        self.projectId = projectId; self.revenue = revenue; self.traffic = traffic; self.fetchedAt = fetchedAt; self.errors = errors }
}

/// What the user picked for one project in Connections. `ref` narrows the source: Lemon Squeezy store id (optional),
/// Stripe product id (optional), Plausible site domain (required), Google Analytics property id (required).
public struct ProjectMapping: Codable, Equatable {
    public var revenue: String?; public var revenueRef: String?
    public var traffic: String?; public var trafficRef: String?
    public var repo: String?; public var deployUrl: String?   // confirmed GitHub repo (owner/name) and live site URL; not used by the revenue/traffic connectors
    public init(revenue: String? = nil, revenueRef: String? = nil, traffic: String? = nil, trafficRef: String? = nil, repo: String? = nil, deployUrl: String? = nil) {
        self.revenue = revenue; self.revenueRef = revenueRef; self.traffic = traffic; self.trafficRef = trafficRef; self.repo = repo; self.deployUrl = deployUrl }
}

public enum ConnectorError: Error, Equatable, CustomStringConvertible {
    case missingRef(String)          // a required ref (domain, property id) was not provided
    case unauthorized(String)        // 401/403: bad or under-privileged key
    case http(String, Int)           // other non-2xx: source name, status code
    case badResponse(String)         // body did not have the expected shape
    public var description: String {
        switch self {
        case .missingRef(let s): return "\(s): add the site or property in Connections."
        case .unauthorized(let s): return "\(s): the key was rejected. Check it has read access."
        case .http(let s, let c): return "\(s): the service answered with status \(c)."
        case .badResponse(let s): return "\(s): the response was not what was expected."
        }
    }
}

public protocol HTTPClient { func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) }
public struct URLSessionClient: HTTPClient {
    public init() {}
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (d, r) = try await URLSession.shared.data(for: request)
        guard let h = r as? HTTPURLResponse else { throw ConnectorError.badResponse("network") }
        return (d, h)
    }
}

public protocol RevenueConnector { static var source: String { get }
    func fetch(ref: String?, secret: String, now: Date, http: HTTPClient) async throws -> RevenueMetrics }
public protocol TrafficConnector { static var source: String { get }
    func fetch(ref: String?, secret: String, now: Date, http: HTTPClient) async throws -> TrafficMetrics }

/// Index of the week bucket (0 = oldest ... 11 = current) a date falls in, or nil if outside the 12 weeks ending at `now`.
public func weekIndex(of date: Date, now: Date) -> Int? {
    let w = Int(floor(now.timeIntervalSince(date) / (7 * 86_400)))
    return (0..<12).contains(w) ? 11 - w : nil
}
