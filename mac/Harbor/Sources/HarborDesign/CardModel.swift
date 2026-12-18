import Foundation

/// Neutral input so both apps can feed the same card logic. The Mac maps its scan; the companion device maps its snapshot.
public struct HarborProjectInput: Equatable, Sendable {
    public var id: String, name: String, kind: String, stage: String
    public var claude: Int, tasks: Int, prs: Int?, ci: String, dirty: Bool, hasRepo: Bool
    public var staleDays: Int, commits30d: Int, sessions30d: Int, merged30d: Int
    public var weeklyCommits: [Int], weeklyConvos: [Int]
    public var last: String                 // "feat: add x · 7d ago"
    public var activeHoursAgo: Double?
    public var mrr: Double?, visitorsPerDay: Double?
    public var questionPreview: String?
    public init(id: String, name: String, kind: String = "mac", stage: String = "building", claude: Int = 0, tasks: Int = 0, prs: Int? = nil, ci: String = "unknown", dirty: Bool = false, hasRepo: Bool = true,
                staleDays: Int = 0, commits30d: Int = 0, sessions30d: Int = 0, merged30d: Int = 0, weeklyCommits: [Int] = [], weeklyConvos: [Int] = [], last: String = "", activeHoursAgo: Double? = nil,
                mrr: Double? = nil, visitorsPerDay: Double? = nil, questionPreview: String? = nil) {
        self.id = id; self.name = name; self.kind = kind; self.stage = stage; self.claude = claude; self.tasks = tasks; self.prs = prs; self.ci = ci; self.dirty = dirty; self.hasRepo = hasRepo
        self.staleDays = staleDays; self.commits30d = commits30d; self.sessions30d = sessions30d; self.merged30d = merged30d; self.weeklyCommits = weeklyCommits; self.weeklyConvos = weeklyConvos
        self.last = last; self.activeHoursAgo = activeHoursAgo; self.mrr = mrr; self.visitorsPerDay = visitorsPerDay; self.questionPreview = questionPreview }
}

public enum CardState: Equatable, Sendable {
    case needsYou(String)     // "4 asks", "CI failing"
    case toReview, allClear
    case quiet(days: Int)
    public var isLifted: Bool { if case .needsYou = self { return true } else { return false } }
}

public struct NeedChip: Equatable, Sendable {
    public enum Kind: String, Sendable { case ask, ci, pr, task, dirty }
    public var kind: Kind, text: String
}

public struct KPI: Equatable, Sendable {
    public enum Trend: Equatable, Sendable { case none, up(String), down(String) }
    public var label: String, value: String, trend: Trend
    public var isConnectPrompt = false
}

public struct ShippedItem: Equatable, Sendable {
    public enum Kind: String, Sendable { case feature, fix, release, update }
    public var kind: Kind, text: String, age: String, ageDays: Int
}

public struct HarborCardModel: Identifiable, Equatable, Sendable {
    public var id: String, name: String, subtitle: String, symbol: String
    public var state: CardState, kpis: [KPI], chips: [NeedChip], overflowChips: Int
    public var question: String?, shipped: ShippedItem?
    public var spark: [Double], health: Int?
}

public enum HarborCard {
    // ---- health: the same rule the web dashboard uses (landscape/src/data.ts healthOf) ----
    public static func momentum(_ p: HarborProjectInput) -> Double { max(0.03, min(1, Double(p.commits30d + 2 * p.sessions30d) / 70)) }
    public struct HealthPart: Equatable, Sendable { public var label: String, value: String; public var score: Double?; public var weight: Double; public var known: Bool }
    /// The six signals behind the health number, with the words used in "Health, explained".
    public static func healthParts(_ p: HarborProjectInput) -> [HealthPart] {
        let ghKnown = p.ci != "unknown"
        let recency: Double? = p.staleDays > 900 ? nil : max(0.05, 1 - Double(p.staleDays) / 90)
        let ciScore: Double? = ghKnown && p.ci != "none" ? (p.ci == "ok" ? 1 : p.ci == "fail" ? 0.1 : nil) : nil
        let ciValue = p.ci == "ok" ? "Passing" : p.ci == "fail" ? "Failing" : p.ci == "none" ? "No workflow runs" : "GitHub not connected"
        let prScore: Double? = p.prs.map { max(0.2, 1 - Double($0) * 0.06) }
        let prValue = p.prs == nil ? "GitHub not connected" : (p.prs == 0 ? "None open" : "\(p.prs ?? 0) open")
        let repoValue = !p.hasRepo ? "No local git repo" : (p.dirty ? "Yes" : "Clean")
        return [
            HealthPart(label: "CI and checks", value: ciValue, score: ciScore, weight: 2, known: ghKnown && p.ci != "none"),
            HealthPart(label: "Open questions", value: p.claude > 0 ? "\(p.claude) waiting" : "None waiting", score: max(0.15, 1 - Double(p.claude) * 0.2), weight: 1.5, known: true),
            HealthPart(label: "Open pull requests", value: prValue, score: prScore, weight: 1, known: p.prs != nil),
            HealthPart(label: "Momentum", value: "\(p.commits30d) commits · \(p.sessions30d) chats", score: min(1, 0.2 + momentum(p) * 1.2), weight: 2, known: true),
            HealthPart(label: "Uncommitted work", value: repoValue, score: !p.hasRepo ? nil : (p.dirty ? 0.7 : 1), weight: 0.7, known: p.hasRepo),
            HealthPart(label: "Recency", value: recency == nil ? "No activity found" : "\(p.staleDays)d since activity", score: recency, weight: 1.8, known: recency != nil),
        ]
    }
    public static func health(_ p: HarborProjectInput) -> Int? {
        let known = healthParts(p).filter { $0.known && $0.score != nil }
        guard known.count >= 3 else { return nil }
        let w = known.reduce(0) { $0 + $1.weight }
        return Int(((known.reduce(0) { $0 + ($1.score ?? 0) * $1.weight } / w) * 100).rounded())
    }
    /// Ranks who is lifted first. A waiting agent always outranks a failing build, which always outranks everything else.
    /// Within a tier: 3 per ask, PR 2 each (capped at 6), task 1 each (capped at 4), uncommitted 0.5. Weights are placeholders to tune.
    public static func needsScore(_ p: HarborProjectInput) -> Double {
        (p.claude > 0 ? 1000 : 0) + (p.ci == "fail" ? 100 : 0) + 3 * Double(p.claude) + min(6, 2 * Double(p.prs ?? 0)) + min(4, Double(p.tasks)) + (p.dirty ? 0.5 : 0)
    }
    public static func state(_ p: HarborProjectInput) -> CardState {
        if p.claude > 0 { return .needsYou(p.claude == 1 ? "1 ask" : "\(p.claude) asks") }
        if p.ci == "fail" { return .needsYou("CI failing") }
        if p.staleDays >= 30 { return .quiet(days: p.staleDays) }
        if (p.prs ?? 0) > 0 || p.tasks > 0 { return .toReview }
        return .allClear
    }
    public static func chips(_ p: HarborProjectInput) -> [NeedChip] {
        var c: [NeedChip] = []
        if p.claude > 0 { c.append(.init(kind: .ask, text: p.claude == 1 ? "1 ask" : "\(p.claude) asks")) }
        if p.ci == "fail" { c.append(.init(kind: .ci, text: "CI failing")) }
        if let n = p.prs, n > 0 { c.append(.init(kind: .pr, text: n == 1 ? "1 PR" : "\(n) PRs")) }
        if p.tasks > 0 { c.append(.init(kind: .task, text: p.tasks == 1 ? "1 task" : "\(p.tasks) tasks")) }
        if p.dirty { c.append(.init(kind: .dirty, text: "uncommitted")) }
        return c
    }
    public static func delta(recent: [Int], prior: [Int]) -> KPI.Trend {
        let r = recent.reduce(0, +), q = prior.reduce(0, +)
        if q == 0 { return r > 0 ? .up("new") : .none }
        if Double(r) / Double(q) >= 3 { return .up(String(format: "%.1f×", Double(r) / Double(q))) }
        let pct = Int(((Double(r) - Double(q)) / Double(q) * 100).rounded())
        return pct >= 0 ? .up("\(pct)%") : .down("\(-pct)%")
    }
    static func money(_ v: Double) -> String { v >= 10_000 ? "$\(Int((v / 1000).rounded()))k" : "$\(Int(v.rounded()).formatted())" }
    /// Three slots. Headline: revenue, else visitors, else chats. A shipped box with no revenue source gets a dashed Connect slot.
    public static func kpis(_ p: HarborProjectInput) -> [KPI] {
        let c = p.weeklyConvos, chats = c.reduce(0, +)
        let chatKPI = KPI(label: "Chats 12w", value: "\(chats)", trend: c.count >= 12 ? delta(recent: Array(c[6..<12]), prior: Array(c[0..<6])) : .none)
        var pool: [KPI] = []
        if let m = p.mrr { pool.append(KPI(label: "MRR", value: money(m), trend: .none)) }
        if let v = p.visitorsPerDay { pool.append(KPI(label: "Visitors/day", value: Int(v.rounded()).formatted(), trend: .none)) }
        pool.append(chatKPI)
        pool.append(KPI(label: "Commits 30d", value: "\(p.commits30d)", trend: .none))
        pool.append(KPI(label: "Merged 30d", value: "\(p.merged30d)", trend: .none))
        if p.mrr == nil, ["shipped", "maintained"].contains(p.stage) {
            return [KPI(label: "Revenue", value: "Connect", trend: .none, isConnectPrompt: true)] + Array(pool.prefix(2))
        }
        let out = Array(pool.prefix(3))
        return out
    }
    // ---- latest shipped ----
    public static func shipped(from last: String) -> ShippedItem? {
        let raw = last.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty, !raw.lowercased().hasPrefix("no commits") else { return nil }
        var msg = raw, age = "", days = 0
        if let r = raw.range(of: " · ", options: .backwards) {
            msg = String(raw[..<r.lowerBound]); age = String(raw[r.upperBound...]); days = ageDays(age)
        }
        let kind: ShippedItem.Kind
        let lower = msg.lowercased()
        if lower.hasPrefix("feat") { kind = .feature } else if lower.hasPrefix("fix") { kind = .fix }
        else if lower.hasPrefix("release") || lower.hasPrefix("bump") || lower.hasPrefix("version") || lower.hasPrefix("initial") { kind = .release } else { kind = .update }
        var text = msg
        if let r = text.range(of: #"^[a-zA-Z]+(\([^)]*\))?!?:\s*"#, options: .regularExpression) { text.removeSubrange(r) }
        if let r = text.range(of: #"\s*\(#\d+\)$"#, options: .regularExpression) { text.removeSubrange(r) }
        text = text.prefix(1).uppercased() + text.dropFirst()
        return ShippedItem(kind: kind, text: text, age: age == "0d ago" ? "today" : age.replacingOccurrences(of: " ago", with: ""), ageDays: days)
    }
    static func ageDays(_ s: String) -> Int {
        guard let r = s.range(of: #"^(\d+)\s*(h|d|w|mo|y)"#, options: .regularExpression) else { return 0 }
        let m = s[r]; let n = Int(m.prefix { $0.isNumber }) ?? 0
        let unit = m.drop { $0.isNumber }.trimmingCharacters(in: .whitespaces)
        switch unit { case "h": return 0; case "w": return n * 7; case "mo": return n * 30; case "y": return n * 365; default: return n }
    }
    public static func active(_ hours: Double?) -> String {
        guard let h = hours else { return "—" }
        if h < 1 { return "just now" }; if h < 24 { return "\(Int(h)) h ago" }
        let d = Int(h / 24); return d < 30 ? "\(d) d ago" : "\(d / 30) mo ago"
    }
    public static func symbol(forName name: String, kind: String) -> String {
        let n = name.lowercased()
        let table: [(String, String)] = [("transcript", "mic"), ("record", "record.circle"), ("voice", "mic"), ("audio", "waveform"), ("timer", "timer"),
            ("website", "globe"), ("site", "globe"), ("game", "gamecontroller"), ("note", "note.text"), ("photo", "photo"), ("image", "photo"), ("3d", "cube"),
            ("map", "map"), ("api", "network"), ("village", "building.2"), ("ai", "sparkles")]
        if let hit = table.first(where: { n.contains($0.0) }) { return hit.1 }
        switch kind { case "web": return "globe"; case "ios": return "iphone"; case "mac": return "macwindow"; default: return "shippingbox" }
    }
    public static func make(_ p: HarborProjectInput) -> HarborCardModel {
        let all = chips(p)
        let sub = "\(p.kind) · \(p.stage) · active \(active(p.activeHoursAgo))"
        let w = p.weeklyConvos.isEmpty ? p.weeklyCommits : p.weeklyConvos
        return HarborCardModel(id: p.id, name: p.name, subtitle: sub, symbol: symbol(forName: p.name, kind: p.kind), state: state(p), kpis: kpis(p), chips: Array(all.prefix(3)), overflowChips: max(0, all.count - 3),
                            question: p.claude > 0 ? p.questionPreview : nil, shipped: shipped(from: p.last), spark: w.map(Double.init), health: health(p))
    }
}
