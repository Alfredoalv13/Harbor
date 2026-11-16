import Foundation

/// Value types for the agent bridge (a shared folder an outside bot reads and writes). Foundation only, so it is testable without the app.
/// Folder layout under the root (~/Harbor Agent/): AGENTS.md, SUMMARY.md, portfolio.json, projects/<slug>-<id>.json, activity.log,
/// inbox/ (+ inbox/done/, inbox/rejected/, inbox/refresh), outbox/results.json
public enum AgentLimits {
    public static let maxFileBytes = 64 * 1024          // inbox file larger -> rejected "too large"
    public static let maxTextChars = 2000, maxDetailChars = 8000
    public static let maxFilesPerScan = 50
    public static let activityMaxLines = 500             // activity.log trimmed to newest N
    public static let resultsMax = 200                   // outbox/results.json keeps newest N
    public static let staleAfter: TimeInterval = 30 * 60 // scannedAt older than this (or nil) => stale
    public static let botName = "Grok Bot"
    public static let botMarker = "[by Grok Bot]"        // first line of `detail` on every bot-created or bot-edited node
}

// MARK: Export

public struct AgentExportInput: Sendable {
    public var projects: [ProjectSnapshot]
    public var portfolio: PortfolioSnapshot
    public var excludedProjectIDs: Set<String>
    public var botNodeIDs: Set<String>
    public var writeEnabled: Bool, approveFirst: Bool
    public var pendingCount: Int
    /// Revenue and traffic are only exported when the owner turns this on.
    public var shareFinancials: Bool
    public init(projects: [ProjectSnapshot], portfolio: PortfolioSnapshot, excludedProjectIDs: Set<String> = [], botNodeIDs: Set<String> = [],
                writeEnabled: Bool = false, approveFirst: Bool = true, pendingCount: Int = 0, shareFinancials: Bool = false) {
        self.projects = projects; self.portfolio = portfolio; self.excludedProjectIDs = excludedProjectIDs; self.botNodeIDs = botNodeIDs
        self.writeEnabled = writeEnabled; self.approveFirst = approveFirst; self.pendingCount = pendingCount; self.shareFinancials = shareFinancials }
}

/// portfolio.json = PortfolioSnapshot wrapped with extras. Nodes are filtered to shared projects.
public struct AgentPortfolioFile: Codable, Equatable, Sendable {
    public var stale: Bool
    public var generatedAt: Date; public var scannedAt: Date?
    public var writeEnabled: Bool; public var approveFirst: Bool; public var pendingCount: Int
    public var portfolio: PortfolioSnapshot
    public var projectFiles: [String]
    public init(stale: Bool, generatedAt: Date, scannedAt: Date?, writeEnabled: Bool, approveFirst: Bool, pendingCount: Int, portfolio: PortfolioSnapshot, projectFiles: [String]) {
        self.stale = stale; self.generatedAt = generatedAt; self.scannedAt = scannedAt; self.writeEnabled = writeEnabled
        self.approveFirst = approveFirst; self.pendingCount = pendingCount; self.portfolio = portfolio; self.projectFiles = projectFiles }
}

/// projects/<slug>-<id>.json. `icon` is nil'd.
public struct AgentProjectFile: Codable, Equatable, Sendable {
    public struct Node: Codable, Equatable, Sendable {
        public var id, kind, text, status: String
        public var detail, area, tag: String?
        public var createdByBot: Bool
        public init(id: String, kind: String, text: String, status: String, detail: String? = nil, area: String? = nil, tag: String? = nil, createdByBot: Bool = false) {
            self.id = id; self.kind = kind; self.text = text; self.status = status; self.detail = detail; self.area = area; self.tag = tag; self.createdByBot = createdByBot }
    }
    public var project: ProjectSnapshot; public var nodes: [Node]; public var generatedAt: Date
    public init(project: ProjectSnapshot, nodes: [Node], generatedAt: Date) { self.project = project; self.nodes = nodes; self.generatedAt = generatedAt }
}

public struct AgentWriteResult: Equatable, Sendable {
    public var written: [String]; public var unchanged: [String]; public var removed: [String]; public var at: Date
    public init(written: [String], unchanged: [String], removed: [String], at: Date) { self.written = written; self.unchanged = unchanged; self.removed = removed; self.at = at }
}

public struct AgentActivity: Equatable, Sendable {
    public var at: Date; public var text: String
    public init(at: Date, text: String) { self.at = at; self.text = text }
}

// MARK: Inbox

/// One bot file. Decoded leniently from JSON: {"id","op":"add|update|delete|refresh","project":"<id or exact name>","nodeId","kind":"task|note|idea","text","detail","status":"open|doing|done","area":"marketing|product","tag"}
public struct AgentInboxItem: Codable, Equatable, Sendable {
    public enum Op: String, Codable, Sendable { case add, update, delete, refresh }
    public var id: String; public var op: Op
    public var project: String?; public var nodeId: String?
    public var kind: String?, text: String?, detail: String?, status: String?, area: String?, tag: String?
    public init(id: String, op: Op, project: String? = nil, nodeId: String? = nil, kind: String? = nil, text: String? = nil,
                detail: String? = nil, status: String? = nil, area: String? = nil, tag: String? = nil) {
        self.id = id; self.op = op; self.project = project; self.nodeId = nodeId; self.kind = kind; self.text = text
        self.detail = detail; self.status = status; self.area = area; self.tag = tag }
}

public enum AgentStatus: String, Codable, Sendable { case applied, pending, rejected }

public struct AgentResult: Codable, Equatable, Sendable {
    public var id: String; public var status: AgentStatus; public var reason: String?; public var nodeId: String?; public var at: Date
    public init(id: String, status: AgentStatus, reason: String? = nil, nodeId: String? = nil, at: Date) {
        self.id = id; self.status = status; self.reason = reason; self.nodeId = nodeId; self.at = at }
}

public struct AgentPendingItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String                       // inbox item id
    public var item: AgentInboxItem             // original (project not yet resolved)
    public var edit: NodeEdit                   // resolved, ready to apply
    public var projectName: String; public var summary: String
    public var receivedAt: Date
    public init(id: String, item: AgentInboxItem, edit: NodeEdit, projectName: String, summary: String, receivedAt: Date) {
        self.id = id; self.item = item; self.edit = edit; self.projectName = projectName; self.summary = summary; self.receivedAt = receivedAt }
}

public struct AgentRejection: Error, Equatable, Sendable {
    public var reason: String
    public init(_ reason: String) { self.reason = reason }
    public init(reason: String) { self.reason = reason }
}

public struct AgentPolicy: Sendable {
    public var writeEnabled: Bool; public var approveFirst: Bool
    public init(writeEnabled: Bool, approveFirst: Bool) { self.writeEnabled = writeEnabled; self.approveFirst = approveFirst }
}

/// Knows nothing about AppModel. Inject lookups + applier.
public struct AgentInboxEnv: Sendable {
    public var projects: @Sendable () -> [(id: String, name: String)]   // shared (non-excluded, non-hidden, non-removed) projects only
    public var nodeExists: @Sendable (String) -> Bool                   // live node ids
    public var apply: @Sendable (NodeEdit) -> Bool                      // true only when the edit was really applied
    public var onRefresh: @Sendable () -> Void
    public var nodeProject: (@Sendable (String) -> String?)?            // project id owning a live node; nil closure skips the check
    public init(projects: @escaping @Sendable () -> [(id: String, name: String)], nodeExists: @escaping @Sendable (String) -> Bool,
                apply: @escaping @Sendable (NodeEdit) -> Bool, onRefresh: @escaping @Sendable () -> Void,
                nodeProject: (@Sendable (String) -> String?)? = nil) {
        self.projects = projects; self.nodeExists = nodeExists; self.apply = apply; self.onRefresh = onRefresh; self.nodeProject = nodeProject }
}
