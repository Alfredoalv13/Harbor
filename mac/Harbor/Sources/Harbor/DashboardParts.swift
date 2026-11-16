import SwiftUI
import HarborDesign
import HarborConnectors

/// Everything the dashboard knows about one project: local scan, mapping, live metrics and which sources are connected.
@MainActor struct Facts {
    let p: Project
    let map: ProjectMapping
    let metrics: ProjectMetrics?
    let claudeConnected: Bool
    var revenue: RevenueMetrics? { metrics?.revenue }
    var traffic: TrafficMetrics? { metrics?.traffic }
    var repo: String? { (map.repo?.isEmpty == false ? map.repo : nil) ?? p.repo }
    var repoURL: URL? { repo.flatMap { URL(string: "https://github.com/\($0)") } }
    var deployURL: URL? { map.deployUrl.flatMap { $0.isEmpty ? nil : URL(string: $0) } }
    var githubKnown: Bool { p.ci != "unknown" || p.prs != nil }
    var githubAuthed: Bool { githubConnected }
    let githubConnected: Bool
    /// Why PRs and CI show "?": GitHub is connected, but this project has no repo linked or the repo could not be read.
    var githubNote: String { githubConnected ? (repo == nil ? "No GitHub repo linked" : "Could not read \(repo!)") : "connect GitHub" }
    init(_ p: Project, model: AppModel) {
        self.p = p; map = model.mapping[p.id] ?? ProjectMapping(); metrics = model.metrics[p.id]
        claudeConnected = model.sourceInfo["claude"]?.status == "connected"
        githubConnected = model.sourceInfo["github"]?.status == "connected"
    }
}

let sourceNames: [String: String] = ["github": "GitHub", "claude": "Claude Code", "folders": "Project folders", "lemonsqueezy": "Lemon Squeezy", "stripe": "Stripe", "plausible": "Plausible", "ga": "Google Analytics"]

struct StatTile: View {
    let value: String, label: String; var tint: Color = HarborColor.text
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(HarborFont.display(24)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary).lineLimit(2)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionCard<Content: View>: View {
    let title: String; var trailing: String = ""; @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(title).font(HarborFont.display(17)).foregroundStyle(HarborColor.text); Spacer(); if !trailing.isEmpty { Text(trailing).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary).lineLimit(1) } }
            content
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
    }
}

/// "Connect X to see Y": names what to connect and opens that step of the setup wizard.
struct UnlockBanner: View {
    let sources: [String], what: String; @ObservedObject var model: AppModel
    var body: some View {
        HStack {
            Text("Connect \(sources.compactMap { sourceNames[$0] }.joined(separator: " or ")) to see \(what).").font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary)
            Spacer()
            Button(sources.count > 1 ? "Set up" : "Connect \(sourceNames[sources[0]] ?? "")") { model.openWizard(sources[0]) }.buttonStyle(HarborButtonStyle())
        }
        .padding(12).background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HarborColor.line, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])))
    }
}

struct BarRow: View {
    let title: String, value: String, share: Double, tint: Color
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 12.5)).foregroundStyle(HarborColor.text).frame(width: 130, alignment: .leading).lineLimit(1)
            GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(HarborColor.surfaceRaised); Capsule().fill(tint).frame(width: max(4, g.size.width * min(1, share))) } }.frame(height: 8)
            Text(value).font(HarborFont.mono(12, weight: .bold)).foregroundStyle(HarborColor.textSecondary).frame(width: 64, alignment: .trailing)
        }
    }
}

struct LinkButton: View {
    let title: String, url: URL?
    var body: some View { if let url { Button(title) { NSWorkspace.shared.open(url) }.buttonStyle(HarborButtonStyle(primary: false)) } }
}

// MARK: attention list
struct AttentionItem: Identifiable { let id = UUID(); var color: Color; var title: String; var sub: String = ""; var action: String?; var run: (() -> Void)? }

struct AttentionCard: View {
    let f: Facts; @ObservedObject var model: AppModel
    var items: [AttentionItem] {
        let p = f.p; var out: [AttentionItem] = []
        for q in p.questions {
            out.append(AttentionItem(color: HarborColor.waiting, title: "Claude is waiting on you", sub: "\(Project.clean(q.text, limit: 160)) · \(ago(q.ts))", action: q.desktopId != nil ? "Open in Claude" : "New session in folder", run: { model.openInClaude(desktopId: q.desktopId, cwd: q.cwd) }))
        }
        if p.ci == "fail" { out.append(AttentionItem(color: HarborColor.ci, title: "CI is failing on the default branch", action: f.repoURL == nil ? nil : "Open Actions", run: { if let u = f.repoURL { NSWorkspace.shared.open(u.appendingPathComponent("actions")) } })) }
        if let n = p.prs, n > 0 { out.append(AttentionItem(color: HarborColor.pr, title: "\(n) open pull request\(n > 1 ? "s" : "")", action: f.repoURL == nil ? nil : "Open pull requests", run: { if let u = f.repoURL { NSWorkspace.shared.open(u.appendingPathComponent("pulls")) } })) }
        let mine = model.nodes.filter { $0.projectId == p.id && $0.kind == "task" && $0.status != "done" }.count, open = p.tasks + mine
        if open > 0 { out.append(AttentionItem(color: HarborColor.tasks, title: "\(open) unfinished task\(open > 1 ? "s" : "")", sub: [p.tasks > 0 ? "\(p.tasks) from Claude" : "", mine > 0 ? "\(mine) yours" : ""].filter { !$0.isEmpty }.joined(separator: " · "), action: "Open tasks", run: { model.dashTab = .tasks })) }
        if p.dirty { out.append(AttentionItem(color: HarborColor.dirty, title: "Uncommitted or unpushed work", sub: "Local changes that are not on GitHub yet", action: "Show in Finder", run: { if let fo = p.folder { model.revealProject(folder: fo) } })) }
        if p.staleDays > 30 && p.staleDays < 900 { out.append(AttentionItem(color: HarborColor.quiet, title: "Gone quiet: no activity for \(p.staleDays) days", sub: p.lastActivityTs.map { "Last activity \(ago($0))" } ?? "")) }
        return out
    }
    var body: some View {
        SectionCard(title: "Needs your attention", trailing: items.isEmpty ? (f.githubKnown && f.claudeConnected ? "all clear" : "") : "\(items.count) item\(items.count > 1 ? "s" : "")") {
            ForEach(items) { it in
                HStack(spacing: 12) {
                    Rectangle().fill(it.color).frame(width: 3)
                    VStack(alignment: .leading, spacing: 2) { Text(it.title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(HarborColor.text); if !it.sub.isEmpty { Text(it.sub).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary).lineLimit(3) } }
                    Spacer()
                    if let a = it.action, let run = it.run { Button(a, action: run).buttonStyle(HarborButtonStyle(primary: false)) }
                }.fixedSize(horizontal: false, vertical: true)
            }
            if items.isEmpty && f.githubKnown && f.claudeConnected { Text("Nothing is waiting on you in this project.").foregroundStyle(HarborColor.textSecondary) }
            if !f.githubKnown {
                if f.githubConnected {
                    HStack { Text(f.repo == nil ? "GitHub is connected, but no repo is linked to this project. Link one to see pull requests and CI." : "GitHub is connected, but \(f.repo!) could not be read. Check the repo name and your access.").font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary); Spacer(); Button("Link repo") { model.openWizard("projects") }.buttonStyle(HarborButtonStyle()) }
                        .padding(12).background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else { UnlockBanner(sources: ["github"], what: "pull requests and CI status", model: model) }
            }
            if !f.claudeConnected { UnlockBanner(sources: ["claude"], what: "questions Claude is waiting on", model: model) }
        }
    }
}

// MARK: growth chart
struct GrowthChart: View {
    let f: Facts
    @State private var sel = 11
    var body: some View {
        let p = f.p, commits = p.weeklyCommits ?? Array(repeating: 0, count: 12), convos = p.weeklyConvos ?? Array(repeating: 0, count: 12)
        let rev = f.revenue?.weeklyRevenue, vis = f.traffic?.weeklyVisitorsPerDay
        if !(p.hasRepo ?? true) && rev == nil && vis == nil {
            SectionCard(title: "Growth") { Text("No git repository was found in this project's folder, so there is no commit history to chart.").foregroundStyle(HarborColor.textSecondary) }
        } else {
            SectionCard(title: "Growth, last 12 weeks", trailing: "Week of \(weekLabel(sel))") {
                let cmax = Double(max(4, commits.max() ?? 4))
                GeometryReader { g in
                    let w = g.size.width, h = g.size.height - 20, step = w / 12
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<4, id: \.self) { k in Path { path in let y = CGFloat(k) * h / 3; path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: w, y: y)) }.stroke(HarborColor.line) }
                        ForEach(Array(commits.enumerated()), id: \.offset) { i, v in
                            RoundedRectangle(cornerRadius: 4).fill(HarborColor.pr.opacity(i == sel ? 1 : 0.5)).frame(width: step * 0.6, height: max(2, CGFloat(Double(v) / cmax) * h)).position(x: step * (CGFloat(i) + 0.5), y: h - max(2, CGFloat(Double(v) / cmax) * h) / 2)
                        }
                        if let rev, rev.count == 12 { line(rev, w: w, h: h, tint: HarborColor.waiting) }
                        if let vis, vis.count == 12 { line(vis, w: w, h: h, tint: HarborColor.dirty) }
                        HStack(spacing: 0) { ForEach(0..<12, id: \.self) { i in Text(i % 3 == 2 || i == 11 ? weekLabel(i) : "").font(.system(size: 10)).foregroundStyle(HarborColor.textSecondary).frame(width: step).lineLimit(1).fixedSize() } }.offset(y: h + 4)
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in if case .active(let l) = phase { sel = min(11, max(0, Int(l.x / step))) } }
                }.frame(height: 170)
                HStack(spacing: 16) {
                    legend("Commits per week", HarborColor.pr)
                    if rev != nil { legend("Revenue per week", HarborColor.waiting) }
                    if vis != nil { legend("Visitors per day", HarborColor.dirty) }
                    Spacer()
                    Text("\(commits[sel]) commits" + (f.claudeConnected ? " · \(convos[sel]) conversations" : "")).font(.system(size: 12, weight: .semibold)).foregroundStyle(HarborColor.text)
                }
            }
        }
    }
    private func legend(_ t: String, _ c: Color) -> some View { HStack(spacing: 6) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10); Text(t).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) } }
    private func line(_ v: [Double], w: CGFloat, h: CGFloat, tint: Color) -> some View {
        let mx = max(1, v.max() ?? 1) * 1.1, step = w / 12
        return Path.smooth(v.enumerated().map { CGPoint(x: step * (CGFloat($0.offset) + 0.5), y: h - CGFloat($0.element / mx) * h) }).stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }
}

// MARK: cards
struct CodeCard: View {
    let f: Facts
    var body: some View {
        let p = f.p
        SectionCard(title: "Code", trailing: [p.branch, f.repo].compactMap { $0 }.joined(separator: " · ")) {
            if p.hasRepo ?? true {
                HStack(alignment: .top, spacing: 14) {
                    StatTile(value: "\(p.commits)", label: "commits total"); StatTile(value: "\(p.commits30d)", label: "commits, 30 days")
                    StatTile(value: p.prs.map(String.init) ?? "?", label: p.prs == nil ? "PRs: \(f.githubNote)" : "open PRs", tint: (p.prs ?? 0) > 0 ? HarborColor.pr : HarborColor.text)
                    StatTile(value: p.ci == "unknown" ? "?" : p.ci == "none" ? "none" : p.ci == "ok" ? "pass" : "fail", label: p.ci == "unknown" ? "CI: \(f.githubNote)" : p.ci == "none" ? "no workflow runs" : "CI, default branch", tint: p.ci == "ok" ? HarborColor.dirty : p.ci == "fail" ? HarborColor.ci : HarborColor.text)
                }
            } else { Text("No local git repository was found in this project's folder.").foregroundStyle(HarborColor.textSecondary) }
            VStack(alignment: .leading, spacing: 6) {
                if p.lastCommitTs != nil { row("Last commit", "\(Project.clean(p.last).components(separatedBy: " · ").first ?? "") · \(ago(p.lastCommitTs))") }
                if p.hasRepo ?? true { row("Merges in the last 30 days", "\(p.merged30d)"); row("Local state", p.dirty ? "Uncommitted or unpushed work" : "Clean", tint: p.dirty ? HarborColor.waiting : HarborColor.dirty) }
                if let u = f.deployURL { row("Deployed at", u.absoluteString.replacingOccurrences(of: "https://", with: "")) }
            }
            if f.repo == nil { Text("Tell Harbor which GitHub repo this is in the setup wizard (Projects step).").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
        }
    }
    private func row(_ k: String, _ v: String, tint: Color = HarborColor.text) -> some View {
        HStack(alignment: .top) { Text(k).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary); Spacer(); Text(v).font(.system(size: 12.5, weight: .bold)).foregroundStyle(tint).multilineTextAlignment(.trailing).lineLimit(2) }
    }
}

struct RevenueCard: View {
    let f: Facts; @ObservedObject var model: AppModel
    var body: some View {
        let k = currency(f.revenue?.currency)
        SectionCard(title: "Revenue" + (f.revenue.map { " · \(sourceNames[$0.source] ?? $0.source)" } ?? ""), trailing: f.metrics.map { "live · \(ago(ISO8601DateFormatter().string(from: $0.fetchedAt)))" } ?? "") {
            if let r = f.revenue {
                HStack(alignment: .top, spacing: 14) {
                    StatTile(value: "\(k)\(whole(r.mrr))", label: "MRR", tint: HarborColor.waiting); StatTile(value: "\(k)\(whole(r.mrr * 12))", label: "ARR (MRR × 12)")
                    StatTile(value: "\(r.newCustomers30d)", label: "new, 30 days", tint: HarborColor.dirty); StatTile(value: "\(r.churned30d)", label: "churned, 30 days", tint: r.churned30d > 0 ? HarborColor.waiting : HarborColor.text)
                }
                HStack(alignment: .top, spacing: 14) { StatTile(value: "\(r.subscribers)", label: "subscribers"); StatTile(value: "\(k)\(whole(r.refunds30d))", label: "refunds, 30 days"); Spacer(); Spacer() }
                if !r.plans.isEmpty { Text("MRR BY PLAN").font(HarborFont.mono(10)).foregroundStyle(HarborColor.textSecondary); ForEach(r.plans, id: \.name) { x in BarRow(title: x.name, value: "\(k)\(whole(x.mrr))", share: r.mrr > 0 ? x.mrr / r.mrr : 0, tint: HarborColor.waiting) } }
                if r.mrr == 0 && r.subscribers == 0 { Text("Connected. No active subscriptions yet.").foregroundStyle(HarborColor.textSecondary) }
            } else if let src = f.map.revenue, !src.isEmpty {
                Text(f.metrics?.errors.first { $0.lowercased().hasPrefix(src) } ?? "Waiting for the first refresh from \(sourceNames[src] ?? src).").foregroundStyle(HarborColor.textSecondary)
            } else { UnlockBanner(sources: ["lemonsqueezy", "stripe"], what: "MRR, subscribers and churn", model: model) }
        }
    }
}

struct TrafficCard: View {
    let f: Facts; @ObservedObject var model: AppModel
    var body: some View {
        SectionCard(title: "Traffic" + (f.traffic.map { " · \(sourceNames[$0.source] ?? $0.source)" } ?? ""), trailing: f.metrics.map { "live · \(ago(ISO8601DateFormatter().string(from: $0.fetchedAt)))" } ?? "") {
            if let t = f.traffic {
                HStack(alignment: .top, spacing: 14) {
                    StatTile(value: t.visitors30d.formatted(), label: "visitors, 30 days", tint: HarborColor.dirty); StatTile(value: whole(t.visitorsPerDay), label: "visitors per day")
                    StatTile(value: t.avgVisitSeconds.map { "\(Int($0.rounded()))s" } ?? "n/a", label: "average visit"); StatTile(value: t.bounceRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "n/a", label: "bounce")
                }
                if !t.sources.isEmpty { Text("WHERE VISITORS COME FROM").font(HarborFont.mono(10)).foregroundStyle(HarborColor.textSecondary); ForEach(t.sources, id: \.name) { x in BarRow(title: x.name, value: "\(Int((x.share * 100).rounded()))%", share: x.share, tint: HarborColor.dirty) } }
                if t.visitors30d == 0 { Text("Connected. No visitors recorded in the last 30 days.").foregroundStyle(HarborColor.textSecondary) }
            } else if let src = f.map.traffic, !src.isEmpty {
                Text(f.metrics?.errors.first { $0.lowercased().hasPrefix(src) } ?? "Waiting for the first refresh from \(sourceNames[src] ?? src).").foregroundStyle(HarborColor.textSecondary)
            } else { UnlockBanner(sources: ["plausible", "ga"], what: "visitors, sources and bounce rate", model: model) }
        }
    }
}

struct ConversationsCard: View {
    let f: Facts; @ObservedObject var model: AppModel; var full = false
    var body: some View {
        let p = f.p, w = p.weeklyConvos ?? []
        SectionCard(title: "Conversations · Claude Code", trailing: f.claudeConnected ? "\(p.sessions30d) in 30 days" : "") {
            if !f.claudeConnected { UnlockBanner(sources: ["claude"], what: "conversations and questions waiting on you", model: model) } else {
                Sparkline(w.map(Double.init), color: HarborColor.tasks).frame(height: 54)
                ForEach(Array(p.conversations.prefix(full ? 50 : 4))) { c in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Project.clean(c.title, limit: 90)).font(.system(size: 13, weight: .bold)).foregroundStyle(HarborColor.text).lineLimit(1)
                            Text("\(c.msgs) messages · \(ago(c.ts))" + (c.branch.map { " · \($0)" } ?? "")).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
                        }
                        Spacer()
                        if c.state == "waiting" { SignalPill("WAITING", color: HarborColor.waiting) } else if c.state == "tasks" { SignalPill("TASKS", color: HarborColor.tasks) }
                        Button("Resume") { model.resume(sessionId: c.id, cwd: c.cwd) }.buttonStyle(HarborButtonStyle(primary: false))
                        Button("Open in Claude") { model.openInClaude(desktopId: c.desktopId, cwd: c.cwd) }.buttonStyle(HarborButtonStyle(primary: false))
                    }
                    Divider().overlay(HarborColor.line)
                }
                if p.conversations.isEmpty { Text("No Claude Code conversations for this project yet.").foregroundStyle(HarborColor.textSecondary) }
            }
        }
    }
}

// MARK: health explained
struct HealthCard: View {
    let p: Project
    var body: some View {
        let parts = HarborCard.healthParts(p.boxInput), known = parts.filter { $0.known && $0.score != nil }.count
        SectionCard(title: "Health, explained") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, x in
                    let c: Color = (!x.known || x.score == nil) ? HarborColor.quiet : (x.score ?? 0) >= 0.8 ? HarborColor.dirty : (x.score ?? 0) >= 0.55 ? HarborColor.waiting : HarborColor.ci
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(x.label).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary); Spacer(); Text(x.value).font(.system(size: 12.5, weight: .bold)).foregroundStyle(c).multilineTextAlignment(.trailing) }
                        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(HarborColor.surfaceRaised); if x.known, let s = x.score { Capsule().fill(c).frame(width: g.size.width * s) } } }.frame(height: 6)
                    }
                }
                Text(HarborCard.health(p.boxInput) == nil ? "Only \(known) of \(parts.count) signals are known, which is too few for a score. Connect GitHub to add more." : "Score from the \(known) signals that are known. Grey rows are not counted.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                Text("PIPELINE").font(HarborFont.mono(10.5, weight: .bold)).foregroundStyle(HarborColor.accentText).padding(.top, 10)
                pipe("LAST COMMIT", HarborColor.quiet, p.lastCommitTs != nil ? "\(Project.clean(p.last).components(separatedBy: " · ").first ?? "") (\(ago(p.lastCommitTs)))" : "No commits found")
                pipe("LAST CONVERSATION", HarborColor.waiting, p.lastSessionTs != nil ? "\(Project.clean(p.now)) (\(ago(p.lastSessionTs)))" : "No conversations found")
                pipe("OPEN WORK", HarborColor.dirty, p.tasks > 0 ? "\(p.tasks) tasks left in Claude conversations" : "No unfinished Claude tasks")
            }
        }
    }
    private func pipe(_ t: String, _ c: Color, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(t).font(HarborFont.mono(9.5, weight: .bold)).foregroundStyle(c); Text(v).font(.system(size: 12.5)).foregroundStyle(HarborColor.text).lineLimit(3) }
    }
}
