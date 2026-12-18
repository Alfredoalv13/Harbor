import Foundation

/// The contract between the Mac app (writer) and the companion app (reader). Foundation only, so both can use it.
/// Rules: the Mac is the only writer of snapshots; nothing here may contain keys, source code, file paths,
/// customer data or full transcripts. Bump `SnapshotSchema.version` for any change a reader must know about.
public enum SnapshotSchema {
    public static let version = 1
    /// Oldest reader that still understands this data. Readers below it should ask the user to update.
    public static let minReader = 1
}

public struct QuestionSnapshot: Codable, Equatable, Sendable {
    public var id: String          // session id + timestamp, stable across scans
    public var text: String?       // nil when the user turned off "include question text"
    public var title: String       // conversation title
    public var branch: String?
    public var askedAt: String     // ISO 8601
    public init(id: String, text: String?, title: String, branch: String?, askedAt: String) {
        self.id = id; self.text = text; self.title = title; self.branch = branch; self.askedAt = askedAt }
}

public struct ConversationSnapshot: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var state: String       // waiting | tasks | idle
    public var messageCount: Int
    public var updatedAt: String
    public init(id: String, title: String, state: String, messageCount: Int, updatedAt: String) {
        self.id = id; self.title = title; self.state = state; self.messageCount = messageCount; self.updatedAt = updatedAt }
}

public struct PlanShareSnapshot: Codable, Equatable, Sendable {
    public var name: String; public var mrr: Double
    public init(name: String, mrr: Double) { self.name = name; self.mrr = mrr }
}
public struct SourceShareSnapshot: Codable, Equatable, Sendable {
    public var name: String; public var share: Double
    public init(name: String, share: Double) { self.name = name; self.share = share }
}

public struct RevenueSnapshot: Codable, Equatable, Sendable {
    public var currency: String
    public var mrr: Double
    public var subscribers: Int
    public var newCustomers30d: Int
    public var churned30d: Int
    public var refunds30d: Double
    public var plans: [PlanShareSnapshot]
    public var weeklyRevenue: [Double]     // 12 values, oldest first
    public init(currency: String, mrr: Double, subscribers: Int, newCustomers30d: Int, churned30d: Int, refunds30d: Double, plans: [PlanShareSnapshot], weeklyRevenue: [Double]) {
        self.currency = currency; self.mrr = mrr; self.subscribers = subscribers; self.newCustomers30d = newCustomers30d
        self.churned30d = churned30d; self.refunds30d = refunds30d; self.plans = plans; self.weeklyRevenue = weeklyRevenue }
}

public struct TrafficSnapshot: Codable, Equatable, Sendable {
    public var visitors30d: Int
    public var visitorsPerDay: Double
    public var weeklyVisitorsPerDay: [Double]   // 12 values, oldest first
    public var sources: [SourceShareSnapshot]
    public var bounceRate: Double?
    public var avgVisitSeconds: Double?
    public init(visitors30d: Int, visitorsPerDay: Double, weeklyVisitorsPerDay: [Double], sources: [SourceShareSnapshot], bounceRate: Double?, avgVisitSeconds: Double?) {
        self.visitors30d = visitors30d; self.visitorsPerDay = visitorsPerDay; self.weeklyVisitorsPerDay = weeklyVisitorsPerDay
        self.sources = sources; self.bounceRate = bounceRate; self.avgVisitSeconds = avgVisitSeconds }
}

/// One project as the companion sees it. `nil` for prs, revenue and traffic means "not connected", never zero.
public struct ProjectSnapshot: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var kind: String            // mac | web | ios | other
    public var stage: String           // idea | building | shipped | maintained | paused
    public var gist: String
    public var last: String
    public var now: String
    public var next: String
    public var claudeQuestions: Int
    public var tasks: Int
    public var prs: Int?
    public var ci: String              // ok | fail | none | unknown
    public var dirty: Bool
    public var staleDays: Int
    public var commits30d: Int
    public var sessions30d: Int
    public var merged30d: Int
    public var attention: Int          // same score as the Mac sidebar
    public var questions: [QuestionSnapshot]
    public var conversations: [ConversationSnapshot]
    public var revenue: RevenueSnapshot?
    public var traffic: TrafficSnapshot?
    // Added after v1 shipped; all optional so older snapshots still decode.
    public var weeklyConvos: [Int]?       // 12 weeks, oldest first
    public var weeklyCommits: [Int]?
    public var hasRepo: Bool?
    public var lastActivityAt: String?    // ISO 8601
    public var icon: Data?                // small PNG the user imported on the Mac
    public init(id: String, name: String, kind: String, stage: String, gist: String, last: String, now: String, next: String,
                claudeQuestions: Int, tasks: Int, prs: Int?, ci: String, dirty: Bool, staleDays: Int, commits30d: Int, sessions30d: Int,
                merged30d: Int, attention: Int, questions: [QuestionSnapshot], conversations: [ConversationSnapshot],
                revenue: RevenueSnapshot?, traffic: TrafficSnapshot?, weeklyConvos: [Int]? = nil, weeklyCommits: [Int]? = nil, hasRepo: Bool? = nil, lastActivityAt: String? = nil, icon: Data? = nil) {
        self.id = id; self.name = name; self.kind = kind; self.stage = stage; self.gist = gist; self.last = last; self.now = now; self.next = next
        self.claudeQuestions = claudeQuestions; self.tasks = tasks; self.prs = prs; self.ci = ci; self.dirty = dirty; self.staleDays = staleDays
        self.commits30d = commits30d; self.sessions30d = sessions30d; self.merged30d = merged30d; self.attention = attention
        self.questions = questions; self.conversations = conversations; self.revenue = revenue; self.traffic = traffic
        self.weeklyConvos = weeklyConvos; self.weeklyCommits = weeklyCommits; self.hasRepo = hasRepo; self.lastActivityAt = lastActivityAt; self.icon = icon }
}

public struct NodeSnapshot: Codable, Equatable, Sendable {
    public var id: String; public var projectId: String; public var kind: String; public var text: String; public var status: String
    // Added with companion editing; optional so older snapshots still decode.
    public var detail: String?; public var area: String?; public var tag: String?
    public init(id: String, projectId: String, kind: String, text: String, status: String, detail: String? = nil, area: String? = nil, tag: String? = nil) {
        self.id = id; self.projectId = projectId; self.kind = kind; self.text = text; self.status = status; self.detail = detail; self.area = area; self.tag = tag }
}

/// One change the companion made to a task or note. The companion queues these and writes them to its own record; the Mac applies each id once.
public struct NodeEdit: Codable, Equatable, Sendable, Identifiable {
    public enum Op: String, Codable, Sendable { case add, update, delete }
    public var id: String              // unique per edit, so applying twice is harmless
    public var op: Op
    public var nodeId: String          // for `add`, the id the new node must get
    public var projectId: String?      // add only
    public var kind: String?
    public var text: String?
    public var status: String?
    public var detail: String?
    public var area: String?           // add: where it lives; update: "marketing" or "product" moves it
    public var tag: String?            // add only
    public var at: Date
    public init(id: String = UUID().uuidString, op: Op, nodeId: String, projectId: String? = nil, kind: String? = nil, text: String? = nil,
                status: String? = nil, detail: String? = nil, area: String? = nil, tag: String? = nil, at: Date = Date()) {
        self.id = id; self.op = op; self.nodeId = nodeId; self.projectId = projectId; self.kind = kind; self.text = text
        self.status = status; self.detail = detail; self.area = area; self.tag = tag; self.at = at }
}

/// What a companion device stores in its `edits.<device>` record: every edit the Mac has not yet confirmed.
public struct EditBatch: Codable, Equatable, Sendable {
    public var device: String
    public var edits: [NodeEdit]
    /// The app order this device last set, with the time it was set (`OrderStamp`). Not an `NodeEdit`, so a Mac that predates it still reads the task edits.
    public var order: [String]?
    public var orderStamp: Int?
    public init(device: String, edits: [NodeEdit], order: [String]? = nil, orderStamp: Int? = nil) {
        self.device = device; self.edits = edits; self.order = order; self.orderStamp = orderStamp }
    public static func recordName(_ device: String) -> String { "edits." + device }
    public static let prefix = "edits."
}

/// Stamps the shared app order. Milliseconds since 1970 as an Int, so equal times are rare and JSON keeps them exact (dates would lose the fraction).
public enum OrderStamp {
    /// Now, but never at or before `after`, so a reorder always beats the order it was made from even if this clock runs behind.
    public static func next(after: Int = 0) -> Int { max(Int(Date().timeIntervalSince1970 * 1000), after + 1) }
}

/// Everything that is about the portfolio as a whole. Powers widgets and the Today list without opening each project.
public struct PortfolioSnapshot: Codable, Equatable, Sendable {
    public var schema: Int
    public var minReader: Int
    public var generatedAt: Date
    public var scannedAt: Date?
    public var macName: String
    public var appVersion: String
    public var attentionOrder: [String]    // project ids, most attention first, hidden and removed excluded
    public var urgentCount: Int            // questions plus failing CI
    public var hidden: [String]
    public var removed: [String]
    public var nodes: [NodeSnapshot]       // the user's own tasks and notes
    public var appliedEdits: [String]?     // companion edit ids the Mac has applied; the companion drops them from its queue
    public var manualOrder: [String]?      // the shared app order (project ids, hidden and removed excluded); nil from an older Mac
    public var manualOrderStamp: Int?      // when that order was last set, on any device; 0 = never set by hand
    public init(schema: Int = SnapshotSchema.version, minReader: Int = SnapshotSchema.minReader, generatedAt: Date, scannedAt: Date?, macName: String, appVersion: String,
                attentionOrder: [String], urgentCount: Int, hidden: [String], removed: [String], nodes: [NodeSnapshot], appliedEdits: [String]? = nil,
                manualOrder: [String]? = nil, manualOrderStamp: Int? = nil) {
        self.schema = schema; self.minReader = minReader; self.generatedAt = generatedAt; self.scannedAt = scannedAt; self.macName = macName
        self.appVersion = appVersion; self.attentionOrder = attentionOrder; self.urgentCount = urgentCount; self.hidden = hidden
        self.removed = removed; self.nodes = nodes; self.appliedEdits = appliedEdits
        self.manualOrder = manualOrder; self.manualOrderStamp = manualOrderStamp }
}

/// A transport-neutral record. `name` is unique within `type`.
public struct SnapshotRecord: Equatable, Sendable {
    public enum Kind: String, Sendable { case project = "Project", portfolio = "Portfolio" }
    public var kind: Kind
    public var name: String
    public var schema: Int
    public var hash: String
    public var updatedAt: Date
    public var payload: Data
    public init(kind: Kind, name: String, schema: Int, hash: String, updatedAt: Date, payload: Data) {
        self.kind = kind; self.name = name; self.schema = schema; self.hash = hash; self.updatedAt = updatedAt; self.payload = payload }
    public static let portfolioName = "portfolio"
    public static func projectName(_ id: String) -> String { "project." + id }
}

public enum SnapshotCoding {
    public static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    public static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
