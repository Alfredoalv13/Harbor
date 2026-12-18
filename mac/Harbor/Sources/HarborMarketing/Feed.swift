import Foundation

/// The read-only JSON the agent feed serves. Every document has `generatedAt` and `readOnly: true`.
public enum MarketingFeed {
    public static let names = ["index", "ideas", "queue", "calendar", "posts", "scoreboard", "comments", "outreach", "funnel", "truth", "accounts", "suggestions", "all"]

    struct Envelope<T: Encodable>: Encodable { var generatedAt: Date; var readOnly = true; var name: String; var data: T }
    struct Index: Encodable {
        var service = "Harbor Marketing feed", version = 1
        var endpoints: [String]; var counts: [String: Int]; var acceptsSuggestions: Bool
        var note = "Reads are read-only. An agent writes only by POST /v1/suggestions, and only when the owner turned that on; every suggestion waits for approval in Harbor and can be rejected or undone. Nothing is ever posted or sent. In metrics, a number that is missing is unknown, never zero."
    }
    struct Queue: Encodable { var next: [Item]
        struct Item: Encodable { var id, app, hook, brief, proof, category, language, fileName, rawPath: String; var verify, hold: Bool; var takes: Int } }
    struct CalendarDoc: Encodable { var scheduled: [ScheduledItem]; var spacingRules: SpacingRules; var repostConfig: RepostConfig }
    struct Posts: Encodable { var window: String; var posts: [PostLogEntry]; var dueMetrics: [Due]
        struct Due: Encodable { var postID: String; var windows: [String] } }
    struct Funnel: Encodable { var weeks: [FunnelWeek]; var totals: FunnelSummary; var revenueByApp: [Rev]; var conversions: [Conversion]; var attribution: [Attribution]
        struct Rev: Encodable { var app: String; var revenue: Double } }
    struct SuggestionsDoc: Encodable { var pending: Int; var suggestions: [SuggestionRow] }
    struct SuggestionRow: Encodable {
        var id: String, kind: String, status: String, summary: String; var receivedAt: Date; var decidedAt: Date?; var result: String?; var checks: [String]?
        init(_ s: Suggestion, _ d: MarketingData) { id = s.id; kind = s.kind.rawValue; status = s.status.rawValue; summary = s.summary(d); receivedAt = s.receivedAt; decidedAt = s.decidedAt; result = s.result; checks = s.checks }
    }
    struct Truth: Encodable { var claims: [Claim]; var prices: [PriceEntry] }
    struct Outreach: Encodable { var items: [OutreachItem]; var skipList: [SkipEntry] }

    /// JSON for one endpoint, or nil when the name is unknown. `query` carries optional `window` (h24, d7, d30, latest) and `status` filters.
    public static func document(_ name: String, data d: MarketingData, now: Date = Date(), query: [String: String] = [:], acceptsSuggestions: Bool = false) -> Data? {
        func enc<T: Encodable>(_ v: T) -> Data? { try? encoder.encode(Envelope(generatedAt: now, name: name, data: v)) }
        let window = query["window"].flatMap { w in (MetricWindow(rawValue: w) != nil || w == PostLogEntry.latestKey) ? w : nil } ?? MetricWindow.d7.rawValue
        switch name {
        case "index":
            return enc(Index(endpoints: names.map { "/v1/" + $0 }, counts: ["ideas": d.ideas.count, "scheduled": d.schedule.filter { $0.status == .scheduled }.count, "posts": d.log.count,
                                                                         "newComments": d.comments.filter { $0.status == .new }.count, "outreachToDo": d.outreach.filter { $0.status == .todo }.count,
                                                                         "pendingSuggestions": d.pendingSuggestions.count], acceptsSuggestions: acceptsSuggestions))
        case "ideas":
            var ideas = d.ideas
            if let s = query["status"] { ideas = ideas.filter { $0.status.rawValue == s } }
            return enc(ideas)
        case "queue":
            return enc(Queue(next: RecordingQueue.queue(d).map { i in
                Queue.Item(id: i.id, app: i.app, hook: i.hook, brief: i.brief, proof: i.proof, category: i.category.title, language: i.language.title,
                           fileName: RecordingQueue.fileName(i), rawPath: RecordingQueue.rawURL(i).path, verify: i.verify, hold: i.hold, takes: i.takes.count) }))
        case "calendar": return enc(CalendarDoc(scheduled: d.schedule, spacingRules: d.spacing, repostConfig: d.repost))
        case "posts":
            return enc(Posts(window: window, posts: d.log.sorted { $0.date > $1.date }, dueMetrics: d.log.compactMap { e in
                let due = e.dueWindows(now: now); return due.isEmpty ? nil : Posts.Due(postID: e.id, windows: due.map(\.rawValue)) }))
        case "scoreboard": return enc(ScoreboardBuilder.build(d, window: window))
        case "comments":
            var c = d.comments.sorted { $0.date > $1.date }
            if let s = query["status"] { c = c.filter { $0.status.rawValue == s } }
            return enc(c)
        case "outreach": return enc(Outreach(items: d.outreach, skipList: d.skipList))
        case "funnel":
            return enc(Funnel(weeks: d.funnel, totals: FunnelMath.summary(d), revenueByApp: FunnelMath.revenueByApp(d).map { Funnel.Rev(app: $0.app, revenue: $0.revenue) },
                              conversions: d.conversions, attribution: FunnelMath.attribution(d)))
        case "truth": return enc(Truth(claims: d.claims, prices: d.prices))
        case "suggestions":
            var rows = d.suggestions.sorted { $0.receivedAt > $1.receivedAt }
            if let st = query["status"] { rows = rows.filter { $0.status.rawValue == st } }
            return enc(SuggestionsDoc(pending: d.pendingSuggestions.count, suggestions: rows.map { SuggestionRow($0, d) }))
        case "accounts": return enc(AccountsDoc.build(d))
        case "all":
            // Everything the other endpoints serve, in one document.
            struct All: Encodable { var ideas: [Idea]; var calendar: [ScheduledItem]; var posts: [PostLogEntry]; var comments: [EngagementComment]; var outreach: [OutreachItem]
                var skipList: [SkipEntry]; var funnel: [FunnelWeek]; var conversions: [Conversion]; var claims: [Claim]; var prices: [PriceEntry]; var scoreboard: Scoreboard; var accounts: [Account] }
            return enc(All(ideas: d.ideas, calendar: d.schedule, posts: d.log, comments: d.comments, outreach: d.outreach, skipList: d.skipList, funnel: d.funnel,
                           conversions: d.conversions, claims: d.claims, prices: d.prices, scoreboard: ScoreboardBuilder.build(d, window: window), accounts: d.accounts))
        default: return nil
        }
    }
    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys, .prettyPrinted]; return e }
}

public struct SuggestionRejection: Error, Equatable, Sendable { public var reason: String; public var checks: [String]; public init(_ r: String, checks: [String] = []) { reason = r; self.checks = checks } }

public extension Suggestion {
    /// One line saying what approving it would do. Used by the feed and the app.
    func summary(_ d: MarketingData) -> String {
        switch kind {
        case .metricUpdate:
            let e = d.log.first { $0.id == targetID }; let m = metrics ?? Metrics()
            let nums = [("views", m.views), ("likes", m.likes), ("replies", m.replies), ("reposts", m.reposts), ("saves", m.saves), ("profile visits", m.profileVisits), ("link clicks", m.linkClicks), ("follows", m.follows)].compactMap { k, v in v.map { "\(k) \($0)" } }
            return "Numbers for \(e.map { ($0.ideaID ?? $0.channel.title) + " " + $0.date.formatted(.dateTime.month(.abbreviated).day()) } ?? "a post") at \(window ?? "latest"): " + nums.joined(separator: ", ")
        case .draftReply:
            let c = d.resolveComment(targetID) ?? suggestions(d).compactMap(\.comment).first { $0.id == targetID }
            return "Draft reply to \(c?.author ?? "a comment"): \u{201C}\(c?.text.prefix(60) ?? "")\u{201D}"
        case .ideaUpsert:
            let list = ideas ?? [], new = list.filter { i in !d.ideas.contains { $0.id == i.id } }.count
            return list.count == 1 ? "\(new == 1 ? "New idea" : "Update idea") \(list[0].id): \(list[0].hook)" : "\(list.count) ideas (\(new) new, \(list.count - new) already here)"
        case .ideaFlag: return "\(flagSet == false ? "Clear" : "Set") \(flag ?? "") on \(targetID)" + (note.isEmpty ? "" : ": " + note)
        case .truthClaim: return "\(claim?.kind == .banned ? "Banned" : "Approved") claim for \(claim?.app ?? ""): \u{201C}\(claim?.text ?? "")\u{201D}"
        case .truthPrice: return "Price for \(price?.app ?? ""): \(price?.plan ?? "") \(price?.price ?? "")"
        case .outreachItem: return "Outreach (\(outreach?.platform.title ?? "")): \(outreach?.who ?? outreach?.link ?? "")"
        case .comment: return "New comment from \(comment?.author ?? "someone") on \(comment?.channel.title ?? ""): \u{201C}\(comment?.text.prefix(60) ?? "")\u{201D}"
        case .scheduleSuggestion: return "Schedule \(schedule?.ideaID ?? "") on \(d.accountLabel(schedule?.accountID ?? "")) at \(schedule?.date.formatted(date: .abbreviated, time: .shortened) ?? "")"
        case .postRecord: return "Record post on \(d.accountLabel(post?.accountID ?? "")): \(post?.ideaID ?? post?.link ?? "")"
        }
    }
    private func suggestions(_ d: MarketingData) -> [Suggestion] { d.suggestions }
}

public struct AccountsDoc: Encodable {
    public struct Row: Encodable { var id, channel, handle, label: String; var followers: Int?; var followersAsOf: Date?; var followersChange: Int?
        var medianViews7d: Double?, medianViewsLatest: Double?; var postsLogged: Int; var lastPostAt: Date? }
    public var accounts: [Row]
    static func build(_ d: MarketingData) -> AccountsDoc {
        AccountsDoc(accounts: d.accounts.map { a in
            let posts = d.log.filter { $0.accountID == a.id }
            let pts = d.followers.filter { $0.accountID == a.id }.sorted { $0.weekStart < $1.weekStart }
            let v7 = posts.compactMap { $0.metrics["d7"]?.views }, vl = posts.compactMap { $0.metrics[PostLogEntry.latestKey]?.views }
            return Row(id: a.id, channel: a.channel.rawValue, handle: a.handle, label: a.label, followers: pts.last?.count, followersAsOf: pts.last?.weekStart,
                       followersChange: pts.count > 1 ? pts[pts.count - 1].count - pts[pts.count - 2].count : nil,
                       medianViews7d: v7.isEmpty ? nil : ScoreboardBuilder.median(v7), medianViewsLatest: vl.isEmpty ? nil : ScoreboardBuilder.median(vl),
                       postsLogged: posts.count, lastPostAt: posts.map(\.date).max()) })
    }
}

/// What the server tells the agent about each suggestion it just sent.
public struct IntakeInfo: Codable, Equatable, Sendable {
    public var id: String; public var kind: String; public var status: String
    public var duplicateOf: String?            // an identical suggestion is already waiting (or the thing is already there)
    public var commentId: String?              // for a new comment: the id a draftReply can target
    public var checks: [String]?               // content-check results for a schedule suggestion
    public var newIdeas: Int?, existingIdeas: Int?
    public var warnings: [String]?
}
public struct IntakeItem: Sendable { public var suggestion: Suggestion?; public var info: IntakeInfo }

/// Turns a request body into pending suggestions. Anything unknown or out of range is refused whole; nothing here applies a change.
public enum SuggestionIntake {
    public static let maxBody = 1_000_000, maxPerRequest = 20, maxPending = 200, maxIdeasPerSuggestion = 300
    public static let maxDraft = 2000, maxNote = 500, maxMetric = 1_000_000_000
    static let metricKeys = ["views", "likes", "replies", "reposts", "saves", "profileVisits", "linkClicks", "follows"]
    static let ideaIDPattern = #"^[A-Z]{1,6}-\d{1,6}$"#

    /// Body: one object, a list, or `{"suggestions":[...]}`. Kinds and fields are in docs/AGENT_FEED.md.
    public static func parse(_ body: Data, data: MarketingData, now: Date = Date()) -> Result<[IntakeItem], SuggestionRejection> {
        guard body.count <= maxBody else { return .failure(.init("Body too large.")) }
        guard let root = try? JSONSerialization.jsonObject(with: body) else { return .failure(.init("Not valid JSON.")) }
        let list: [[String: Any]]
        if let o = root as? [String: Any], let a = o["suggestions"] as? [[String: Any]] { list = a } else if let o = root as? [String: Any] { list = [o] } else if let a = root as? [[String: Any]] { list = a } else { return .failure(.init("Expected an object or a list of objects.")) }
        guard !list.isEmpty, list.count <= maxPerRequest else { return .failure(.init("Send between 1 and \(maxPerRequest) suggestions.")) }
        guard data.pendingSuggestions.count + list.count <= maxPending else { return .failure(.init("Too many suggestions are waiting for approval. Approve or reject some first.")) }
        var out: [IntakeItem] = []; var waiting = data.pendingSuggestions
        for (n, o) in list.enumerated() {
            switch parseOne(o, data: data, waiting: waiting, now: now) {
            case .failure(let e): return .failure(.init("Item \(n + 1): " + e.reason, checks: e.checks))
            case .success(var item):
                if let s = item.suggestion {
                    if let dup = waiting.first(where: { $0.kind == s.kind && $0.fingerprint == s.fingerprint }) { item.info.duplicateOf = dup.id; item.info.id = dup.id; item.suggestion = nil }
                    else { waiting.append(s) }
                }
                out.append(item)
            }
        }
        return .success(out)
    }

    // MARK: One item

    private static func parseOne(_ o: [String: Any], data d: MarketingData, waiting: [Suggestion], now: Date) -> Result<IntakeItem, SuggestionRejection> {
        func bad(_ m: String, _ checks: [String] = []) -> Result<IntakeItem, SuggestionRejection> { .failure(.init(m, checks: checks)) }
        func str(_ keys: String..., max: Int = 8000) -> String? { for k in keys { if let v = (o[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { return String(v.prefix(max)) } }; return nil }
        let note = str("note", "reason", max: maxNote) ?? ""
        guard let kindRaw = o["kind"] as? String, let kind = SuggestionKind(rawValue: kindRaw) else { return bad("kind must be one of: " + SuggestionKind.allCases.map(\.rawValue).joined(separator: ", ") + ".") }
        var s = Suggestion(kind: kind, receivedAt: now, note: note)
        s.fingerprint = fingerprint(o)
        var info = IntakeInfo(id: s.id, kind: kind.rawValue, status: "pending")
        switch kind {
        case .metricUpdate:
            guard let ref = str("post", "url"), let e = d.log.first(where: { $0.id == ref || PostizImporter.sameLink($0.link, ref) }) else { return bad("post not found. Use the post id or its link.") }
            let w = str("window") ?? PostLogEntry.latestKey
            guard MetricWindow(rawValue: w) != nil || w == PostLogEntry.latestKey else { return bad("window must be h24, d7, d30 or latest.") }
            guard let mo = o["metrics"] as? [String: Any], !mo.isEmpty else { return bad("metrics are required.") }
            var m = Metrics()
            for (k, v) in mo {
                guard metricKeys.contains(k), let num = v as? NSNumber, !(v is Bool), num.doubleValue == num.doubleValue.rounded(), num.intValue >= 0, num.intValue <= maxMetric else { return bad("metric \(k) must be a whole number from 0 to \(maxMetric).") }
                let i = num.intValue
                switch k { case "views": m.views = i; case "likes": m.likes = i; case "replies": m.replies = i; case "reposts": m.reposts = i; case "saves": m.saves = i
                case "profileVisits": m.profileVisits = i; case "linkClicks": m.linkClicks = i; default: m.follows = i }
            }
            s.targetID = e.id; s.window = w; s.metrics = m
        case .draftReply:
            guard let ref = str("comment", "commentId", "url", "commentUrl") else { return bad("comment is required: the comment id or its url.") }
            guard let c = d.resolveComment(ref)?.id ?? waiting.compactMap(\.comment).first(where: { $0.id == ref || (!$0.link.isEmpty && PostizImporter.sameLink($0.link, ref)) })?.id
            else { return bad("comment not found. Send it first with kind \"comment\", or use an id or url that is in the inbox.") }
            guard let dr = str("draft", max: maxDraft + 1), dr.count <= maxDraft else { return bad("draft must be 1 to \(maxDraft) characters.") }
            s.targetID = c; s.draft = dr
        case .ideaUpsert:
            var rows: [[String: Any]] = []
            if let a = o["ideas"] as? [[String: Any]] { rows = a } else if let one = o["idea"] as? [String: Any] { rows = [one] } else if o["id"] != nil { var r = o; r["kind"] = nil; rows = [r] }
            guard !rows.isEmpty else { return bad("ideas are required: one idea object or a list under \"ideas\".") }
            guard rows.count <= maxIdeasPerSuggestion else { return bad("Send at most \(maxIdeasPerSuggestion) ideas per suggestion.") }
            var ideas: [Idea] = [], warnings: [String] = []
            var scratch = MarketingData(); scratch.apps = d.apps
            for (n, r) in rows.enumerated() {
                guard let id = (r["id"] as? String)?.trimmingCharacters(in: .whitespaces).uppercased(), id.range(of: ideaIDPattern, options: .regularExpression) != nil else { return bad("idea \(n + 1): id must look like SP-001.") }
                guard !ideas.contains(where: { $0.id == id }) else { return bad("idea \(id) appears twice in this request.") }
                if let h = r["hook"] as? String, h.count > 500 { return bad("idea \(id): hook is longer than 500 characters.") }
                scratch.ideas = []
                // The importer accepts several spellings of the id key. Drop them all so the id it uses is exactly the one checked above.
                let idAliases = Set(IdeaImporter.idKeys)
                var row = r.filter { !idAliases.contains($0.key.lowercased().replacingOccurrences(of: " ", with: "_")) }; row["id"] = id
                let rep = IdeaImporter.importIdeas(from: (try? JSONSerialization.data(withJSONObject: [row])) ?? Data(), into: &scratch)
                guard var idea = scratch.ideas.first, rep.added == 1, idea.id == id, id.range(of: ideaIDPattern, options: .regularExpression) != nil else { return bad("idea \(id): could not be read.") }
                if idea.hook.isEmpty { return bad("idea \(id): hook is required.") }
                idea.brief = String(idea.brief.prefix(8000)); idea.proof = String(idea.proof.prefix(2000))
                if let st = IdeaStatus.from(row["status"] as? String), ![.idea, .ready].contains(st) { warnings.append("\(id): status \(st.rawValue) was not used; new ideas start as idea or ready.") }
                if ![.idea, .ready].contains(idea.status) { idea.status = .idea }
                idea.note = ""
                for f in (r["formats"] as? [String] ?? []) { if let k = formatKind(f, channel: nil), idea.version(k) == nil { idea.versions.append(IdeaVersion(kind: k)) } else if formatKind(f, channel: nil) == nil { warnings.append("\(id): unknown format \(f).") } }
                ideas.append(idea)
            }
            s.ideas = ideas
            let new = ideas.filter { i in !d.ideas.contains { $0.id == i.id } }.count
            info.newIdeas = new; info.existingIdeas = ideas.count - new; info.warnings = warnings.isEmpty ? nil : warnings
        case .ideaFlag:
            guard let id = str("ideaId", "idea")?.uppercased(), d.ideas.contains(where: { $0.id == id }) || waiting.contains(where: { $0.ideas?.contains { $0.id == id } == true }) else { return bad("idea not found.") }
            guard let f = str("flag")?.uppercased(), f == "VERIFY" || f == "HOLD" else { return bad("flag must be VERIFY or HOLD.") }
            guard !note.isEmpty else { return bad("a reason is required.") }
            s.targetID = id; s.flag = f
            if let b = o["set"] as? Bool { s.flagSet = b } else if let b = o["clear"] as? Bool { s.flagSet = !b } else { s.flagSet = true }
        case .truthClaim:
            guard let app = str("app", max: 100), let text = str("text", max: 501), text.count <= 500 else { return bad("app and text (up to 500 characters) are required.") }
            guard let t = str("type", "claimType")?.lowercased(), let ck = ClaimKind(rawValue: t) else { return bad("type must be approved or banned.") }
            s.claim = Claim(app: app, kind: ck, text: text, note: note)
        case .truthPrice:
            guard let app = str("app", max: 100), let plan = str("plan", max: 100), let price = str("price", max: 100) else { return bad("app, plan and price are required.") }
            var cur = str("currency", max: 8)?.uppercased()
            if let c = cur, c.range(of: "^[A-Z]{3}$", options: .regularExpression) == nil { return bad("currency must be a 3 letter code like USD.") }
            if cur == nil, price.contains("$") { cur = "USD" }
            s.price = PriceEntry(app: app, plan: plan, price: price, note: note, currency: cur, code: str("code", max: 50))
        case .outreachItem:
            guard let pt = str("platform")?.lowercased(), let platform = OutreachPlatform(rawValue: pt) else { return bad("platform must be reddit or x.") }
            let url = str("url", "link", max: 500) ?? "", person = str("person", "who", max: 300) ?? ""
            guard !url.isEmpty || !person.isEmpty else { return bad("url or person is required.") }
            if !url.isEmpty, webURL(url) == nil { return bad("url must be a full http or https link.") }
            let mode = (str("action", "mode")?.lowercased()).flatMap(OutreachMode.init(rawValue:)) ?? .thread
            if str("action", "mode") != nil, (str("action", "mode")?.lowercased()).flatMap(OutreachMode.init(rawValue:)) == nil { return bad("action must be thread or dm.") }
            var item = OutreachItem(platform: platform, who: person.isEmpty ? url : person, link: url, foundAt: now, problem: str("problem", max: 1000) ?? "", mode: mode, draft: str("draft", max: 4001) ?? "", status: .todo, notes: note, app: str("app", max: 100) ?? "")
            if item.draft.count > 4000 { return bad("draft is longer than 4000 characters.") }
            if d.outreachIsSkipped(item) { return bad("this is a competitor on the skip list, so it was not queued.") }
            if !url.isEmpty, d.outreach.contains(where: { PostizImporter.sameLink($0.link, url) }) { info.duplicateOf = "already tracked"; item.link = url }
            s.outreach = item
        case .comment:
            guard let pt = str("platform"), let ch = Channel.from(pt) else { return bad("platform must be one of: x, instagram, linkedin, youtube, tiktok.") }
            guard let acctRef = str("account"), let acct = d.resolveAccount(acctRef, channel: ch) else { return bad("account not found on \(ch.title). Known: " + d.accounts.filter { $0.channel == ch }.map(\.handle).joined(separator: ", ") + ".") }
            guard let text = str("text", max: 2001), text.count <= 2000 else { return bad("text is required (up to 2000 characters).") }
            let url = str("url", "link", max: 500) ?? ""
            let postLink = str("postLink", max: 500) ?? ""
            if !url.isEmpty, webURL(url) == nil { return bad("url must be a full http or https link.") }
            if !postLink.isEmpty, webURL(postLink) == nil { return bad("postLink must be a full http or https link.") }
            let id = MarketingData.commentID(link: url)
            let idea = d.log.first { !postLink.isEmpty && PostizImporter.sameLink($0.link, postLink) }?.ideaID
            s.comment = EngagementComment(id: id, channel: ch, accountID: acct.id, author: str("author", max: 200) ?? "", text: text, link: url, postLink: postLink, date: now, ideaID: idea, source: .manual)
            s.targetID = id; info.commentId = id
            if d.comments.contains(where: { $0.id == id }) { info.duplicateOf = id }
        case .scheduleSuggestion:
            guard let id = str("ideaId", "idea")?.uppercased(), let idea = d.idea(id) else { return bad("idea not found.") }
            guard let ch = Channel.from(str("channel")) else { return bad("channel must be one of: x, instagram, linkedin, youtube, tiktok.") }
            guard let acct = d.resolveAccount(str("account") ?? "", channel: ch) else { return bad("account not found on \(ch.title). Known: " + d.accounts.filter { $0.channel == ch }.map(\.handle).joined(separator: ", ") + ".") }
            guard let when = parseDate(str("datetime", "date")) else { return bad("datetime must be ISO 8601, like 2026-11-03T15:00:00-05:00.") }
            guard let kind = formatKind(str("version") ?? "original", channel: ch) else { return bad("version must be original, mirrored, newHook or text.") }
            let item = ScheduledItem(date: when, channel: ch, accountID: acct.id, ideaID: id, kind: kind, note: note.isEmpty ? "Suggested by agent" : note)
            var checks = TruthChecker.check(idea: idea, version: idea.version(kind), data: d).map { "\($0.severity.rawValue): \($0.message)" }
            let pendingItems = waiting.compactMap(\.schedule)
            for c in Spacing.conflicts(for: item, among: d.schedule.filter { $0.status == .scheduled } + pendingItems, rules: d.spacing, accounts: d.accounts) { checks.append("warn: " + c.message) }
            if idea.version(kind) == nil, kind != .video, kind != .text { checks.append("warn: \(idea.id) has no \(kind.title.lowercased()) yet.") }
            if checks.contains(where: { $0.hasPrefix("block:") }) { return bad("blocked by the content check.", checks) }
            s.schedule = item; s.targetID = id; s.checks = checks; info.checks = checks
        case .postRecord:
            guard let acct = d.resolveAccount(str("account") ?? "") else { return bad("account not found. Known: " + d.accounts.map(\.handle).joined(separator: ", ") + ".") }
            guard let link = str("link", "url", max: 500), webURL(link) != nil else { return bad("link is required and must be a full http or https link.") }
            let at = parseDate(str("postedAt")) ?? now
            guard at <= now.addingTimeInterval(86400) else { return bad("postedAt is in the future.") }
            var idea: String?
            if let id = str("ideaId", "idea")?.uppercased() { guard d.idea(id) != nil else { return bad("idea not found.") }; idea = id }
            var kind: FormatKind?
            if let v = str("version") { guard let k = formatKind(v, channel: acct.channel) else { return bad("version must be original, mirrored, newHook or text.") }; kind = k }
            else if acct.channel == .x || acct.channel == .linkedin { kind = .text }
            if let e = d.log.first(where: { PostizImporter.sameLink($0.link, link) }) { info.duplicateOf = e.id }
            s.post = PostLogEntry(date: at, channel: acct.channel, accountID: acct.id, ideaID: idea, kind: kind, link: link, postedBy: "Agent (approved)", source: .manual, caption: str("text", max: 500) ?? "")
        }
        s.checks = s.checks ?? info.checks
        info.id = s.id
        return .success(IntakeItem(suggestion: info.duplicateOf != nil ? nil : s, info: info))
    }

    // MARK: Helpers

    static func formatKind(_ raw: String, channel: Channel?) -> FormatKind? {
        switch raw.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "") {
        case "original": return channel == .x || channel == .linkedin ? .text : .video
        case "mirrored", "mirror": return .mirrored
        case "newhook": return .newHook
        case "text": return .text
        case "video": return .video
        case "image": return .image
        case "carousel": return .carousel
        default: return nil }
    }
    static func parseDate(_ s: String?) -> Date? { PostizImporter.parseDate(s) }
    /// Same content gives the same fingerprint, so a retrying agent cannot fill the queue.
    static func fingerprint(_ o: [String: Any]) -> String {
        var x = o; x["note"] = nil; x["reason"] = nil
        let d = (try? JSONSerialization.data(withJSONObject: x, options: [.sortedKeys])) ?? Data()
        var h: UInt64 = 14695981039346656037
        for b in d { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(h, radix: 16)
    }
}
