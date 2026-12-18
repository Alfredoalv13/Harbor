import Foundation

/// Value types for the Marketing hub. Foundation only, so everything here is testable without the app.
/// Nothing in this module can post, reply or send anything to a social network: the hub records and plans, a person publishes.

// MARK: Channels and accounts

public enum Channel: String, Codable, CaseIterable, Sendable, Identifiable {
    case x, instagram, linkedin, youtube, tiktok
    public var id: String { rawValue }
    public var title: String { switch self { case .x: "X"; case .instagram: "Instagram"; case .linkedin: "LinkedIn"; case .youtube: "YouTube Shorts"; case .tiktok: "TikTok" } }
    public var symbol: String { switch self { case .x: "xmark"; case .instagram: "camera"; case .linkedin: "briefcase"; case .youtube: "play.rectangle"; case .tiktok: "music.note" } }
    /// Words in a platform name from Postiz or a file that mean this channel.
    public static func from(_ s: String?) -> Channel? {
        let t = (s ?? "").lowercased()
        if t.hasPrefix("insta") { return .instagram }
        if t.hasPrefix("linked") { return .linkedin }
        if t == "x" || t.hasPrefix("twit") { return .x }
        if t.hasPrefix("you") { return .youtube }
        if t.hasPrefix("tik") { return .tiktok }
        return nil
    }
}

public struct Account: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var channel: Channel; public var handle: String; public var label: String
    public init(id: String, channel: Channel, handle: String, label: String) { self.id = id; self.channel = channel; self.handle = handle; self.label = label }
    public static let defaults: [Account] = [
        Account(id: "x-acmestudio", channel: .x, handle: "@acmestudio", label: "X @acmestudio"),
        Account(id: "x-sprout", channel: .x, handle: "Sprout", label: "X Sprout"),
        Account(id: "x-founder", channel: .x, handle: "@founder", label: "X @founder"),
        Account(id: "instagram-sprout", channel: .instagram, handle: "sprout", label: "Instagram sprout"),
        Account(id: "linkedin-founder", channel: .linkedin, handle: "Sam Founder", label: "LinkedIn Sam Founder"),
        Account(id: "youtube-shorts", channel: .youtube, handle: "YouTube Shorts", label: "YouTube Shorts"),
        Account(id: "tiktok", channel: .tiktok, handle: "TikTok", label: "TikTok"),
    ]
}

/// An app the content is about. `prefix` is the id prefix of its ideas (SP for Sprout).
public struct AppInfo: Codable, Identifiable, Hashable, Sendable {
    public var id: String { prefix }
    public var prefix: String; public var name: String
    public init(prefix: String, name: String) { self.prefix = prefix; self.name = name }
}

// MARK: Ideas

public enum IdeaCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case tip, howto, comparison, myth, ai, promo
    public var id: String { rawValue }
    public var title: String { switch self { case .tip: "Tips"; case .howto: "How-tos"; case .comparison: "Comparisons"; case .myth: "Myths"; case .ai: "AI"; case .promo: "Promotional" } }
    public static func from(_ s: String?) -> IdeaCategory? {
        let t = (s ?? "").lowercased().filter { $0.isLetter }
        if t.hasPrefix("tip") { return .tip }
        if t.hasPrefix("howto") || t.hasPrefix("how") || t.hasPrefix("tutorial") { return .howto }
        if t.hasPrefix("compar") || t.hasPrefix("vs") { return .comparison }
        if t.hasPrefix("myth") { return .myth }
        if t == "ai" || t.hasPrefix("ai") && t.count <= 4 { return .ai }
        if t.hasPrefix("promo") || t.hasPrefix("launch") || t.hasPrefix("offer") { return .promo }
        return nil
    }
}

public enum Language: String, Codable, CaseIterable, Sendable, Identifiable {
    case en, es
    public var id: String { rawValue }
    public var title: String { self == .en ? "English" : "Spanish" }
    public static func from(_ s: String?) -> Language? {
        let t = (s ?? "").lowercased()
        if t.hasPrefix("en") { return .en }
        if t.hasPrefix("es") || t.hasPrefix("sp") { return .es }
        return nil
    }
}

public enum IdeaStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case idea, ready, recorded, edited, posted, reposting
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public static func from(_ s: String?) -> IdeaStatus? { IdeaStatus(rawValue: (s ?? "").lowercased().trimmingCharacters(in: .whitespaces)) }
}

public enum FormatKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case video, mirrored, newHook, image, carousel, text
    public var id: String { rawValue }
    public var title: String { switch self { case .video: "Video"; case .mirrored: "Mirrored video"; case .newHook: "New-hook video"; case .image: "Single image"; case .carousel: "Carousel"; case .text: "Text post" } }
    public var isVideo: Bool { self == .video || self == .mirrored || self == .newHook }
}

public enum VersionState: String, Codable, CaseIterable, Sendable { case planned, made, posted }

public struct IdeaVersion: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var kind: FormatKind; public var state: VersionState
    public var hook: String?        // the replacement hook of a new-hook video
    public var text: String?        // the body of a text post
    public var file: String?        // path or link to the finished asset
    public init(id: String = UUID().uuidString, kind: FormatKind, state: VersionState = .planned, hook: String? = nil, text: String? = nil, file: String? = nil) {
        self.id = id; self.kind = kind; self.state = state; self.hook = hook; self.text = text; self.file = file }
}

public struct Take: Codable, Hashable, Sendable {
    public var n: Int; public var file: String; public var at: Date
    public init(n: Int, file: String, at: Date) { self.n = n; self.file = file; self.at = at }
}

public struct Idea: Codable, Identifiable, Hashable, Sendable {
    public var id: String            // SP-001
    public var app: String           // app name, e.g. Sprout
    public var category: IdeaCategory; public var language: Language
    public var hook: String; public var brief: String; public var proof: String
    public var status: IdeaStatus
    public var verify: Bool          // a claim needs checking
    public var hold: Bool            // do not post
    public var note: String
    public var versions: [IdeaVersion]; public var takes: [Take]
    public var queueRank: Int?       // position in the recording queue; nil = after the ranked ones
    public var createdAt: Date; public var updatedAt: Date
    public init(id: String, app: String, category: IdeaCategory = .tip, language: Language = .en, hook: String = "", brief: String = "", proof: String = "",
                status: IdeaStatus = .idea, verify: Bool = false, hold: Bool = false, note: String = "", versions: [IdeaVersion] = [], takes: [Take] = [],
                queueRank: Int? = nil, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.app = app; self.category = category; self.language = language; self.hook = hook; self.brief = brief; self.proof = proof
        self.status = status; self.verify = verify; self.hold = hold; self.note = note; self.versions = versions; self.takes = takes
        self.queueRank = queueRank; self.createdAt = createdAt; self.updatedAt = updatedAt }
    public func version(_ k: FormatKind) -> IdeaVersion? { versions.first { $0.kind == k } }
}

// MARK: Calendar and posting log

public enum ScheduleStatus: String, Codable, CaseIterable, Sendable { case scheduled, posted, skipped }

public struct ScheduledItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var date: Date; public var channel: Channel; public var accountID: String
    public var ideaID: String; public var kind: FormatKind
    public var status: ScheduleStatus
    public var repost: Int           // 0 = the original (R0), 1...5 = reposts
    public var logID: String?        // the log row once it is posted
    public var note: String
    public init(id: String = UUID().uuidString, date: Date, channel: Channel, accountID: String, ideaID: String, kind: FormatKind,
                status: ScheduleStatus = .scheduled, repost: Int = 0, logID: String? = nil, note: String = "") {
        self.id = id; self.date = date; self.channel = channel; self.accountID = accountID; self.ideaID = ideaID; self.kind = kind
        self.status = status; self.repost = repost; self.logID = logID; self.note = note }
}

/// A set of numbers for one post at one moment. Everything optional: X numbers come by hand, Postiz fills only some.
public struct Metrics: Codable, Hashable, Sendable {
    public var views: Int?, likes: Int?, replies: Int?, reposts: Int?, saves: Int?, profileVisits: Int?, linkClicks: Int?, follows: Int?
    public var at: Date?
    public init(views: Int? = nil, likes: Int? = nil, replies: Int? = nil, reposts: Int? = nil, saves: Int? = nil,
                profileVisits: Int? = nil, linkClicks: Int? = nil, follows: Int? = nil, at: Date? = nil) {
        self.views = views; self.likes = likes; self.replies = replies; self.reposts = reposts; self.saves = saves
        self.profileVisits = profileVisits; self.linkClicks = linkClicks; self.follows = follows; self.at = at }
    public var isEmpty: Bool { [views, likes, replies, reposts, saves, profileVisits, linkClicks, follows].allSatisfy { $0 == nil } }
    /// Fields in `other` that are set replace these; the rest stay.
    public mutating func merge(_ other: Metrics) {
        if let v = other.views { views = v }; if let v = other.likes { likes = v }; if let v = other.replies { replies = v }
        if let v = other.reposts { reposts = v }; if let v = other.saves { saves = v }; if let v = other.profileVisits { profileVisits = v }
        if let v = other.linkClicks { linkClicks = v }; if let v = other.follows { follows = v }
        if let a = other.at { at = a }
    }
    public var engagement: Int { (likes ?? 0) + (replies ?? 0) + (reposts ?? 0) + (saves ?? 0) }
}

/// The three checkpoints metrics are compared at, so a young post is never set against an old one.
public enum MetricWindow: String, Codable, CaseIterable, Sendable, Identifiable {
    case h24, d7, d30
    public var id: String { rawValue }
    public var hours: Double { switch self { case .h24: 24; case .d7: 168; case .d30: 720 } }
    public var title: String { switch self { case .h24: "24 hours"; case .d7: "7 days"; case .d30: "30 days" } }
    public var short: String { switch self { case .h24: "24h"; case .d7: "7d"; case .d30: "30d" } }
}

public enum LogSource: String, Codable, Sendable { case manual, postiz }

public struct PostLogEntry: Codable, Identifiable, Hashable, Sendable {
    public static let latestKey = "latest"
    public var id: String; public var date: Date; public var channel: Channel; public var accountID: String
    public var ideaID: String?; public var kind: FormatKind?
    public var link: String; public var postedBy: String
    public var scheduledID: String?
    public var source: LogSource
    public var caption: String
    public var metrics: [String: Metrics]   // keys: MetricWindow raw values and "latest"
    public init(id: String = UUID().uuidString, date: Date, channel: Channel, accountID: String, ideaID: String? = nil, kind: FormatKind? = nil,
                link: String = "", postedBy: String = "Me", scheduledID: String? = nil, source: LogSource = .manual, caption: String = "", metrics: [String: Metrics] = [:]) {
        self.id = id; self.date = date; self.channel = channel; self.accountID = accountID; self.ideaID = ideaID; self.kind = kind
        self.link = link; self.postedBy = postedBy; self.scheduledID = scheduledID; self.source = source; self.caption = caption; self.metrics = metrics }
    public func metrics(_ w: MetricWindow) -> Metrics? { metrics[w.rawValue] }
    public var latest: Metrics? { metrics[Self.latestKey] }
    /// Windows that have come due by `now` and have no numbers yet.
    public func dueWindows(now: Date) -> [MetricWindow] {
        let age = now.timeIntervalSince(date) / 3600
        return MetricWindow.allCases.filter { age >= $0.hours && (metrics[$0.rawValue]?.isEmpty ?? true) }
    }
}

// MARK: Engagement and outreach

public enum CommentStatus: String, Codable, CaseIterable, Sendable { case new, replied, skipped }

public struct EngagementComment: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var channel: Channel; public var accountID: String
    public var author: String; public var text: String; public var link: String; public var postLink: String
    public var date: Date; public var ideaID: String?
    public var draft: String                 // the drafted reply; the hub never sends it
    public var status: CommentStatus; public var handledAt: Date?
    public var source: LogSource
    public init(id: String = UUID().uuidString, channel: Channel, accountID: String, author: String, text: String, link: String = "", postLink: String = "",
                date: Date = Date(), ideaID: String? = nil, draft: String = "", status: CommentStatus = .new, handledAt: Date? = nil, source: LogSource = .manual) {
        self.id = id; self.channel = channel; self.accountID = accountID; self.author = author; self.text = text; self.link = link; self.postLink = postLink
        self.date = date; self.ideaID = ideaID; self.draft = draft; self.status = status; self.handledAt = handledAt; self.source = source }
}

public enum OutreachPlatform: String, Codable, CaseIterable, Sendable { case reddit, x
    public var title: String { self == .reddit ? "Reddit" : "X" } }
public enum OutreachMode: String, Codable, CaseIterable, Sendable { case thread, dm
    public var title: String { self == .thread ? "Reply in thread" : "DM" } }
public enum OutreachStatus: String, Codable, CaseIterable, Sendable { case todo, sent, replied, converted
    public var title: String { switch self { case .todo: "To do"; case .sent: "Sent"; case .replied: "Replied"; case .converted: "Converted" } } }

public struct OutreachItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var platform: OutreachPlatform
    public var who: String                  // thread title or person handle
    public var link: String; public var foundAt: Date; public var problem: String
    public var mode: OutreachMode; public var draft: String; public var status: OutreachStatus; public var notes: String
    public var app: String
    public init(id: String = UUID().uuidString, platform: OutreachPlatform = .reddit, who: String, link: String = "", foundAt: Date = Date(), problem: String = "",
                mode: OutreachMode = .thread, draft: String = "", status: OutreachStatus = .todo, notes: String = "", app: String = "") {
        self.id = id; self.platform = platform; self.who = who; self.link = link; self.foundAt = foundAt; self.problem = problem
        self.mode = mode; self.draft = draft; self.status = status; self.notes = notes; self.app = app }
}

/// A competitor account that is never contacted.
public struct SkipEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var handle: String; public var note: String
    public init(id: String = UUID().uuidString, handle: String, note: String = "") { self.id = id; self.handle = handle; self.note = note }
}

// MARK: Funnel

public struct FunnelWeek: Codable, Identifiable, Hashable, Sendable {
    public var id: String { Self.key(weekStart, app) }
    public var weekStart: Date; public var app: String
    public var visits: Int; public var trialsStarted: Int; public var trialsActivated: Int
    public var foundingSold: Int        // Early-access seats sold as of this week's end (cumulative)
    public var paid: Int; public var revenue: Double
    public init(weekStart: Date, app: String, visits: Int = 0, trialsStarted: Int = 0, trialsActivated: Int = 0, foundingSold: Int = 0, paid: Int = 0, revenue: Double = 0) {
        self.weekStart = weekStart; self.app = app; self.visits = visits; self.trialsStarted = trialsStarted; self.trialsActivated = trialsActivated
        self.foundingSold = foundingSold; self.paid = paid; self.revenue = revenue }
    public static func key(_ d: Date, _ app: String) -> String { "\(Int(d.timeIntervalSince1970))|\(app)" }
}

public enum ConversionKind: String, Codable, CaseIterable, Sendable { case trial, activated, paid, founding
    public var title: String { switch self { case .trial: "Trial started"; case .activated: "Trial activated"; case .paid: "Paid"; case .founding: "Early access seat" } } }

/// One conversion, linked to the post or thread that brought it in when known.
public struct Conversion: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var date: Date; public var app: String; public var kind: ConversionKind
    public var amount: Double; public var logID: String?; public var outreachID: String?; public var note: String
    public init(id: String = UUID().uuidString, date: Date = Date(), app: String, kind: ConversionKind, amount: Double = 0, logID: String? = nil, outreachID: String? = nil, note: String = "") {
        self.id = id; self.date = date; self.app = app; self.kind = kind; self.amount = amount; self.logID = logID; self.outreachID = outreachID; self.note = note }
}

public struct FollowerPoint: Codable, Identifiable, Hashable, Sendable {
    public var id: String { "\(accountID)|\(Int(weekStart.timeIntervalSince1970))" }
    public var accountID: String; public var weekStart: Date; public var count: Int
    public init(accountID: String, weekStart: Date, count: Int) { self.accountID = accountID; self.weekStart = weekStart; self.count = count }
}

// MARK: Product truth

public enum ClaimKind: String, Codable, CaseIterable, Sendable { case approved, banned }
public struct Claim: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var app: String; public var kind: ClaimKind; public var text: String; public var note: String
    public init(id: String = UUID().uuidString, app: String, kind: ClaimKind, text: String, note: String = "") { self.id = id; self.app = app; self.kind = kind; self.text = text; self.note = note }
}
public struct PriceEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var app: String; public var plan: String; public var price: String; public var note: String
    public var currency: String?, code: String?     // ISO currency, and a promo code if the price needs one
    public init(id: String = UUID().uuidString, app: String, plan: String, price: String, note: String = "", currency: String? = nil, code: String? = nil) {
        self.id = id; self.app = app; self.plan = plan; self.price = price; self.note = note; self.currency = currency; self.code = code }
}

// MARK: Agent suggestions (never applied without approval)

public enum SuggestionKind: String, Codable, CaseIterable, Sendable {
    case metricUpdate, draftReply, ideaUpsert, ideaFlag, truthClaim, truthPrice, outreachItem, comment, scheduleSuggestion, postRecord
}
public enum SuggestionStatus: String, Codable, Sendable { case pending, approved, rejected, undone, failed }

/// What an approved suggestion changed, so it can be undone.
public struct UndoInfo: Codable, Hashable, Sendable {
    public var created: [String: [String]] = [:]       // collection -> ids to remove again
    public var ideas: [Idea] = []                      // ideas as they were before
    public var drafts: [String: String] = [:]          // comment id -> draft before
    public var metrics: [MetricRestore] = []
    public var schedules: [ScheduledItem] = []         // calendar items as they were before
    public init() {}
}
public struct MetricRestore: Codable, Hashable, Sendable {
    public var logID: String, window: String; public var previous: Metrics?
    public init(logID: String, window: String, previous: Metrics?) { self.logID = logID; self.window = window; self.previous = previous }
}

/// Something an agent sent in. It waits here until the owner approves it. Only the fields for its `kind` are filled.
public struct Suggestion: Codable, Identifiable, Hashable, Sendable {
    public var id: String; public var kind: SuggestionKind; public var receivedAt: Date
    public var targetID: String            // a post log id, a comment id or an idea id
    public var window: String?             // MetricWindow raw value or "latest"
    public var metrics: Metrics?; public var draft: String?; public var note: String
    // Added with the agent write access; all optional so older files still open.
    public var state: SuggestionStatus?
    public var decidedAt: Date?; public var result: String?
    public var fingerprint: String?
    public var checks: [String]?           // "block: …" / "warn: …" found when it arrived
    public var ideas: [Idea]?; public var flag: String?; public var flagSet: Bool?
    public var claim: Claim?; public var price: PriceEntry?; public var outreach: OutreachItem?; public var comment: EngagementComment?
    public var schedule: ScheduledItem?; public var post: PostLogEntry?
    public var undo: UndoInfo?
    public var status: SuggestionStatus { get { state ?? .pending } set { state = newValue } }
    public init(id: String = UUID().uuidString, kind: SuggestionKind, receivedAt: Date = Date(), targetID: String = "", window: String? = nil, metrics: Metrics? = nil, draft: String? = nil, note: String = "") {
        self.id = id; self.kind = kind; self.receivedAt = receivedAt; self.targetID = targetID; self.window = window; self.metrics = metrics; self.draft = draft; self.note = note }
}

// MARK: Settings

public struct SpacingRules: Codable, Hashable, Sendable {
    /// Posts on two different X accounts must be at least this many hours apart.
    public var xCrossAccountHours: Double
    public init(xCrossAccountHours: Double = 4) { self.xCrossAccountHours = xCrossAccountHours }
}

public struct RepostConfig: Codable, Hashable, Sendable {
    /// Months between R0 and R1, R1 and R2, and so on. Five gaps give R1...R5.
    public var gapMonths: [Int]
    /// Which version goes out at R1, R2, R3, then it starts over.
    public var variations: [FormatKind]
    public init(gapMonths: [Int] = [1, 2, 1, 2, 2], variations: [FormatKind] = [.mirrored, .newHook, .text]) { self.gapMonths = gapMonths; self.variations = variations }
}

// MARK: The whole data set

public struct MarketingData: Codable, Sendable {
    public var version = 1
    public var apps: [AppInfo] = [AppInfo(prefix: "SP", name: "Sprout")]
    public var accounts: [Account] = Account.defaults
    public var ideas: [Idea] = []
    public var schedule: [ScheduledItem] = []
    public var log: [PostLogEntry] = []
    public var comments: [EngagementComment] = []
    public var outreach: [OutreachItem] = []
    public var skipList: [SkipEntry] = []
    public var funnel: [FunnelWeek] = []
    public var conversions: [Conversion] = []
    public var followers: [FollowerPoint] = []
    public var claims: [Claim] = []
    public var prices: [PriceEntry] = []
    public var suggestions: [Suggestion] = []
    public var spacing = SpacingRules()
    public var repost = RepostConfig()
    public var lastPostizImport: Date?
    public init() {}

    enum CodingKeys: String, CodingKey { case version, apps, accounts, ideas, schedule, log, comments, outreach, skipList, funnel, conversions, followers, claims, prices, suggestions, spacing, repost, lastPostizImport }
    /// Every collection is optional on disk so an older or hand-edited file still opens.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        apps = try c.decodeIfPresent([AppInfo].self, forKey: .apps) ?? apps
        accounts = try c.decodeIfPresent([Account].self, forKey: .accounts) ?? accounts
        for a in Account.defaults where !accounts.contains(where: { $0.id == a.id }) { accounts.append(a) }   // accounts added in later versions
        ideas = try c.decodeIfPresent([Idea].self, forKey: .ideas) ?? []
        schedule = try c.decodeIfPresent([ScheduledItem].self, forKey: .schedule) ?? []
        log = try c.decodeIfPresent([PostLogEntry].self, forKey: .log) ?? []
        comments = try c.decodeIfPresent([EngagementComment].self, forKey: .comments) ?? []
        outreach = try c.decodeIfPresent([OutreachItem].self, forKey: .outreach) ?? []
        skipList = try c.decodeIfPresent([SkipEntry].self, forKey: .skipList) ?? []
        funnel = try c.decodeIfPresent([FunnelWeek].self, forKey: .funnel) ?? []
        conversions = try c.decodeIfPresent([Conversion].self, forKey: .conversions) ?? []
        followers = try c.decodeIfPresent([FollowerPoint].self, forKey: .followers) ?? []
        claims = try c.decodeIfPresent([Claim].self, forKey: .claims) ?? []
        prices = try c.decodeIfPresent([PriceEntry].self, forKey: .prices) ?? []
        suggestions = try c.decodeIfPresent([Suggestion].self, forKey: .suggestions) ?? []
        spacing = try c.decodeIfPresent(SpacingRules.self, forKey: .spacing) ?? SpacingRules()
        repost = try c.decodeIfPresent(RepostConfig.self, forKey: .repost) ?? RepostConfig()
        lastPostizImport = try c.decodeIfPresent(Date.self, forKey: .lastPostizImport)
    }

    public var pendingSuggestions: [Suggestion] { suggestions.filter { $0.status == .pending } }
    public func account(_ id: String) -> Account? { accounts.first { $0.id == id } }
    public func idea(_ id: String?) -> Idea? { id.flatMap { i in ideas.first { $0.id == i } } }
    public func accountLabel(_ id: String) -> String { account(id)?.label ?? id }
}

/// A link that is safe to open: exactly http or https, with a host. Links come from agents and from other people's comments, so nothing else (file:, javascript:, app schemes) is ever opened.
public func webURL(_ s: String) -> URL? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, t.count <= 2000, let u = URL(string: t), let sc = u.scheme?.lowercased(), sc == "http" || sc == "https", let h = u.host, !h.isEmpty else { return nil }
    return u
}

public enum MarketingCoding {
    public static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e }
    public static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
