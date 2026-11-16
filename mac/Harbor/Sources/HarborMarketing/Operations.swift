import Foundation

/// The edits the hub makes to its data. Each is a plain function on `MarketingData`, so the app and the tests call the same code.
public extension MarketingData {
    // MARK: Ideas
    func nextIdeaID(app: String) -> String {
        let prefix = apps.first { $0.name == app }?.prefix ?? String(app.prefix(2)).uppercased()
        let top = ideas.compactMap { i -> Int? in
            let p = i.id.split(separator: "-"); return p.count == 2 && p[0] == prefix ? Int(p[1]) : nil }.max() ?? 0
        return String(format: "%@-%03d", prefix, top + 1)
    }
    mutating func setStatus(_ id: String, _ s: IdeaStatus, now: Date = Date()) {
        guard let i = ideas.firstIndex(where: { $0.id == id }) else { return }
        ideas[i].status = s; ideas[i].updatedAt = now
        if s != .ready { ideas[i].queueRank = nil }
    }
    mutating func upsertVersion(idea id: String, _ v: IdeaVersion, now: Date = Date()) {
        guard let i = ideas.firstIndex(where: { $0.id == id }) else { return }
        if let j = ideas[i].versions.firstIndex(where: { $0.id == v.id }) { ideas[i].versions[j] = v } else { ideas[i].versions.append(v) }
        ideas[i].updatedAt = now
    }
    mutating func removeVersion(idea id: String, version: String) {
        guard let i = ideas.firstIndex(where: { $0.id == id }) else { return }
        ideas[i].versions.removeAll { $0.id == version }
    }
    /// Records a take and moves the idea to Recorded (only forward: an idea that is already edited or posted stays there).
    mutating func recordTake(idea id: String, take: Take, now: Date = Date()) {
        guard let i = ideas.firstIndex(where: { $0.id == id }) else { return }
        if !ideas[i].takes.contains(where: { $0.n == take.n }) { ideas[i].takes.append(take) }
        if [.idea, .ready].contains(ideas[i].status) { ideas[i].status = .recorded; ideas[i].queueRank = nil }
        ideas[i].updatedAt = now
    }
    /// Moves an idea up or down the recording queue.
    mutating func moveInQueue(_ id: String, by delta: Int) {
        var ids = RecordingQueue.queue(self).map(\.id)
        guard let from = ids.firstIndex(of: id) else { return }
        let to = max(0, min(ids.count - 1, from + delta)); ids.insert(ids.remove(at: from), at: to)
        for (n, i) in ids.enumerated() { if let k = ideas.firstIndex(where: { $0.id == i }) { ideas[k].queueRank = n } }
    }

    // MARK: Calendar
    /// Adds items to the calendar unless the content check blocks them. `override` accepts warnings; a block can never be overridden.
    @discardableResult
    mutating func schedule(_ items: [ScheduledItem], override: Bool = false) -> [String: [TruthIssue]] {
        var problems: [String: [TruthIssue]] = [:]
        for item in items {
            guard let idea = idea(item.ideaID) else { problems[item.id] = [TruthIssue(.block, "No idea \(item.ideaID).")]; continue }
            let issues = TruthChecker.check(idea: idea, version: idea.version(item.kind), data: self)
            if issues.contains(where: { $0.severity == .block }) || (!override && !issues.isEmpty) { problems[item.id] = issues; continue }
            schedule.removeAll { $0.id == item.id }
            schedule.append(item)
        }
        schedule.sort { $0.date < $1.date }
        return problems
    }
    mutating func unschedule(_ id: String) { schedule.removeAll { $0.id == id } }

    /// A scheduled item went out: log it, mark it posted and move the idea along (Posted on R0, Reposting after).
    @discardableResult
    mutating func markPosted(_ scheduledID: String, link: String, postedBy: String = "Me", at: Date = Date()) -> PostLogEntry? {
        guard let s = schedule.firstIndex(where: { $0.id == scheduledID }) else { return nil }
        let it = schedule[s]
        let entry = PostLogEntry(date: at, channel: it.channel, accountID: it.accountID, ideaID: it.ideaID, kind: it.kind, link: link, postedBy: postedBy, scheduledID: it.id)
        log.append(entry)
        schedule[s].status = .posted; schedule[s].logID = entry.id
        if let i = ideas.firstIndex(where: { $0.id == it.ideaID }) {
            ideas[i].status = it.repost > 0 ? .reposting : .posted; ideas[i].updatedAt = at
            if let v = ideas[i].versions.firstIndex(where: { $0.kind == it.kind }) { ideas[i].versions[v].state = .posted }
        }
        return entry
    }

    // MARK: Posting log
    mutating func addMetrics(log id: String, window: String, _ m: Metrics, now: Date = Date()) {
        guard let i = log.firstIndex(where: { $0.id == id }) else { return }
        var cur = log[i].metrics[window] ?? Metrics()
        var incoming = m; incoming.at = m.at ?? now
        cur.merge(incoming); log[i].metrics[window] = cur
    }

    // MARK: Engagement
    mutating func setComment(_ id: String, status: CommentStatus? = nil, draft: String? = nil, now: Date = Date()) {
        guard let i = comments.firstIndex(where: { $0.id == id }) else { return }
        if let d = draft { comments[i].draft = d }
        if let s = status { comments[i].status = s; comments[i].handledAt = s == .new ? nil : now }
    }

    // MARK: Outreach
    func isSkipped(handle: String) -> Bool {
        let h = Self.cleanHandle(handle); return !h.isEmpty && skipList.contains { Self.cleanHandle($0.handle) == h }
    }
    /// True when the person or link belongs to a skipped competitor account. A handle must match whole: `@rival` does not catch `@rivalfan`.
    func outreachIsSkipped(_ o: OutreachItem) -> Bool {
        let hay = (o.who + " " + o.link).lowercased()
        return skipList.contains { entry in
            let h = Self.cleanHandle(entry.handle); guard !h.isEmpty else { return false }
            if Self.cleanHandle(o.who) == h { return true }
            let pat = "(^|[^a-z0-9_])" + NSRegularExpression.escapedPattern(for: h) + "([^a-z0-9_]|$)"
            return hay.range(of: pat, options: .regularExpression) != nil
        }
    }
    static func cleanHandle(_ s: String) -> String {
        var t = s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["https://", "http://", "www."] where t.hasPrefix(p) { t.removeFirst(p.count) }
        for p in ["x.com/", "twitter.com/", "reddit.com/user/", "reddit.com/u/", "u/", "@"] where t.hasPrefix(p) { t.removeFirst(p.count) }
        return t.split(separator: "/").first.map(String.init) ?? ""
    }

    // MARK: Funnel
    mutating func upsertFunnel(_ w: FunnelWeek) {
        if let i = funnel.firstIndex(where: { $0.id == w.id }) { funnel[i] = w } else { funnel.append(w) }
        funnel.sort { $0.weekStart != $1.weekStart ? $0.weekStart < $1.weekStart : $0.app < $1.app }
    }

    // MARK: Agent suggestions
    /// An account by id, handle (with or without @) or label. `channel` narrows the match.
    func resolveAccount(_ ref: String, channel: Channel? = nil) -> Account? {
        func n(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "@", with: "").trimmingCharacters(in: .whitespaces) }
        let r = n(ref); guard !r.isEmpty else { return nil }
        return accounts.first { (channel == nil || $0.channel == channel) && (n($0.id) == r || n($0.handle) == r || n($0.label) == r) }
    }
    /// A comment by id or by its link.
    func resolveComment(_ ref: String) -> EngagementComment? {
        comments.first { $0.id == ref || (!ref.isEmpty && PostizImporter.sameLink($0.link, ref)) }
    }
    /// The id a comment gets when it comes from an agent: the same link always gives the same id, so re-sending never duplicates.
    static func commentID(link: String, fallback: String = UUID().uuidString) -> String {
        guard !link.isEmpty else { return fallback }
        var h: UInt64 = 14695981039346656037
        for b in link.lowercased().utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return "c-" + String(h, radix: 16)
    }

    /// Applies one waiting suggestion. Returns true when it changed (or already matched) the data; false when it could not be applied, in which case it is marked failed with the reason.
    @discardableResult
    mutating func approve(suggestion id: String, now: Date = Date()) -> Bool {
        guard let k = suggestions.firstIndex(where: { $0.id == id && $0.status == .pending }) else { return false }
        var s = suggestions[k]; var undo = UndoInfo()
        let outcome = apply(&s, undo: &undo, now: now)
        s.decidedAt = now
        switch outcome {
        case .success(let msg): s.status = .approved; s.result = msg; s.undo = undo
        case .failure(let e): s.status = .failed; s.result = e.reason
        }
        suggestions[k] = s; trimSuggestionHistory()
        if case .success = outcome { return true } else { return false }
    }
    /// Approves everything waiting, oldest first (so a comment arrives before the reply drafted for it).
    @discardableResult
    mutating func approveAllPending(now: Date = Date()) -> (approved: Int, failed: Int) {
        var ok = 0, bad = 0
        for s in pendingSuggestions.sorted(by: { $0.receivedAt < $1.receivedAt }) { if approve(suggestion: s.id, now: now) { ok += 1 } else { bad += 1 } }
        return (ok, bad)
    }
    mutating func reject(suggestion id: String, now: Date = Date()) {
        guard let k = suggestions.firstIndex(where: { $0.id == id && $0.status == .pending }) else { return }
        suggestions[k].status = .rejected; suggestions[k].decidedAt = now; trimSuggestionHistory()
    }
    mutating func rejectAllPending(now: Date = Date()) { for s in pendingSuggestions { reject(suggestion: s.id, now: now) } }

    /// Takes back an approved suggestion: what it created is removed and what it changed is restored.
    @discardableResult
    mutating func undo(suggestion id: String, now: Date = Date()) -> Bool {
        guard let k = suggestions.firstIndex(where: { $0.id == id && $0.status == .approved }), let u = suggestions[k].undo else { return false }
        var kept = 0
        for i in u.created["ideas"] ?? [] {
            if log.contains(where: { $0.ideaID == i }) { kept += 1 } else { ideas.removeAll { $0.id == i }; schedule.removeAll { $0.ideaID == i && $0.status == .scheduled } }
        }
        let gone = { (c: String) in Set(u.created[c] ?? []) }
        claims.removeAll { gone("claims").contains($0.id) }; prices.removeAll { gone("prices").contains($0.id) }
        outreach.removeAll { gone("outreach").contains($0.id) }; comments.removeAll { gone("comments").contains($0.id) }
        log.removeAll { gone("log").contains($0.id) }; schedule.removeAll { gone("schedule").contains($0.id) }
        for i in u.ideas { if let j = ideas.firstIndex(where: { $0.id == i.id }) { ideas[j] = i } }
        for (cid, draft) in u.drafts { if let j = comments.firstIndex(where: { $0.id == cid }) { comments[j].draft = draft } }
        for m in u.metrics { if let j = log.firstIndex(where: { $0.id == m.logID }) { log[j].metrics[m.window] = m.previous } }
        for sc in u.schedules { if let j = schedule.firstIndex(where: { $0.id == sc.id }) { schedule[j] = sc } }
        suggestions[k].status = .undone; suggestions[k].decidedAt = now
        suggestions[k].result = kept > 0 ? "Undone. \(kept) idea\(kept == 1 ? "" : "s") kept because posts already use them." : "Undone."
        return true
    }

    /// Only the newest 500 decided suggestions are kept.
    mutating func trimSuggestionHistory() {
        let decided = suggestions.enumerated().filter { $0.element.status != .pending }.sorted { ($0.element.decidedAt ?? .distantPast) > ($1.element.decidedAt ?? .distantPast) }
        guard decided.count > 500 else { return }
        let drop = Set(decided.dropFirst(500).map { suggestions[$0.offset].id })
        suggestions.removeAll { drop.contains($0.id) }
    }

    private mutating func apply(_ s: inout Suggestion, undo: inout UndoInfo, now: Date) -> Result<String, SuggestionRejection> {
        func fail(_ m: String) -> Result<String, SuggestionRejection> { .failure(SuggestionRejection(m)) }
        switch s.kind {
        case .metricUpdate:
            guard let m = s.metrics, !m.isEmpty, log.contains(where: { $0.id == s.targetID }) else { return fail("The post is gone.") }
            let w = s.window ?? PostLogEntry.latestKey
            undo.metrics.append(MetricRestore(logID: s.targetID, window: w, previous: log.first { $0.id == s.targetID }?.metrics[w]))
            addMetrics(log: s.targetID, window: w, m, now: now); return .success("Numbers recorded.")
        case .draftReply:
            guard let d = s.draft, let c = resolveComment(s.targetID) else { return fail("The comment is not there. Approve the comment first.") }
            undo.drafts[c.id] = c.draft; setComment(c.id, draft: d); return .success("Draft saved. Nothing was sent.")
        case .ideaUpsert:
            var added = 0, updated = 0, same = 0
            for var i in s.ideas ?? [] {
                _ = IdeaImporter.resolveApp(i.app, prefix: i.id.split(separator: "-").first.map(String.init) ?? "", data: &self)
                if let j = ideas.firstIndex(where: { $0.id == i.id }) {
                    // An idea that is already here keeps its status, flags and anything you wrote. Only blanks are filled and missing formats added.
                    var x = ideas[j]; let before = x
                    if x.hook.isEmpty { x.hook = i.hook }; if x.brief.isEmpty { x.brief = i.brief }; if x.proof.isEmpty { x.proof = i.proof }
                    for v in i.versions where x.version(v.kind) == nil { x.versions.append(v) }
                    if x != before { undo.ideas.append(before); x.updatedAt = now; ideas[j] = x; updated += 1 } else { same += 1 }
                } else { i.createdAt = now; i.updatedAt = now; ideas.append(i); undo.created["ideas", default: []].append(i.id); added += 1 }
            }
            ideas.sort { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
            return .success("\(added) added, \(updated) filled in, \(same) already up to date.")
        case .ideaFlag:
            guard let j = ideas.firstIndex(where: { $0.id == s.targetID }), let f = s.flag else { return fail("The idea is gone.") }
            undo.ideas.append(ideas[j]); let on = s.flagSet ?? true
            if f == "HOLD" { ideas[j].hold = on } else { ideas[j].verify = on }
            if !s.note.isEmpty { ideas[j].note += (ideas[j].note.isEmpty ? "" : "\n") + "[\(f) \(on ? "set" : "cleared") by agent] " + s.note }
            ideas[j].updatedAt = now; return .success("\(f) \(on ? "set" : "cleared").")
        case .truthClaim:
            guard var c = s.claim else { return fail("Nothing to add.") }
            _ = IdeaImporter.resolveApp(c.app, prefix: "", data: &self)
            if claims.contains(where: { $0.app.lowercased() == c.app.lowercased() && $0.kind == c.kind && TruthChecker.normalize($0.text) == TruthChecker.normalize(c.text) }) { return .success("Already on the list.") }
            c.id = UUID().uuidString; claims.append(c); undo.created["claims", default: []].append(c.id); return .success("Added to the \(c.kind.rawValue) claims.")
        case .truthPrice:
            guard var p = s.price else { return fail("Nothing to add.") }
            _ = IdeaImporter.resolveApp(p.app, prefix: "", data: &self)
            if let e = prices.first(where: { $0.app.lowercased() == p.app.lowercased() && $0.plan.lowercased() == p.plan.lowercased() }) {
                return e.price == p.price && e.currency == p.currency ? .success("Already on the list.") : fail("\(p.plan) is already listed at \(e.price). Change it yourself in the Truth list if the price really changed.")
            }
            p.id = UUID().uuidString; prices.append(p); undo.created["prices", default: []].append(p.id); return .success("Price added.")
        case .outreachItem:
            guard var o = s.outreach else { return fail("Nothing to add.") }
            if !o.link.isEmpty, outreach.contains(where: { PostizImporter.sameLink($0.link, o.link) }) { return .success("Already tracked.") }
            if outreachIsSkipped(o) { return fail("This is a competitor on your skip list.") }
            o.id = UUID().uuidString; outreach.append(o); undo.created["outreach", default: []].append(o.id); return .success("Added to Outreach as a to do.")
        case .comment:
            guard let c = s.comment else { return fail("Nothing to add.") }
            if comments.contains(where: { $0.id == c.id }) { return .success("Already in the inbox.") }
            comments.append(c); undo.created["comments", default: []].append(c.id); return .success("Added to the Inbox.")
        case .scheduleSuggestion:
            guard let item = s.schedule else { return fail("Nothing to schedule.") }
            let problems = schedule([item], override: true)   // approving accepts the warnings; a HOLD or banned claim still blocks
            if let issues = problems[item.id] { return fail(issues.map(\.message).joined(separator: " ")) }
            undo.created["schedule", default: []].append(item.id); return .success("On the calendar.")
        case .postRecord:
            guard var e = s.post else { return fail("Nothing to record.") }
            if !e.link.isEmpty, log.contains(where: { PostizImporter.sameLink($0.link, e.link) }) { return .success("Already in Posts.") }
            if let k = schedule.firstIndex(where: { $0.status == .scheduled && $0.accountID == e.accountID && $0.ideaID == e.ideaID && abs($0.date.timeIntervalSince(e.date)) < 24 * 3600 }) {
                undo.schedules.append(schedule[k]); schedule[k].status = .posted; schedule[k].logID = e.id; e.scheduledID = schedule[k].id
            }
            if let i = ideas.firstIndex(where: { $0.id == e.ideaID }), [.idea, .ready, .recorded, .edited].contains(ideas[i].status) { undo.ideas.append(ideas[i]); ideas[i].status = .posted }
            log.append(e); undo.created["log", default: []].append(e.id); return .success("Added to Posts.")
        }
    }
}

public enum Weeks {
    /// Monday 00:00 of the week holding `d`.
    public static func start(of d: Date, calendar: Calendar = .current) -> Date {
        var c = calendar; c.firstWeekday = 2
        return c.dateInterval(of: .weekOfYear, for: d)?.start ?? c.startOfDay(for: d)
    }
}
