import Foundation
import CryptoKit

/// Where records go. CloudKit in the app, a fake in tests.
public protocol SnapshotStore: Sendable {
    func prepare() async throws
    func save(_ records: [SnapshotRecord]) async throws
    func delete(_ records: [(kind: SnapshotRecord.Kind, name: String)]) async throws
}

/// The Marketing hub's copy for the companion. `stable` is what the change hash is taken from (it leaves out the build time).
public struct MarketingBlob: Sendable {
    public var payload: Data; public var stable: Data
    public init(payload: Data, stable: Data) { self.payload = payload; self.stable = stable }
}

public struct PublishResult: Equatable, Sendable {
    public var saved: Int, deleted: Int, unchanged: Int
    public var total: Int { saved + unchanged }
}

/// Publishes only what changed. It remembers the hash of every record it has stored, so an unchanged portfolio costs nothing,
/// and a failed upload is retried on the next call because the memory is updated only after the store accepts the write.
public actor SnapshotPublisher {
    private let store: SnapshotStore
    private let stateURL: URL
    private var published: [String: String]   // "Kind/name" -> hash
    private var prepared = false

    public init(store: SnapshotStore, stateURL: URL) {
        self.store = store; self.stateURL = stateURL
        self.published = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: stateURL))) ?? [:]
    }

    static func key(_ k: SnapshotRecord.Kind, _ name: String) -> String { k.rawValue + "/" + name }

    /// The hash ignores `generatedAt` so a rescan that found nothing new does not republish.
    public static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    public static func records(projects: [ProjectSnapshot], portfolio: PortfolioSnapshot, docs: [AppDocsSnapshot] = [], marketing: MarketingBlob? = nil, now: Date) throws -> [SnapshotRecord] {
        let enc = SnapshotCoding.encoder
        var out: [SnapshotRecord] = []
        for p in projects {
            let d = try enc.encode(p)
            out.append(SnapshotRecord(kind: .project, name: SnapshotRecord.projectName(p.id), schema: SnapshotSchema.version, hash: hash(d), updatedAt: now, payload: d))
        }
        for d in docs {   // Portfolio-type records named docs.<id>, like the companion's edits.<device> ones
            let data = try enc.encode(d)
            out.append(SnapshotRecord(kind: .portfolio, name: SnapshotRecord.docsName(d.projectId), schema: SnapshotSchema.version, hash: hash(data), updatedAt: now, payload: data))
        }
        if let m = marketing {   // the Marketing hub's companion copy: opaque bytes here, so HarborSync needs no knowledge of it
            out.append(SnapshotRecord(kind: .portfolio, name: SnapshotRecord.marketingName, schema: SnapshotSchema.version, hash: hash(m.stable), updatedAt: now, payload: m.payload))
        }
        var stable = portfolio; stable.generatedAt = .distantPast
        let h = hash(try enc.encode(stable))
        out.append(SnapshotRecord(kind: .portfolio, name: SnapshotRecord.portfolioName, schema: SnapshotSchema.version, hash: h, updatedAt: now, payload: try enc.encode(portfolio)))
        return out
    }

    @discardableResult
    public func publish(projects: [ProjectSnapshot], portfolio: PortfolioSnapshot, docs: [AppDocsSnapshot] = [], marketing: MarketingBlob? = nil, now: Date = Date()) async throws -> PublishResult {
        if !prepared { try await store.prepare(); prepared = true }
        let all = try Self.records(projects: projects, portfolio: portfolio, docs: docs, marketing: marketing, now: now)
        let changed = all.filter { published[Self.key($0.kind, $0.name)] != $0.hash }
        let live = Set(all.map { Self.key($0.kind, $0.name) })
        let gone = published.keys.filter { !live.contains($0) }.compactMap { k -> (kind: SnapshotRecord.Kind, name: String)? in
            let parts = k.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2, let kind = SnapshotRecord.Kind(rawValue: parts[0]) else { return nil }
            return (kind, parts[1])
        }
        if !changed.isEmpty { try await store.save(changed) }
        if !gone.isEmpty { try await store.delete(gone) }
        for r in changed { published[Self.key(r.kind, r.name)] = r.hash }
        for g in gone { published[Self.key(g.kind, g.name)] = nil }
        if !changed.isEmpty || !gone.isEmpty { try? JSONEncoder().encode(published).write(to: stateURL, options: .atomic) }
        return PublishResult(saved: changed.count, deleted: gone.count, unchanged: all.count - changed.count)
    }

    /// Forget what was published, so the next publish sends everything again (used after "forget this device" or an iCloud account change).
    public func reset() { published = [:]; prepared = false; try? FileManager.default.removeItem(at: stateURL) }
}
