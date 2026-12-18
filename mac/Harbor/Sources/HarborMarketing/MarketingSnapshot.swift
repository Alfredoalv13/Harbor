import Foundation

/// What the companion devices see of the Marketing hub: a trimmed, read-only copy the Mac publishes as one encrypted record named `marketing`.
/// File paths never leave the Mac, long text is cut, and the whole thing is kept under CloudKit's 1 MB record limit.
public struct MarketingSnapshot: Codable, Equatable, Sendable {
    public static let recordName = "marketing"
    public static let maxBytes = 700 * 1024
    public var schema = 1
    public var generatedAt: Date
    public var apps: [AppInfo], accounts: [Account]
    public var ideas: [Idea]
    public var queue: [String]                     // idea ids in recording order
    public var fileNames: [String: String]         // idea id -> the next take's file name
    public var schedule: [ScheduledItem]
    public var log: [PostLogEntry]
    public var comments: [EngagementComment]
    public var outreach: [OutreachItem], skipList: [SkipEntry]
    public var funnel: [FunnelWeek], conversions: [Conversion]
    public var funnelTotals: FunnelSummary, attribution: [Attribution]
    public var followers: [FollowerPoint]
    public var claims: [Claim], prices: [PriceEntry]
    public var scoreboards: [String: Scoreboard]   // by window: h24, d7, d30, latest
    public var spacingHours: Double
    public var pendingSuggestions: Int

    public static func build(_ d: MarketingData, now: Date = Date()) -> MarketingSnapshot {
        var briefLimit = 1200, logLimit = 300
        while true {
            let s = make(d, now: now, briefLimit: briefLimit, logLimit: logLimit)
            if briefLimit <= 200 || ((try? SnapshotEncoding.encoder.encode(s))?.count ?? 0) <= maxBytes { return s }
            briefLimit = briefLimit / 2; logLimit = max(60, logLimit * 2 / 3)
        }
    }

    private static func make(_ d: MarketingData, now: Date, briefLimit: Int, logLimit: Int) -> MarketingSnapshot {
        func cut(_ s: String, _ n: Int) -> String { s.count <= n ? s : String(s.prefix(n)) + "…" }
        let ideas = d.ideas.map { i -> Idea in
            var x = i; x.brief = cut(i.brief, briefLimit); x.proof = cut(i.proof, 300); x.note = cut(i.note, 300)
            x.versions = i.versions.map { v in var y = v; y.file = nil; y.text = y.text.map { cut($0, 600) }; return y }
            x.takes = i.takes.map { Take(n: $0.n, file: URL(fileURLWithPath: $0.file).lastPathComponent, at: $0.at) }
            return x
        }
        let queue = RecordingQueue.queue(d)
        let window = DateInterval(start: now.addingTimeInterval(-45 * 86400), end: now.addingTimeInterval(200 * 86400))
        let log = d.log.sorted { $0.date > $1.date }.prefix(logLimit).map { e -> PostLogEntry in var x = e; x.caption = cut(e.caption, 160); return x }
        var boards: [String: Scoreboard] = [:]
        for w in MetricWindow.allCases.map(\.rawValue) + [PostLogEntry.latestKey] { boards[w] = ScoreboardBuilder.build(d, window: w) }
        return MarketingSnapshot(
            generatedAt: now, apps: d.apps, accounts: d.accounts, ideas: ideas, queue: queue.map(\.id),
            fileNames: Dictionary(queue.map { ($0.id, RecordingQueue.fileName($0)) }, uniquingKeysWith: { a, _ in a }),
            schedule: d.schedule.filter { window.contains($0.date) }, log: Array(log),
            comments: Array(d.comments.sorted { $0.date > $1.date }.prefix(150).map { c in var x = c; x.text = cut(c.text, 500); x.draft = cut(c.draft, 800); return x }),
            outreach: d.outreach.sorted { $0.foundAt > $1.foundAt }.prefix(150).map { o in var x = o; x.draft = cut(o.draft, 800); x.problem = cut(o.problem, 400); x.notes = cut(o.notes, 300); return x },
            skipList: d.skipList, funnel: Array(d.funnel.sorted { $0.weekStart > $1.weekStart }.prefix(52)), conversions: Array(d.conversions.sorted { $0.date > $1.date }.prefix(200)),
            funnelTotals: FunnelMath.summary(d), attribution: Array(FunnelMath.attribution(d).prefix(40)),
            followers: Array(d.followers.sorted { $0.weekStart > $1.weekStart }.prefix(400)), claims: d.claims, prices: d.prices, scoreboards: boards,
            spacingHours: d.spacing.xCrossAccountHours, pendingSuggestions: d.pendingSuggestions.count)
    }

    /// The bytes that decide whether the record changed: everything but the time it was built.
    public func stableData() throws -> Data { var s = self; s.generatedAt = .distantPast; return try SnapshotEncoding.encoder.encode(s) }
    public func data() throws -> Data { try SnapshotEncoding.encoder.encode(self) }
    public static func decode(_ d: Data) -> MarketingSnapshot? { try? SnapshotEncoding.decoder.decode(MarketingSnapshot.self, from: d) }
}

enum SnapshotEncoding {
    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
