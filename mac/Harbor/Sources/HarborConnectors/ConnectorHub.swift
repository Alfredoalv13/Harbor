import Foundation

/// Runs the connectors a user mapped to each project and returns one ProjectMetrics per project.
/// A failing source never blocks the others: its error becomes one sentence in `errors`.
public struct ConnectorHub {
    public var revenue: [String: RevenueConnector]
    public var traffic: [String: TrafficConnector]
    public var secret: (String) -> String?
    public var http: HTTPClient
    public init(revenue: [RevenueConnector] = [LemonSqueezyConnector(), StripeConnector()], traffic: [TrafficConnector] = [PlausibleConnector(), GoogleAnalyticsConnector()],
                secret: @escaping (String) -> String? = { Keychain.secret($0) }, http: HTTPClient = URLSessionClient()) {
        self.revenue = Dictionary(uniqueKeysWithValues: revenue.map { (type(of: $0).source, $0) })
        self.traffic = Dictionary(uniqueKeysWithValues: traffic.map { (type(of: $0).source, $0) })
        self.secret = secret; self.http = http
    }

    public func refresh(_ mapping: [String: ProjectMapping], now: Date = Date()) async -> [ProjectMetrics] {
        await withTaskGroup(of: ProjectMetrics.self) { group in
            for (pid, m) in mapping where m.revenue != nil || m.traffic != nil {
                group.addTask { await refreshOne(pid, m, now: now) }
            }
            var out: [ProjectMetrics] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.projectId < $1.projectId }
        }
    }

    func refreshOne(_ pid: String, _ m: ProjectMapping, now: Date) async -> ProjectMetrics {
        var out = ProjectMetrics(projectId: pid, fetchedAt: now)
        if let s = m.revenue, let c = revenue[s] {
            if let key = secret(s) { do { out.revenue = try await c.fetch(ref: m.revenueRef, secret: key, now: now, http: http) } catch { out.errors.append(describe(error, s)) } }
            else { out.errors.append("\(s): no key saved. Connect it in Connections.") }
        }
        if let s = m.traffic, let c = traffic[s] {
            if let key = secret(s) { do { out.traffic = try await c.fetch(ref: m.trafficRef, secret: key, now: now, http: http) } catch { out.errors.append(describe(error, s)) } }
            else { out.errors.append("\(s): no key saved. Connect it in Connections.") }
        }
        return out
    }
    private func describe(_ e: Error, _ s: String) -> String { (e as? ConnectorError)?.description ?? "\(s): \(e.localizedDescription)" }
}
