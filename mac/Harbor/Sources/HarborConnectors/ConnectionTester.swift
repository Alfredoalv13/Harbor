import Foundation

public struct TestResult: Equatable { public var ok: Bool; public var message: String
    public init(ok: Bool, message: String) { self.ok = ok; self.message = message } }

/// Runs a command and returns (exit status, stdout). Injected so tests do not need gh or python installed.
public protocol CommandRunner { func run(_ launch: String, _ args: [String]) -> (status: Int32, out: String) }
public struct ShellRunner: CommandRunner {
    public init() {}
    public func run(_ launch: String, _ args: [String]) -> (status: Int32, out: String) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = [launch] + args
        var env = ProcessInfo.processInfo.environment; env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        p.environment = env; p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return (127, "") }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return (p.terminationStatus, String(data: d, encoding: .utf8) ?? "")
    }
}

/// "Test connection" for every wizard step. Each returns a plain pass/fail sentence. No secret ever appears in a message.
public struct ConnectionTester {
    public var http: HTTPClient; public var runner: CommandRunner; public var secret: (String) -> String?
    public var claudeProjectsDir: URL
    public init(http: HTTPClient = URLSessionClient(), runner: CommandRunner = ShellRunner(), secret: @escaping (String) -> String? = { Keychain.secret($0) },
                claudeProjectsDir: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")) {
        self.http = http; self.runner = runner; self.secret = secret; self.claudeProjectsDir = claudeProjectsDir }

    public func test(_ source: String, ref: String? = nil, root: String = "", now: Date = Date()) async -> TestResult {
        switch source {
        case "claude": return claude()
        case "folders": return folders(root)
        case "github": return await github()
        case "lemonsqueezy": return await keyed(source, "Lemon Squeezy") { key in
            try await self.get("https://api.lemonsqueezy.com/v1/users/me", bearer: key, extra: ["Accept": "application/vnd.api+json"], name: "Lemon Squeezy") }
        case "stripe": return await stripe()
        case "plausible": return await plausible(ref)
        case "ga": return await ga(ref, now: now)
        default: return TestResult(ok: false, message: "Unknown source.")
        }
    }

    public func claude() -> TestResult {
        guard let dirs = try? FileManager.default.contentsOfDirectory(at: claudeProjectsDir, includingPropertiesForKeys: nil) else {
            return TestResult(ok: false, message: "No Claude Code history found at ~/.claude/projects. If it exists, allow Harbor to access files when macOS asks, then test again.") }
        var n = 0
        for d in dirs { n += ((try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []).filter { $0.hasSuffix(".jsonl") }.count }
        return n > 0 ? TestResult(ok: true, message: "Found \(n) Claude Code conversations.") : TestResult(ok: false, message: "The folder exists but holds no conversations yet.")
    }
    func folders(_ root: String) -> TestResult {
        var isDir: ObjCBool = false
        guard !root.isEmpty, FileManager.default.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue else { return TestResult(ok: false, message: "That folder does not exist. Choose the folder that contains your projects.") }
        let subs = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).filter { !$0.hasPrefix(".") && !$0.hasPrefix("_") }
        guard !subs.isEmpty else { return TestResult(ok: false, message: "The folder is empty (or macOS blocked access). Allow Harbor to access it when asked.") }
        guard runner.run("python3", ["--version"]).status == 0 else { return TestResult(ok: false, message: "python3 was not found. Install the Xcode Command Line Tools (run xcode-select --install in Terminal), then test again.") }
        return TestResult(ok: true, message: "Found \(subs.count) project folders. python3 is available for scanning.")
    }
    func github() async -> TestResult {
        if let key = secret("github") {
            do {
                let (d, r) = try await http.send(req("https://api.github.com/user", bearer: key, extra: ["Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"]))
                if r.statusCode == 401 || r.statusCode == 403 { return TestResult(ok: false, message: "GitHub rejected the token. Check it has not expired.") }
                guard (200..<300).contains(r.statusCode) else { return TestResult(ok: false, message: "GitHub answered with status \(r.statusCode).") }
                let login = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["login"] as? String
                return TestResult(ok: true, message: "Token accepted\(login.map { " (signed in as \($0))" } ?? "").")
            } catch { return TestResult(ok: false, message: "Could not reach GitHub. Check your internet connection.") }
        }
        let r = runner.run("gh", ["auth", "status"])
        if r.status == 0 { return TestResult(ok: true, message: "Signed in with the GitHub command line (gh).") }
        if r.status == 127 || r.out.contains("command not found") || r.out.contains("No such file") { return TestResult(ok: false, message: "The gh command line is not installed. Install it with Homebrew (brew install gh), or paste a fine-grained token instead.") }
        return TestResult(ok: false, message: "gh is installed but not signed in. Use “Open Terminal and sign in with gh”, or paste a fine-grained token.")
    }
    func stripe() async -> TestResult {
        guard let key = secret("stripe") else { return TestResult(ok: false, message: "No Stripe key saved yet.") }
        var missing: [String] = []
        for (path, label) in [("subscriptions", "Subscriptions"), ("charges", "Charges"), ("refunds", "Refunds"), ("products", "Products")] {
            do {
                let (_, r) = try await http.send(req("https://api.stripe.com/v1/\(path)?limit=1", bearer: key))
                if r.statusCode == 401 { return TestResult(ok: false, message: "Stripe rejected the key. Check you pasted the whole rk_… key.") }
                if r.statusCode == 403 { missing.append(label) } else if !(200..<300).contains(r.statusCode) { return TestResult(ok: false, message: "Stripe answered with status \(r.statusCode).") }
            } catch { return TestResult(ok: false, message: "Could not reach Stripe. Check your internet connection.") }
        }
        return missing.isEmpty ? TestResult(ok: true, message: "Key accepted with all the read permissions needed.")
            : TestResult(ok: false, message: "Key accepted, but it lacks read permission for: \(missing.joined(separator: ", ")). Edit the restricted key and set those to Read.")
    }
    func plausible(_ ref: String?) async -> TestResult {
        guard let key = secret("plausible") else { return TestResult(ok: false, message: "No Plausible key saved yet.") }
        guard let site = ref, !site.isEmpty else { return TestResult(ok: false, message: "Key saved, but it cannot be checked until a project has a site domain. Add one in the Projects step.") }
        let domain = site.contains("|") ? String(site.split(separator: "|").last ?? "") : site
        let base = site.contains("|") ? String(site.split(separator: "|").first ?? "https://plausible.io") : "https://plausible.io"
        var c = URLComponents(string: base + "/api/v1/stats/aggregate")!; c.queryItems = [.init(name: "site_id", value: domain), .init(name: "period", value: "day"), .init(name: "metrics", value: "visitors")]
        do {
            let (_, r) = try await http.send(req(c.url!.absoluteString, bearer: key))
            if r.statusCode == 401 { return TestResult(ok: false, message: "Plausible rejected the key. Make sure it is a Stats API key.") }
            if r.statusCode == 400 || r.statusCode == 404 { return TestResult(ok: false, message: "Plausible does not know the site “\(domain)”, or the key has no access to it.") }
            return (200..<300).contains(r.statusCode) ? TestResult(ok: true, message: "Key accepted and \(domain) is readable.") : TestResult(ok: false, message: "Plausible answered with status \(r.statusCode).")
        } catch { return TestResult(ok: false, message: "Could not reach Plausible. Check your internet connection.") }
    }
    func ga(_ ref: String?, now: Date) async -> TestResult {
        guard let key = secret("ga") else { return TestResult(ok: false, message: "No Google service account key saved yet.") }
        guard (try? GoogleAnalyticsConnector.parseKey(key)) != nil else { return TestResult(ok: false, message: "That is not a service account JSON key. Paste the whole .json file contents.") }
        guard let prop = ref, !prop.isEmpty else { return TestResult(ok: false, message: "The key is valid JSON, but it cannot be checked against Google until a project has a GA4 property id. Add one in the Projects step.") }
        do { _ = try await GoogleAnalyticsConnector().fetch(ref: prop, secret: key, now: now, http: http); return TestResult(ok: true, message: "Google accepted the key and property \(prop) is readable.") }
        catch let e as ConnectorError { return TestResult(ok: false, message: e.description) }
        catch { return TestResult(ok: false, message: "Could not reach Google. Check your internet connection.") }
    }

    private func keyed(_ source: String, _ name: String, _ call: @escaping (String) async throws -> Void) async -> TestResult {
        guard let key = secret(source) else { return TestResult(ok: false, message: "No \(name) key saved yet.") }
        do { try await call(key); return TestResult(ok: true, message: "\(name) accepted the key.") }
        catch let e as ConnectorError { return TestResult(ok: false, message: e.description) }
        catch { return TestResult(ok: false, message: "Could not reach \(name). Check your internet connection.") }
    }
    private func get(_ url: String, bearer: String, extra: [String: String] = [:], name: String) async throws {
        let (_, r) = try await http.send(req(url, bearer: bearer, extra: extra))
        if r.statusCode == 401 || r.statusCode == 403 { throw ConnectorError.unauthorized(name) }
        guard (200..<300).contains(r.statusCode) else { throw ConnectorError.http(name, r.statusCode) }
    }
    private func req(_ url: String, bearer: String, extra: [String: String] = [:]) -> URLRequest {
        var r = URLRequest(url: URL(string: url)!); r.httpMethod = "GET"
        r.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization"); r.setValue("Harbor", forHTTPHeaderField: "User-Agent")
        for (k, v) in extra { r.setValue(v, forHTTPHeaderField: k) }
        return r
    }
}
