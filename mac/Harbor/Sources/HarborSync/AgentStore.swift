import Foundation

/// Persistent bridge state, kept in the app's own support folder (never in the shared folder, so the bot cannot forge ownership).
public final class AgentStore: @unchecked Sendable {
    private struct State: Codable {
        var botNodeIDs: [String] = []
        var pending: [AgentPendingItem] = []
        var handled: [String] = []
        var results: [AgentResult] = []
    }
    private let url: URL
    private let lock = NSLock()
    private var state = State()
    private static let handledMax = 1000

    public init(url: URL) {
        self.url = url
        if let d = try? Data(contentsOf: url), let s = try? SnapshotCoding.decoder.decode(State.self, from: d) { state = s }
    }

    private func sync<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

    public var botNodeIDs: Set<String> { sync { Set(state.botNodeIDs) } }
    public var pending: [AgentPendingItem] { sync { state.pending } }
    public var results: [AgentResult] { sync { state.results } }

    public func addBotNode(_ id: String) { sync { if !state.botNodeIDs.contains(id) { state.botNodeIDs.append(id) }; saveLocked() } }
    public func removeBotNode(_ id: String) { sync { state.botNodeIDs.removeAll { $0 == id }; saveLocked() } }
    public func isBotNode(_ id: String) -> Bool { sync { state.botNodeIDs.contains(id) } }
    public func hasHandled(_ itemID: String) -> Bool { sync { state.handled.contains(itemID) } }
    public func markHandled(_ itemID: String) {
        sync {
            guard !state.handled.contains(itemID) else { return }
            state.handled.append(itemID)
            if state.handled.count > Self.handledMax { state.handled.removeFirst(state.handled.count - Self.handledMax) }
            saveLocked()
        }
    }
    public func addPending(_ p: AgentPendingItem) { sync { state.pending.removeAll { $0.id == p.id }; state.pending.append(p); saveLocked() } }
    public func removePending(_ id: String) { sync { state.pending.removeAll { $0.id == id }; saveLocked() } }
    public func record(_ r: AgentResult) {
        sync {
            state.results.removeAll { $0.id == r.id }
            state.results.append(r)
            if state.results.count > AgentLimits.resultsMax { state.results.removeFirst(state.results.count - AgentLimits.resultsMax) }
            saveLocked()
        }
    }
    public func save() { sync { saveLocked() } }

    private func saveLocked() {
        let e = SnapshotCoding.encoder
        guard let d = try? e.encode(state) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".tmp-" + UUID().uuidString)
        do {
            try d.write(to: tmp)
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: url) }
        } catch { try? fm.removeItem(at: tmp) }
    }
}
