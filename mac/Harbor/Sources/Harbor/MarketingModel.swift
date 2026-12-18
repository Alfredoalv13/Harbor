import SwiftUI
import Security
import HarborMarketing

/// State of the Marketing hub. The data lives in `marketing.json` (Application Support); everything is edited through `edit`, which saves and refreshes the screen.
@MainActor
final class MarketingModel: ObservableObject {
    @Published private(set) var data: MarketingData { didSet { onChange?() } }
    /// Tells the companion sync that the hub changed.
    var onChange: (() -> Void)?
    @Published var notice = ""                       // the last import or action result
    @Published var feedProblem: String?
    @Published var hits: [FeedServer.Hit] = []
    /// Read from the Keychain only when the feed is on, so launching the app never asks for Keychain access.
    private var cachedToken: String?
    var token: String { if let t = cachedToken { return t }; let t = FeedToken.load() ?? FeedToken.make(); cachedToken = t; return t }
    @Published var feedOn: Bool { didSet { UserDefaults.standard.set(feedOn, forKey: Keys.on); applyFeed() } }
    @Published var feedPort: Int { didSet { UserDefaults.standard.set(feedPort, forKey: Keys.port); if feedOn { applyFeed() } } }
    @Published var acceptSuggestions: Bool { didSet { UserDefaults.standard.set(acceptSuggestions, forKey: Keys.accept) } }

    private enum Keys { static let on = "marketing.feed.on", port = "marketing.feed.port", accept = "marketing.feed.accept" }
    private(set) var store: MarketingStore
    /// Demo mode shows invented content from its own file, so real marketing data is never touched or mixed in.
    @Published private(set) var demo = UserDefaults.standard.bool(forKey: "marketing.demo")
    private var server: FeedServer?
    private var timer: Timer?
    private let acceptFlag = LockedFlag()

    /// HB_MARKETING_FILE points the hub at another data file (debugging and screenshots), so real data is never touched.
    static var demoURL: URL { AppPaths.support.appendingPathComponent("marketing-demo.json") }
    init(url: URL? = nil) {
        let isDemo = UserDefaults.standard.bool(forKey: "marketing.demo")
        let real = ProcessInfo.processInfo.environment["HB_MARKETING_FILE"].map { URL(fileURLWithPath: $0) } ?? AppPaths.support.appendingPathComponent("marketing.json")
        let s = MarketingStore(url: url ?? (isDemo ? Self.demoURL : real))
        if isDemo && s.snapshot.ideas.isEmpty { s.update { $0 = DemoContent.make() } }
        store = s; data = s.snapshot
        let d = UserDefaults.standard
        feedOn = d.bool(forKey: Keys.on); feedPort = d.integer(forKey: Keys.port) == 0 ? 47615 : d.integer(forKey: Keys.port); acceptSuggestions = d.bool(forKey: Keys.accept)
        if let n = s.loadNote { notice = n }
        s.onChange = { [weak self] in Task { @MainActor in self?.data = s.snapshot } }   // the feed server queues suggestions from another thread
        acceptFlag.value = acceptSuggestions
        if !isDemo { importPostiz(quiet: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in Task { @MainActor in self?.importPostiz(quiet: true) } }
        if feedOn { applyFeed() }
    }

    /// Changes the data, saves it, and refreshes the screen.
    @discardableResult
    func edit<T>(_ f: (inout MarketingData) -> T) -> T { let r = store.update(f); data = store.snapshot; return r }

    // MARK: Counts shown on the tabs
    var newComments: Int { data.comments.filter { $0.status == .new }.count }
    var metricsDue: Int { let now = Date(); return data.log.filter { !$0.dueWindows(now: now).isEmpty }.count }
    var pendingSuggestions: Int { data.pendingSuggestions.count }

    // MARK: Import
    func importIdeas(from url: URL) {
        guard let raw = try? Data(contentsOf: url) else { notice = "Could not read \(url.lastPathComponent)."; return }
        let r = edit { IdeaImporter.importIdeas(from: raw, into: &$0) }
        notice = "ideas.json: " + r.summary + (r.warnings.isEmpty ? "" : " " + r.warnings.prefix(3).joined(separator: " "))
    }
    /// Reads the Postiz metrics folder. Read only; the files are never changed.
    func importPostiz(quiet: Bool = false) {
        guard !demo else { return }
        guard FileManager.default.fileExists(atPath: PostizImporter.defaultFolder.appendingPathComponent("latest.json").path) else { if !quiet { notice = "No Postiz metrics at ~/.harbor/postiz-metrics yet." }; return }
        let r = edit { PostizImporter.apply(into: &$0) }
        if !quiet || r.postsAdded > 0 || r.commentsAdded > 0 { notice = "Postiz: " + r.summary }
    }

    // MARK: Demo
    /// Switches to invented demo content (or back to the real data). The real file is left exactly as it was.
    func setDemo(_ on: Bool, reset: Bool = false) {
        guard on != demo || reset else { return }
        let real = ProcessInfo.processInfo.environment["HB_MARKETING_FILE"].map { URL(fileURLWithPath: $0) } ?? AppPaths.support.appendingPathComponent("marketing.json")
        UserDefaults.standard.set(on, forKey: "marketing.demo")
        if reset { try? FileManager.default.removeItem(at: Self.demoURL) }
        let s = MarketingStore(url: on ? Self.demoURL : real)
        if on && s.snapshot.ideas.isEmpty { s.update { $0 = DemoContent.make() } }
        s.onChange = { [weak self] in Task { @MainActor in self?.data = s.snapshot } }
        store = s; demo = on; data = s.snapshot; notice = on ? "Demo content: invented, and kept apart from your real data." : "Back to your real marketing data."
        if feedOn { applyFeed() }
        if !on { importPostiz(quiet: true) }
        onChange?()
    }

    // MARK: Agent feed
    func applyFeed() {
        server?.stop(); server = nil; feedProblem = nil
        guard feedOn else { return }
        let t = token, flag = acceptFlag
        let s = FeedServer(store: store, token: { t }, acceptSuggestions: { flag.value })
        s.onState = { [weak self] problem in Task { @MainActor in self?.feedProblem = problem; if problem != nil { self?.feedOn = false } } }
        s.onHit = { [weak self] h in Task { @MainActor in guard let self else { return }; self.hits.append(h); if self.hits.count > 30 { self.hits.removeFirst(self.hits.count - 30) } } }
        do { try s.start(port: UInt16(clamping: feedPort)); server = s } catch { feedProblem = "Could not start the feed: \(error.localizedDescription)"; feedOn = false }
    }
    func setAccept(_ on: Bool) { acceptSuggestions = on; acceptFlag.value = on }
    func newToken() { cachedToken = FeedToken.make(); objectWillChange.send(); if feedOn { applyFeed() } }
}

final class LockedFlag: @unchecked Sendable {
    private let l = NSLock(); private var v = false
    var value: Bool { get { l.lock(); defer { l.unlock() }; return v } set { l.lock(); v = newValue; l.unlock() } }
}

/// The feed token lives in the Keychain, never in a file.
enum FeedToken {
    private static let service = "dev.example.harbor", account = "marketing-feed"
    static func load() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    @discardableResult
    static func make() -> String {
        let t = FeedServer.newToken()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        var add = q; add[kSecValueData as String] = Data(t.utf8)
        SecItemAdd(add as CFDictionary, nil)
        return t
    }
}
