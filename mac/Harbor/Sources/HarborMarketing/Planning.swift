import Foundation

// MARK: Spacing rules

public struct SpacingConflict: Equatable, Sendable { public var message: String; public var other: ScheduledItem
    public init(message: String, other: ScheduledItem) { self.message = message; self.other = other } }

public enum Spacing {
    /// Items that crowd `item` under the rules. Skipped items and the item itself never count.
    public static func conflicts(for item: ScheduledItem, among items: [ScheduledItem], rules: SpacingRules, accounts: [Account]) -> [SpacingConflict] {
        guard item.channel == .x, rules.xCrossAccountHours > 0 else { return [] }
        let min = rules.xCrossAccountHours * 3600
        return items.filter { $0.id != item.id && $0.status != .skipped && $0.channel == .x && $0.accountID != item.accountID && abs($0.date.timeIntervalSince(item.date)) < min }
            .map { o in
                let name = accounts.first { $0.id == o.accountID }?.label ?? o.accountID
                return SpacingConflict(message: "\(name) posts \(o.ideaID) at \(o.date.formatted(date: .abbreviated, time: .shortened)), less than \(hoursText(rules.xCrossAccountHours)) from this one.", other: o) }
    }
    /// The first moment at or after `item.date` that breaks no rule, searching in 15 minute steps.
    public static func nextFreeSlot(for item: ScheduledItem, among items: [ScheduledItem], rules: SpacingRules, accounts: [Account]) -> Date {
        var probe = item
        for _ in 0..<(24 * 4 * 3) {
            if conflicts(for: probe, among: items, rules: rules, accounts: accounts).isEmpty { return probe.date }
            probe.date = probe.date.addingTimeInterval(15 * 60)
        }
        return item.date
    }
    static func hoursText(_ h: Double) -> String { h == h.rounded() ? "\(Int(h)) hours" : String(format: "%.1f hours", h) }
}

// MARK: Repost planner

public struct RepostStep: Equatable, Sendable {
    public var item: ScheduledItem
    public var versionMissing: Bool        // the idea has no such version yet; it must be made before the date
    public var label: String               // R0, R1 ...
    public init(item: ScheduledItem, versionMissing: Bool, label: String) { self.item = item; self.versionMissing = versionMissing; self.label = label }
}

public enum RepostPlanner {
    /// R0 is the original post; R1...R5 follow every one to two months, each with the next variation (mirrored, new hook, text).
    /// Dates keep the time of day of R0, and X posts are nudged later when they would break the spacing rule.
    public static func plan(idea: Idea, first: Date, channel: Channel, accountID: String, existing: [ScheduledItem], data: MarketingData, calendar: Calendar = .current) -> [RepostStep] {
        let cfg = data.repost
        let originalKind: FormatKind = idea.version(.video) != nil ? .video : (idea.versions.first { $0.state != .planned }?.kind ?? idea.versions.first?.kind ?? .video)
        var steps: [RepostStep] = []
        var when = first, taken = existing
        for r in 0...cfg.gapMonths.count {
            if r > 0 { when = calendar.date(byAdding: .month, value: max(1, cfg.gapMonths[r - 1]), to: when) ?? when }
            let kind = r == 0 ? originalKind : (cfg.variations.isEmpty ? .video : cfg.variations[(r - 1) % cfg.variations.count])
            var item = ScheduledItem(date: when, channel: channel, accountID: accountID, ideaID: idea.id, kind: kind, repost: r, note: r == 0 ? "Original" : "Repost \(r): \(kind.title.lowercased())")
            item.date = Spacing.nextFreeSlot(for: item, among: taken, rules: data.spacing, accounts: data.accounts)
            taken.append(item)
            steps.append(RepostStep(item: item, versionMissing: idea.version(kind) == nil && !(r == 0), label: "R\(r)"))
        }
        return steps
    }
}

// MARK: Product truth

public struct TruthIssue: Equatable, Sendable {
    public enum Severity: String, Sendable { case block, warn }
    public var severity: Severity; public var message: String
    public init(_ s: Severity, _ m: String) { severity = s; message = m }
}

public enum TruthChecker {
    /// Checks a piece of content before it goes on the calendar. `block` issues stop it; `warn` issues ask for a second look.
    public static func check(idea: Idea, version: IdeaVersion?, data: MarketingData) -> [TruthIssue] {
        var issues: [TruthIssue] = []
        if idea.hold { issues.append(TruthIssue(.block, "\(idea.id) is on HOLD: do not post.")) }
        if idea.verify { issues.append(TruthIssue(.warn, "\(idea.id) is flagged VERIFY: a claim in it still needs checking.")) }
        let texts = [idea.hook, idea.brief, idea.proof, version?.hook ?? "", version?.text ?? ""]
        let hay = normalize(texts.joined(separator: " \n "))
        let claims = data.claims.filter { $0.app.lowercased() == idea.app.lowercased() }
        for c in claims where c.kind == .banned {
            let needle = normalize(c.text)
            if !needle.isEmpty && hay.contains(needle) { issues.append(TruthIssue(.block, "Uses a banned claim: \u{201C}\(c.text)\u{201D}.\(c.note.isEmpty ? "" : " " + c.note)")) }
        }
        let prices = data.prices.filter { $0.app.lowercased() == idea.app.lowercased() }
        if !prices.isEmpty {
            let known = Set(prices.flatMap { amounts(in: $0.price) })
            for a in Set(amounts(in: texts.joined(separator: " "))) where !known.contains(a) {
                issues.append(TruthIssue(.warn, "Mentions a price of $\(a) that is not in \(idea.app)'s pricing list."))
            }
        }
        return issues
    }
    /// Approved claims the content repeats word for word, for display.
    public static func matchedApproved(idea: Idea, data: MarketingData) -> [Claim] {
        let hay = normalize([idea.hook, idea.brief, idea.proof].joined(separator: " "))
        return data.claims.filter { $0.kind == .approved && $0.app.lowercased() == idea.app.lowercased() && !normalize($0.text).isEmpty && hay.contains(normalize($0.text)) }
    }
    static func normalize(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "'" ? Character($0) : " " }
            .map(String.init).joined().split(separator: " ").joined(separator: " ")
    }
    static func amounts(in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"\$\s?(\d+(?:\.\d{1,2})?)"#) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            let v = ns.substring(with: m.range(at: 1)); return v.hasSuffix(".00") ? String(v.dropLast(3)) : v }
    }
}

// MARK: Recording queue

public enum RecordingQueue {
    /// Ideas to record next: ready, not on hold, ranked ones first.
    public static func queue(_ data: MarketingData) -> [Idea] {
        data.ideas.filter { $0.status == .ready && !$0.hold }.sorted {
            switch ($0.queueRank, $1.queueRank) {
            case let (a?, b?): return a != b ? a < b : $0.id.localizedStandardCompare($1.id) == .orderedAscending
            case (.some, nil): return true; case (nil, .some): return false
            default: return $0.id.localizedStandardCompare($1.id) == .orderedAscending } }
    }
    public static func slug(_ s: String, maxLength: Int = 40) -> String {
        var out = "", lastDash = true
        for ch in s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() {
            if ch.isASCII && (ch.isLetter || ch.isNumber) { out.append(ch); lastDash = false }
            else if !lastDash { out.append("-"); lastDash = true }
        }
        var t = String(out.prefix(maxLength)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if let cut = t.lastIndex(of: "-"), out.count > maxLength, t.count > 12 { t = String(t[..<cut]) }   // end on a whole word
        return t.isEmpty ? "untitled" : t
    }
    public static func nextTake(_ idea: Idea) -> Int { (idea.takes.map(\.n).max() ?? 0) + 1 }
    /// `SP-001_<slug>_take1.mov`
    public static func fileName(_ idea: Idea, take: Int? = nil) -> String {
        let id = String(idea.id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }.map(Character.init))   // never a path
        return "\(id.isEmpty ? "IDEA" : id)_\(slug(idea.hook))_take\(take ?? nextTake(idea)).mov" }
    public static func rawFolder(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> URL { home.appendingPathComponent("Desktop/HarborContent/raw", isDirectory: true) }
    public static func rawURL(_ idea: Idea, take: Int? = nil, folder: URL = rawFolder()) -> URL { folder.appendingPathComponent(fileName(idea, take: take)) }
    /// Raw clips for an idea found in the folder: any `<ID>_*_take<N>.<ext>`, whatever the slug or extension.
    public static func clips(for idea: Idea, in folder: URL = rawFolder()) -> [(take: Int, name: String)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { n -> (Int, String)? in
            guard n.hasPrefix(idea.id + "_"), let r = n.range(of: #"_take(\d+)\."#, options: .regularExpression) else { return nil }
            let digits = n[r].filter(\.isNumber)
            return Int(digits).map { ($0, n) } }.sorted { $0.0 < $1.0 }
    }
}
