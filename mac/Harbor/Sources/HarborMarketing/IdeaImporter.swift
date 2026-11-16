import Foundation

public struct ImportReport: Equatable, Sendable {
    public var added = 0, existing = 0, skipped = 0
    public var warnings: [String] = []
    public init() {}
    public var summary: String { "Added \(added), already there \(existing), skipped \(skipped)." + (warnings.isEmpty ? "" : " \(warnings.count) notes.") }
}

/// Reads the content studio's `ideas.json`. The schema is not fixed, so field names are matched by aliases and the importer says what it could not read.
/// Accepted shapes: an array of ideas, `{"ideas": [...]}`, or an object keyed by idea id.
/// Re-importing is safe: an idea that is already here keeps its status, flags, versions and takes.
public enum IdeaImporter {
    static let idKeys = ["id", "idea_id", "ideaid", "code", "key"]
    static let appKeys = ["app", "product", "app_name", "project"]
    static let catKeys = ["category", "type", "pillar", "kind", "format_category", "cat"]
    static let langKeys = ["language", "lang", "locale"]
    static let hookKeys = ["hook", "title", "headline", "opening"]
    static let briefKeys = ["brief", "story_brief", "storybrief", "story", "script", "body", "description"]
    static let proofKeys = ["proof", "proof_on_screen", "on_screen", "onscreen", "screen_proof", "proof_to_show", "show_on_screen", "screen"]
    static let statusKeys = ["status", "state", "stage"]

    public static func importIdeas(from raw: Data, into data: inout MarketingData, now: Date = Date()) -> ImportReport {
        var report = ImportReport()
        guard let root = try? JSONSerialization.jsonObject(with: raw) else { report.warnings.append("The file is not valid JSON."); return report }
        var rows: [(String?, [String: Any])] = []
        if let a = root as? [[String: Any]] { rows = a.map { (nil, $0) } }
        else if let o = root as? [String: Any] {
            if let a = o["ideas"] as? [[String: Any]] { rows = a.map { (nil, $0) } }
            else if let m = o["ideas"] as? [String: [String: Any]] { rows = m.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
            else if o.values.allSatisfy({ $0 is [String: Any] }) { rows = o.sorted { $0.key < $1.key }.map { ($0.key, $0.value as! [String: Any]) } }
        }
        if rows.isEmpty { report.warnings.append("No ideas found. Expected an array of ideas, or an object with an \"ideas\" list."); return report }

        for (n, (keyFromParent, row)) in rows.enumerated() {
            let r = Row(row)
            guard let id = (r.string(idKeys) ?? keyFromParent)?.trimmingCharacters(in: .whitespaces).uppercased(), !id.isEmpty else {
                report.skipped += 1; report.warnings.append("Row \(n + 1) has no id."); continue }
            if data.ideas.contains(where: { $0.id == id }) { report.existing += 1; continue }
            let prefix = id.split(separator: "-").first.map(String.init) ?? ""
            let appRaw = r.string(appKeys)
            let app = resolveApp(appRaw, prefix: prefix, data: &data)
            let cat = IdeaCategory.from(r.string(catKeys)) ?? tagCategory(r) ?? .tip
            if IdeaCategory.from(r.string(catKeys)) == nil && tagCategory(r) == nil { report.warnings.append("\(id): no recognizable category, set to Tips.") }
            let lang = Language.from(r.string(langKeys)) ?? (r.tags.contains { Language.from($0) == .es } ? .es : .en)
            let hook = r.string(hookKeys) ?? ""
            if hook.isEmpty { report.warnings.append("\(id): no hook.") }
            let flags = r.tags
            let verify = r.bool(["verify", "needs_verify", "needsverify"]) ?? flags.contains { $0.uppercased() == "VERIFY" }
            let hold = r.bool(["hold", "on_hold", "onhold"]) ?? flags.contains { $0.uppercased() == "HOLD" }
            var idea = Idea(id: id, app: app, category: cat, language: lang, hook: hook, brief: r.string(briefKeys) ?? "", proof: r.string(proofKeys) ?? "",
                            status: IdeaStatus.from(r.string(statusKeys)) ?? .idea, verify: verify, hold: hold, createdAt: now, updatedAt: now)
            // Statuses that only make sense once there is a recording or a post are not trusted on import.
            if idea.status == .recorded || idea.status == .edited || idea.status == .posted || idea.status == .reposting { idea.note = "Imported as \(idea.status.rawValue)." }
            data.ideas.append(idea)
            report.added += 1
        }
        data.ideas.sort { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        return report
    }

    /// Finds the app by name or id prefix; adds it when new so the prefix and name stay linked.
    static func resolveApp(_ name: String?, prefix: String, data: inout MarketingData) -> String {
        if let n = name, let a = data.apps.first(where: { $0.name.lowercased() == n.lowercased() || $0.prefix.lowercased() == n.lowercased() }) { return a.name }
        if let a = data.apps.first(where: { $0.prefix == prefix }) { return a.name }
        let nm = (name?.isEmpty == false ? name! : prefix)
        if !nm.isEmpty { data.apps.append(AppInfo(prefix: prefix.isEmpty ? String(nm.prefix(2)).uppercased() : prefix, name: nm)) }
        return nm
    }
    static func tagCategory(_ r: Row) -> IdeaCategory? { r.tags.compactMap { IdeaCategory.from($0) }.first }

    /// One idea row with case-insensitive key lookup.
    struct Row {
        let d: [String: Any]
        init(_ d: [String: Any]) { self.d = Dictionary(d.map { ($0.key.lowercased().replacingOccurrences(of: " ", with: "_"), $0.value) }, uniquingKeysWith: { a, _ in a }) }
        func string(_ keys: [String]) -> String? {
            for k in keys { if let v = d[k] { if let s = v as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
                if let a = v as? [String] { let j = a.joined(separator: "\n"); if !j.isEmpty { return j } }
                if let n = v as? NSNumber, !(v is Bool) { return n.stringValue } } }
            return nil
        }
        func bool(_ keys: [String]) -> Bool? {
            for k in keys { if let b = d[k] as? Bool { return b }; if let s = d[k] as? String { return ["true", "yes", "1", "y"].contains(s.lowercased()) } ; if let n = d[k] as? NSNumber { return n.intValue != 0 } }
            return nil
        }
        /// `flags`, `tags` and `labels`, as a list of strings or one comma-separated string.
        var tags: [String] {
            ["flags", "tags", "labels", "markers"].flatMap { k -> [String] in
                if let a = d[k] as? [String] { return a }
                if let s = d[k] as? String { return s.split(whereSeparator: { ",;|".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) } }
                return [] }
        }
    }
}
