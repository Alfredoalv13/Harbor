import Foundation

// MARK: Postiz feed (metrics folder)

public struct PostizReport: Equatable, Sendable {
    public var postsSeen = 0, postsAdded = 0, metricsUpdated = 0, linkedToSchedule = 0, commentsAdded = 0, followerPoints = 0
    public var warnings: [String] = []
    public init() {}
    public var summary: String { "\(postsSeen) posts read: \(postsAdded) new, \(metricsUpdated) updated, \(commentsAdded) new comments." }
}

/// Reads `~/.harbor/postiz-metrics/latest.json` and `comments.json`. Read only: the files are never written.
/// Numbers land in the 24 hour, 7 day or 30 day slot only when the post is close to that age when they are read; otherwise they are kept as "latest".
public enum PostizImporter {
    public static var defaultFolder: URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".harbor/postiz-metrics", isDirectory: true) }

    public static func apply(latest: Data?, comments: Data?, into data: inout MarketingData, now: Date = Date(), calendar: Calendar = .current) -> PostizReport {
        var rep = PostizReport()
        if let latest {
            guard let root = (try? JSONSerialization.jsonObject(with: latest)) as? [String: Any] else { rep.warnings.append("latest.json is not valid."); return rep }
            for a in (root["accounts"] as? [[String: Any]] ?? []) {
                guard let ch = Channel.from(a["platform"] as? String), let handle = a["handle"] as? String else { continue }
                let acct = account(ch, handle, &data)
                if let f = (a["followers"] as? NSNumber)?.intValue {
                    let p = FollowerPoint(accountID: acct, weekStart: Weeks.start(of: now, calendar: calendar), count: f)
                    if let i = data.followers.firstIndex(where: { $0.id == p.id }) { data.followers[i] = p } else { data.followers.append(p) }
                    rep.followerPoints += 1
                }
            }
            for p in (root["posts"] as? [[String: Any]] ?? []) {
                guard let ch = Channel.from(p["platform"] as? String), let link = p["link"] as? String, !link.isEmpty, let date = parseDate(p["date"] as? String) else { continue }
                rep.postsSeen += 1
                let acct = account(ch, (p["account"] as? String) ?? "", &data)
                // Instagram answers 0 for everything in the first hours. That is not a real count yet, so it is kept as unknown, not zero.
                let young = now.timeIntervalSince(date) < 24 * 3600
                func num(_ k: String) -> Int? { let v = int(p[k]); return young && v == 0 ? nil : v }
                let m = Metrics(views: num("views"), likes: num("likes"), replies: num("comments"), reposts: num("shares"), saves: num("saves"), at: now)
                var idx = data.log.firstIndex { sameLink($0.link, link) }
                if idx == nil {
                    var e = PostLogEntry(date: date, channel: ch, accountID: acct, kind: kindFor(p["type"] as? String), link: link, postedBy: "Postiz", source: .postiz, caption: (p["caption"] as? String) ?? "")
                    if let s = data.schedule.firstIndex(where: { $0.status == .scheduled && $0.accountID == acct && abs($0.date.timeIntervalSince(date)) < 12 * 3600 }) {
                        e.ideaID = data.schedule[s].ideaID; e.kind = data.schedule[s].kind; e.scheduledID = data.schedule[s].id
                        data.schedule[s].status = .posted; data.schedule[s].logID = e.id; rep.linkedToSchedule += 1
                        if let i = data.ideas.firstIndex(where: { $0.id == e.ideaID }) { data.ideas[i].status = data.schedule[s].repost > 0 ? .reposting : .posted }
                    }
                    data.log.append(e); idx = data.log.count - 1; rep.postsAdded += 1
                }
                guard let i = idx else { continue }
                guard !m.isEmpty else { continue }
                var cur = data.log[i].metrics[PostLogEntry.latestKey] ?? Metrics(); cur.merge(m); data.log[i].metrics[PostLogEntry.latestKey] = cur
                if let w = windowFor(age: now.timeIntervalSince(date) / 3600), data.log[i].metrics[w.rawValue]?.isEmpty ?? true { data.log[i].metrics[w.rawValue] = m }
                rep.metricsUpdated += 1
            }
        }
        if let comments {
            if let root = (try? JSONSerialization.jsonObject(with: comments)) as? [String: Any] {
                for c in (root["new_comments"] as? [[String: Any]] ?? []) {
                    guard let id = c["id"] as? String, let text = c["text"] as? String, !data.comments.contains(where: { $0.id == id }) else { continue }
                    let ch = Channel.from(c["platform"] as? String) ?? .instagram
                    let acct = account(ch, (c["account"] as? String) ?? "", &data)
                    let postLink = (c["post_link"] as? String) ?? ""
                    let idea = data.log.first { !postLink.isEmpty && sameLink($0.link, postLink) }?.ideaID
                    data.comments.append(EngagementComment(id: id, channel: ch, accountID: acct, author: (c["author"] as? String) ?? "", text: text, link: (c["comment_link"] as? String) ?? "",
                                                           postLink: postLink, date: parseDate(c["created_at"] as? String) ?? now, ideaID: idea, source: .postiz))
                    rep.commentsAdded += 1
                }
            } else { rep.warnings.append("comments.json is not valid.") }
        }
        data.lastPostizImport = now
        return rep
    }

    public static func apply(folder: URL = defaultFolder, into data: inout MarketingData, now: Date = Date()) -> PostizReport {
        let l = try? Data(contentsOf: folder.appendingPathComponent("latest.json")), c = try? Data(contentsOf: folder.appendingPathComponent("comments.json"))
        if l == nil && c == nil { var r = PostizReport(); r.warnings.append("No metrics found in \(folder.path)."); return r }
        return apply(latest: l, comments: c, into: &data, now: now)
    }

    /// The slot a reading belongs to: only when the post is at most half again as old as the checkpoint.
    public static func windowFor(age hours: Double) -> MetricWindow? { MetricWindow.allCases.reversed().first { hours >= $0.hours && hours < $0.hours * 1.5 } }

    static func account(_ ch: Channel, _ handle: String, _ data: inout MarketingData) -> String {
        let h = handle.lowercased().replacingOccurrences(of: "@", with: "")
        if let a = data.accounts.first(where: { $0.channel == ch && ($0.handle.lowercased().replacingOccurrences(of: "@", with: "") == h || $0.label.lowercased() == h) }) { return a.id }
        // A channel with a single account takes unnamed posts.
        let same = data.accounts.filter { $0.channel == ch }
        if h.isEmpty, same.count == 1 { return same[0].id }
        let id = "\(ch.rawValue)-\(RecordingQueue.slug(handle.isEmpty ? "account" : handle))"
        data.accounts.append(Account(id: id, channel: ch, handle: handle, label: "\(ch.title) \(handle)")); return id
    }
    static func sameLink(_ a: String, _ b: String) -> Bool {
        func n(_ s: String) -> String { var t = s.lowercased(); while t.hasSuffix("/") { t.removeLast() }; return t.components(separatedBy: "?").first ?? t }
        return n(a) == n(b)
    }
    static func int(_ v: Any?) -> Int? { (v as? NSNumber).map { $0.intValue } }
    static func kindFor(_ t: String?) -> FormatKind? {
        switch (t ?? "").uppercased() { case "REELS", "REEL", "VIDEO": .video; case "CAROUSEL_ALBUM", "CAROUSEL": .carousel; case "IMAGE", "FEED": .image; default: nil }
    }
    static func parseDate(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]; if let d = f.date(from: s) { return d }
        let g = DateFormatter(); g.locale = Locale(identifier: "en_US_POSIX"); g.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"; return g.date(from: s)
    }
}

// MARK: Scoreboard

public struct ScoredPost: Codable, Hashable, Sendable, Identifiable {
    public var id: String                  // the log id
    public var ideaID: String?; public var hook: String; public var category: String?; public var format: String?
    public var channel: String; public var accountID: String; public var app: String?
    public var date: Date; public var views: Int; public var engagement: Int
    /// views divided by the median of the account's other posts.
    public var vsMedian: Double?
    public var beatsMedian2x: Bool
}
public struct GroupStat: Codable, Hashable, Sendable, Identifiable {
    public var id: String { key }
    public var key: String; public var posts: Int; public var medianViews: Double; public var totalViews: Int; public var totalEngagement: Int
}
public struct WeeklyMedian: Codable, Hashable, Sendable { public var weekStart: Date; public var medianViews: Double; public var posts: Int }
public struct Scoreboard: Codable, Equatable, Sendable {
    public var window: String
    public var posts: [ScoredPost]
    public var best: [ScoredPost], worst: [ScoredPost], doubleDown: [ScoredPost]
    public var byHook: [GroupStat], byCategory: [GroupStat], byFormat: [GroupStat], byChannel: [GroupStat], byApp: [GroupStat]
    public var accountMedians: [String: [WeeklyMedian]]
    public var accountMedianNow: [String: Double]
    public var followers: [String: [FollowerPoint]]
}

public enum ScoreboardBuilder {
    /// `window` is "24h" style raw key (h24, d7, d30) for a fair comparison, or "latest" for the newest numbers whatever the age.
    /// Only posts that have views in that window count. A post beats its account's median when it has at least 2x the median of the account's other posts (three or more others, median above zero).
    public static func build(_ data: MarketingData, window: String = MetricWindow.d7.rawValue, calendar: Calendar = .current) -> Scoreboard {
        struct Row { var e: PostLogEntry; var views: Int; var eng: Int }
        let rows: [Row] = data.log.compactMap { e in
            guard let m = e.metrics[window], let v = m.views else { return nil }; return Row(e: e, views: v, eng: m.engagement) }
        var byAccount: [String: [Int]] = [:]
        for r in rows { byAccount[r.e.accountID, default: []].append(r.views) }

        var scored: [ScoredPost] = rows.map { r in
            let idea = data.idea(r.e.ideaID)
            var others = byAccount[r.e.accountID] ?? []; if let i = others.firstIndex(of: r.views) { others.remove(at: i) }
            let med = others.count >= 3 ? median(others) : nil
            let ratio = med.flatMap { $0 > 0 ? Double(r.views) / $0 : nil }
            let hook: String = {
                guard let idea else { return "" }
                return r.e.kind == .newHook ? (idea.version(.newHook)?.hook ?? idea.hook) : idea.hook }()
            return ScoredPost(id: r.e.id, ideaID: r.e.ideaID, hook: hook, category: idea?.category.title, format: r.e.kind?.title, channel: r.e.channel.title,
                              accountID: r.e.accountID, app: idea?.app, date: r.e.date, views: r.views, engagement: r.eng, vsMedian: ratio, beatsMedian2x: (ratio ?? 0) >= 2)
        }
        scored.sort { $0.views != $1.views ? $0.views > $1.views : $0.date > $1.date }

        func groups(_ key: (ScoredPost) -> String?) -> [GroupStat] {
            var d: [String: [ScoredPost]] = [:]
            for p in scored { if let k = key(p), !k.isEmpty { d[k, default: []].append(p) } }
            return d.map { GroupStat(key: $0.key, posts: $0.value.count, medianViews: median($0.value.map(\.views)), totalViews: $0.value.map(\.views).reduce(0, +), totalEngagement: $0.value.map(\.engagement).reduce(0, +)) }
                .sorted { $0.medianViews != $1.medianViews ? $0.medianViews > $1.medianViews : $0.key < $1.key }
        }

        var medians: [String: [WeeklyMedian]] = [:]
        for (acct, list) in Dictionary(grouping: rows, by: { $0.e.accountID }) {
            let byWeek = Dictionary(grouping: list, by: { Weeks.start(of: $0.e.date, calendar: calendar) })
            medians[acct] = byWeek.map { WeeklyMedian(weekStart: $0.key, medianViews: median($0.value.map(\.views)), posts: $0.value.count) }.sorted { $0.weekStart < $1.weekStart }
        }
        let nowMedian = byAccount.mapValues { median($0) }
        var fol: [String: [FollowerPoint]] = [:]
        for f in data.followers.sorted(by: { $0.weekStart < $1.weekStart }) { fol[f.accountID, default: []].append(f) }

        return Scoreboard(window: window, posts: scored, best: Array(scored.prefix(5)), worst: Array(scored.reversed().prefix(5)), doubleDown: scored.filter(\.beatsMedian2x),
                          byHook: groups { $0.ideaID == nil ? nil : $0.hook }, byCategory: groups(\.category), byFormat: groups(\.format), byChannel: groups { $0.channel }, byApp: groups(\.app),
                          accountMedians: medians, accountMedianNow: nowMedian, followers: fol)
    }

    public static func median(_ xs: [Int]) -> Double {
        let s = xs.sorted(); guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? Double(s[s.count / 2]) : Double(s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

// MARK: Funnel

public struct FunnelSummary: Codable, Equatable, Sendable {
    public var visits = 0, trialsStarted = 0, trialsActivated = 0, paid = 0
    public var revenue = 0.0
    public var foundingSold = 0, foundingLeft = 50
    public var trialRate: Double?, activationRate: Double?, paidRate: Double?
}
public struct Attribution: Codable, Hashable, Sendable, Identifiable {
    public var id: String; public var label: String; public var conversions: Int; public var paid: Int; public var revenue: Double
}

public enum FunnelMath {
    public static let foundingSeats = 50
    public static func summary(_ data: MarketingData, app: String? = nil, since: Date? = nil) -> FunnelSummary {
        let weeks = data.funnel.filter { (app == nil || $0.app == app) && (since == nil || $0.weekStart >= since!) }
        var s = FunnelSummary()
        s.visits = weeks.map(\.visits).reduce(0, +); s.trialsStarted = weeks.map(\.trialsStarted).reduce(0, +)
        s.trialsActivated = weeks.map(\.trialsActivated).reduce(0, +); s.paid = weeks.map(\.paid).reduce(0, +); s.revenue = weeks.map(\.revenue).reduce(0, +)
        // Seats sold is a running total, so the newest week of each app is the truth; two apps add up.
        let latestPerApp = Dictionary(grouping: data.funnel.filter { app == nil || $0.app == app }, by: \.app).compactMap { $0.value.max { $0.weekStart < $1.weekStart }?.foundingSold }
        s.foundingSold = min(foundingSeats, latestPerApp.reduce(0, +)); s.foundingLeft = foundingSeats - s.foundingSold
        s.trialRate = s.visits > 0 ? Double(s.trialsStarted) / Double(s.visits) : nil
        s.activationRate = s.trialsStarted > 0 ? Double(s.trialsActivated) / Double(s.trialsStarted) : nil
        s.paidRate = s.trialsActivated > 0 ? Double(s.paid) / Double(s.trialsActivated) : nil
        return s
    }
    public static func revenueByApp(_ data: MarketingData) -> [(app: String, revenue: Double)] {
        Dictionary(grouping: data.funnel, by: \.app).map { ($0.key, $0.value.map(\.revenue).reduce(0, +)) }.sorted { $0.1 > $1.1 }
    }
    /// What brought conversions in: posts (by idea and hook) and outreach threads. Conversions without a source are counted as "Unknown".
    public static func attribution(_ data: MarketingData) -> [Attribution] {
        var out: [String: Attribution] = [:]
        func add(_ key: String, _ label: String, _ c: Conversion) {
            var a = out[key] ?? Attribution(id: key, label: label, conversions: 0, paid: 0, revenue: 0)
            a.conversions += 1; if c.kind == .paid || c.kind == .founding { a.paid += 1; a.revenue += c.amount }
            out[key] = a
        }
        for c in data.conversions {
            if let l = c.logID, let e = data.log.first(where: { $0.id == l }) {
                let label = e.ideaID.map { id in "\(id) · \(data.idea(id)?.hook ?? "")" } ?? "Post \(e.link)"
                add("log:" + l, "\(label) (\(e.channel.title))", c)
            } else if let o = c.outreachID, let t = data.outreach.first(where: { $0.id == o }) { add("out:" + o, "\(t.platform.title) outreach: \(t.who)", c) }
            else { add("unknown", "Unknown source", c) }
        }
        return out.values.sorted { $0.revenue != $1.revenue ? $0.revenue > $1.revenue : $0.conversions > $1.conversions }
    }
}
