import Foundation
import Security
import Network

/// A tiny local HTTP server for the agent feed. It listens on 127.0.0.1 only; the owner exposes it with `ngrok http <port>`.
/// Every request needs the token (`Authorization: Bearer <token>`, `X-Feed-Token`, or `?token=`). GET reads the documents in `MarketingFeed`;
/// POST /v1/suggestions queues metric updates and draft replies for approval, and only while that is switched on.
public final class FeedServer: @unchecked Sendable {
    public struct Hit: Sendable { public var at: Date; public var path: String; public var status: Int }

    private let store: MarketingStore
    private let token: @Sendable () -> String
    private let acceptSuggestions: @Sendable () -> Bool
    private let queue = DispatchQueue(label: "marketing.feed")
    private var listener: NWListener?
    private let lock = NSLock()
    private var failures: [Date] = []
    public private(set) var port: UInt16 = 0
    public var onState: (@Sendable (String?) -> Void)?       // nil = running, text = problem
    public var onHit: (@Sendable (Hit) -> Void)?
    public var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return listener != nil }

    public init(store: MarketingStore, token: @escaping @Sendable () -> String, acceptSuggestions: @escaping @Sendable () -> Bool) {
        self.store = store; self.token = token; self.acceptSuggestions = acceptSuggestions }

    public func start(port: UInt16) throws {
        stop()
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? 47615)
        let l = try NWListener(using: p)
        l.newConnectionHandler = { [weak self] c in self?.handle(c) }
        l.stateUpdateHandler = { [weak self] s in
            switch s { case .ready: self?.onState?(nil); case .failed(let e): self?.onState?("Could not listen on port \(port): \(e)"); self?.stop(); default: break } }
        lock.lock(); listener = l; self.port = port; lock.unlock()
        l.start(queue: queue)
    }
    public func stop() { lock.lock(); let l = listener; listener = nil; lock.unlock(); l?.cancel() }

    // MARK: Connection

    private func handle(_ c: NWConnection) {
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 10) { c.cancel() }   // a stalled client never holds a slot
        read(c, buffer: Data())
    }
    private func read(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] chunk, _, done, err in
            guard let self else { c.cancel(); return }
            var buf = buffer; if let chunk { buf.append(chunk) }
            if buf.count > SuggestionIntake.maxBody + 8 * 1024 { return self.send(c, 413, ["error": "Request too large."], path: "?") }
            if let req = Self.parse(buf) {
                if req.needsMore { if done || err != nil { c.cancel() } else { self.read(c, buffer: buf) }; return }
                return self.route(req, c)
            }
            if done || err != nil { c.cancel() } else { self.read(c, buffer: buf) }
        }
    }

    // MARK: Parsing

    struct Request { var method: String; var path: String; var query: [String: String]; var headers: [String: String]; var body: Data; var needsMore = false }
    static func parse(_ buf: Data) -> Request? {
        guard let end = buf.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let head = String(data: buf[..<end.lowerBound], encoding: .utf8) else { return Request(method: "BAD", path: "", query: [:], headers: [:], body: Data()) }
        var lines = head.components(separatedBy: "\r\n"); let first = lines.removeFirst().split(separator: " ")
        guard first.count >= 2 else { return Request(method: "BAD", path: "", query: [:], headers: [:], body: Data()) }
        var headers: [String: String] = [:]
        for l in lines { if let i = l.firstIndex(of: ":") { headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
        let comps = URLComponents(string: String(first[1]))
        var q: [String: String] = [:]; for i in comps?.queryItems ?? [] { q[i.name] = i.value ?? "" }
        let need = Int(headers["content-length"] ?? "0") ?? 0
        let body = buf[end.upperBound...]
        var r = Request(method: String(first[0]).uppercased(), path: comps?.path ?? "", query: q, headers: headers, body: Data(body))
        if need > SuggestionIntake.maxBody { r.method = "TOOBIG" } else if body.count < need { r.needsMore = true }
        return r
    }

    // MARK: Routing

    private func route(_ r: Request, _ c: NWConnection) {
        let path = r.path.hasSuffix("/") && r.path.count > 1 ? String(r.path.dropLast()) : r.path
        if r.method == "TOOBIG" { return send(c, 413, ["error": "Request too large."], path: path) }
        if r.method == "BAD" { return send(c, 400, ["error": "Bad request."], path: "?") }
        let given = r.headers["x-feed-token"] ?? r.headers["authorization"].flatMap { $0.lowercased().hasPrefix("bearer ") ? String($0.dropFirst(7)) : nil } ?? r.query["token"] ?? ""
        let expected = token()
        // A valid token is always served. Only wrong guesses are throttled, so a stranger spamming bad tokens cannot lock the owner out.
        guard !expected.isEmpty, Self.constantTimeEqual(given, expected) else {
            if tooManyFailures() { return send(c, 429, ["error": "Too many attempts. Wait a minute."], path: path) }
            recordFailure(); return send(c, 401, ["error": "Missing or wrong token."], path: path)
        }

        let name = path == "/" || path == "/v1" ? "index" : (path.hasPrefix("/v1/") ? String(path.dropFirst(4)) : "")
        switch r.method {
        case "GET", "HEAD":
            guard let json = MarketingFeed.document(name, data: store.snapshot, query: r.query, acceptsSuggestions: acceptSuggestions()) else { return send(c, 404, ["error": "Unknown endpoint. See /v1/index."], path: path) }
            respond(c, 200, json, path: path, head: r.method == "HEAD")
        case "POST":
            guard name == "suggestions" else { return send(c, 405, ["error": "Only /v1/suggestions accepts POST."], path: path) }
            guard acceptSuggestions() else { return send(c, 403, ["error": "Suggestions are switched off in Harbor."], path: path) }
            switch SuggestionIntake.parse(r.body, data: store.snapshot) {
            case .failure(let e): send(c, 422, e.checks.isEmpty ? ["error": e.reason] : ["error": e.reason, "checks": e.checks], path: path)
            case .success(let items):
                let fresh = items.compactMap(\.suggestion)
                if !fresh.isEmpty { store.update { $0.suggestions.append(contentsOf: fresh) } }
                let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
                let list = (try? JSONSerialization.jsonObject(with: enc.encode(items.map(\.info)))) ?? []
                send(c, 202, ["accepted": fresh.count, "duplicates": items.count - fresh.count, "status": "waiting for approval in Harbor", "suggestions": list], path: path)
            }
        default: send(c, 405, ["error": "Method not allowed."], path: path)
        }
    }

    private func send(_ c: NWConnection, _ status: Int, _ obj: [String: Any], path: String) {
        respond(c, status, (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{}".utf8), path: path)
    }
    private func respond(_ c: NWConnection, _ status: Int, _ body: Data, path: String, head: Bool = false) {
        let text = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large", 422: "Unprocessable Entity", 429: "Too Many Requests"][status] ?? "OK"
        var out = Data("HTTP/1.1 \(status) \(text)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n".utf8)
        if !head { out.append(body) }
        onHit?(Hit(at: Date(), path: path, status: status))    // the path only: the query string can hold the token
        c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
    }

    // MARK: Guards

    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8); var diff = x.count ^ y.count
        for i in 0..<max(x.count, y.count) { diff |= Int((i < x.count ? x[i] : 0) ^ (i < y.count ? y[i] : 0)) }
        return diff == 0
    }
    private func recordFailure() { lock.lock(); failures.append(Date()); failures = failures.filter { Date().timeIntervalSince($0) < 60 }; lock.unlock() }
    private func tooManyFailures() -> Bool { lock.lock(); defer { lock.unlock() }; return failures.filter { Date().timeIntervalSince($0) < 60 }.count >= 20 }

    /// 32 random bytes as hex.
    public static func newToken() -> String {
        var b = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, b.count, &b) != errSecSuccess { b = (0..<32).map { _ in UInt8.random(in: 0...255) } }
        return b.map { String(format: "%02x", $0) }.joined()
    }
}
