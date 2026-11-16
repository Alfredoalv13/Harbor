import Foundation
@testable import HarborConnectors

/// Replays canned responses. Routes match on URL path and, optionally, a query substring; the first match wins.
/// Every request is recorded so tests can assert the connector only used GET (and the Google token POST) and sent the key correctly.
final class MockHTTP: HTTPClient {
    struct Route { var method = "GET"; var path: String; var query: String? = nil; var status = 200; var body: Data }
    var routes: [Route]; private(set) var requests: [URLRequest] = []
    init(_ routes: [Route]) { self.routes = routes }
    static func json(_ path: String, query: String? = nil, method: String = "GET", status: Int = 200, _ object: Any) -> Route {
        Route(method: method, path: path, query: query, status: status, body: try! JSONSerialization.data(withJSONObject: object))
    }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let url = request.url!, q = url.query ?? ""
        guard let r = routes.first(where: { $0.method == (request.httpMethod ?? "GET") && url.path == $0.path && ($0.query == nil || q.contains($0.query!)) })
        else { return (Data("{\"error\":\"no mock route for \(request.httpMethod ?? "GET") \(url.path)?\(q)\"}".utf8), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!) }
        return (r.body, HTTPURLResponse(url: url, statusCode: r.status, httpVersion: nil, headerFields: nil)!)
    }
}
let testNow = ISO8601DateFormatter().date(from: "2026-10-15T12:00:00Z")!
