import SwiftUI
import HarborSync
import HarborDesign

struct ProjectDetailView: View {
    @ObservedObject var store: PhoneStore
    let id: String
    @State private var tab: Tab = .overview
    @State private var question: QuestionSnapshot?
    enum Tab: String, CaseIterable { case overview = "Overview", code = "Code", revenue = "Revenue", traffic = "Traffic", chats = "Chats", tasks = "Tasks", changelog = "Change log", product = "Product doc", pitch = "Founder's pitch" }

    var body: some View {
        Group {
            if let p = store.project(id) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header(p)
                        TabBar(tab: $tab)
                        switch tab {
                        case .overview: overview(p)
                        case .code: code(p)
                        case .revenue: revenue(p)
                        case .traffic: traffic(p)
                        case .chats: chats(p)
                        case .tasks: tasks(p)
                        case .changelog: ChangeLogPane(docs: store.appDocs(p.id), app: p.name)
                        case .product: DocPane(kind: .product, docs: store.appDocs(p.id), app: p.name)
                        case .pitch: DocPane(kind: .pitch, docs: store.appDocs(p.id), app: p.name)
                        }
                    }.padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
                }
                .navigationTitle(p.name)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .sheet(item: $question) { QuestionSheet(q: $0, project: p.name) }
            } else {
                Text("This project is no longer on your Mac.").foregroundStyle(Brand.mute)
            }
        }.background(Brand.bg)
    }

    // ---- header ----
    private func header(_ p: ProjectSnapshot) -> some View {
        let m = p.card, c = Color(boxHex: AppColor.hex(for: p.id))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                AppIconTile(id: p.id, symbol: m.symbol, size: 60)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) { Circle().fill(m.state.color).frame(width: 8, height: 8); Text(m.state.label.uppercased()).font(HarborFont.mono(11, weight: .bold)).foregroundStyle(m.state.color).lineLimit(1) }
                    Text(p.name).font(HarborFont.display(26)).foregroundStyle(Brand.fg).lineLimit(2)
                    Text(m.subtitle).font(.system(size: 12.5)).foregroundStyle(Brand.mute).lineLimit(1)
                }
                Spacer(minLength: 0)
                HealthRing(m.health, size: 56)
            }
            KPIStrip(m.kpis)
            nextPill(p)
            HStack { Sparkline(m.spark, color: c).frame(width: 110, height: 26); Text("Chats, last 12 weeks").font(.system(size: 11.5)).foregroundStyle(Brand.mute); Spacer() }
        }
        .padding(16).background(Brand.panel, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(Brand.line))
    }

    /// The single next thing to do, in the same order the Mac ranks it.
    private func nextPill(_ p: ProjectSnapshot) -> some View {
        let (text, symbol): (String, String) = p.claudeQuestions > 0 ? ("Next: answer Claude", "bubble.left.fill") : p.ci == "fail" ? ("Next: fix the failing build", "bolt.fill")
            : (p.prs ?? 0) > 0 ? ("Next: review pull requests", "arrow.triangle.pull") : p.tasks > 0 ? ("Next: finish open tasks", "checklist") : ("Nothing is waiting on you", "checkmark.seal")
        let tint: Color = p.claudeQuestions > 0 ? Brand.waiting : p.ci == "fail" ? Brand.ci : (p.prs ?? 0) > 0 ? Brand.pr : p.tasks > 0 ? Brand.tasks : Brand.dirty
        return HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.system(size: 15, weight: .bold)).foregroundStyle(Brand.fg)
            Spacer()
        }.padding(.horizontal, 14).frame(minHeight: 44).background(tint.opacity(0.14), in: Capsule())
    }

    // ---- tabs ----
    @ViewBuilder private func overview(_ p: ProjectSnapshot) -> some View {
        let parts = HarborCard.healthParts(p.boxInput)
        timeline(p)
        if let s = p.card.shipped {
            Card {
                SectionLabel("Latest shipped")
                HStack(spacing: 8) {
                    Image(systemName: s.kind == .feature ? "sparkles" : s.kind == .fix ? "ladybug" : s.kind == .release ? "tag" : "pencil").foregroundStyle(s.kind == .feature ? Brand.accentText : s.kind == .fix ? Brand.dirty : Brand.mute)
                    Text(s.text).font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.fg)
                    Spacer(); Text(s.age).font(.footnote).foregroundStyle(Brand.mute)
                }
            }
        }
        Card {
            Text(p.gist.isEmpty ? "No summary yet." : p.gist).foregroundStyle(Brand.fg)
            if !p.now.isEmpty || !p.next.isEmpty {
                Divider().overlay(Brand.line)
                if !p.now.isEmpty { labeled("Now", p.now) }
                if !p.next.isEmpty { labeled("Next", p.next) }
            }
        }
        Card {
            SectionLabel("Health, explained")
            ForEach(Array(parts.enumerated()), id: \.offset) { _, x in
                let c: Color = (!x.known || x.score == nil) ? Brand.mute : (x.score ?? 0) >= 0.8 ? Brand.dirty : (x.score ?? 0) >= 0.55 ? Brand.waiting : Brand.ci
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text(x.label).font(.system(size: 13)).foregroundStyle(Brand.mute); Spacer(); Text(x.value).font(.system(size: 13, weight: .bold)).foregroundStyle(c).multilineTextAlignment(.trailing) }
                    GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Brand.panel2); if x.known, let sc = x.score { Capsule().fill(c).frame(width: g.size.width * sc) } } }.frame(height: 6)
                }
            }
        }
    }

    /// Open loops as a timeline, like the Mac's inspector: each row says what, how long, and opens detail when there is some.
    @ViewBuilder private func timeline(_ p: ProjectSnapshot) -> some View {
        let rows = loops(p)
        Card {
            SectionLabel("Needs you")
            if rows.isEmpty { Label("Nothing is waiting.", systemImage: "checkmark.seal").foregroundStyle(Brand.dirty) }
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                let row = HStack(spacing: 12) {
                    Image(systemName: r.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(r.color).frame(width: 40, height: 40).background(r.color.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 2) { Text(r.title).font(.system(size: 15, weight: .bold)).foregroundStyle(Brand.fg).multilineTextAlignment(.leading); if !r.sub.isEmpty { Text(r.sub).font(.system(size: 13)).foregroundStyle(Brand.mute).lineLimit(2).multilineTextAlignment(.leading) } }
                    Spacer(minLength: 0)
                    if r.question != nil { Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Brand.mute) }
                }.frame(minHeight: 44)
                if let q = r.question { Button { question = q } label: { row }.buttonStyle(.plain) } else { row }
                if i < rows.count - 1 { Divider().overlay(Brand.line) }
            }
        }
    }
    private struct Loop { var symbol: String, color: Color, title: String, sub: String = "", question: QuestionSnapshot? = nil }
    private func loops(_ p: ProjectSnapshot) -> [Loop] {
        var out: [Loop] = p.questions.map { Loop(symbol: "bubble.left.fill", color: Brand.waiting, title: "Claude is waiting \(relative($0.askedAt))", sub: $0.text ?? "Open on your Mac to read it.", question: $0) }
        if p.ci == "fail" { out.append(Loop(symbol: "bolt.fill", color: Brand.ci, title: "CI is failing")) }
        if let n = p.prs, n > 0 { out.append(Loop(symbol: "arrow.triangle.pull", color: Brand.pr, title: n == 1 ? "1 open pull request" : "\(n) open pull requests")) }
        if p.tasks > 0 { out.append(Loop(symbol: "checklist", color: Brand.tasks, title: p.tasks == 1 ? "1 unfinished task" : "\(p.tasks) unfinished tasks")) }
        if p.dirty { out.append(Loop(symbol: "pencil", color: Brand.dirty, title: "Uncommitted work")) }
        return out
    }

    @ViewBuilder private func code(_ p: ProjectSnapshot) -> some View {
        Card {
            HStack { Stat(label: "Commits, 30d", value: "\(p.commits30d)"); Stat(label: "Merged, 30d", value: "\(p.merged30d)") }
            HStack { Stat(label: "Claude sessions", value: "\(p.sessions30d)"); Stat(label: "Open PRs", value: p.prs.map(String.init) ?? "Not connected", tint: p.prs == nil ? Brand.mute : Brand.fg) }
            HStack {
                Stat(label: "CI", value: ["ok": "Passing", "fail": "Failing", "none": "No runs", "unknown": "Not connected"][p.ci] ?? p.ci, tint: p.ci == "fail" ? Brand.ci : p.ci == "ok" ? Brand.dirty : Brand.mute)
                Stat(label: "Working tree", value: p.dirty ? "Uncommitted" : "Clean", tint: p.dirty ? Brand.dirty : Brand.fg)
            }
            Stat(label: "Quiet for", value: p.staleDays == 0 ? "Active today" : "\(p.staleDays) days")
        }
    }

    @ViewBuilder private func revenue(_ p: ProjectSnapshot) -> some View {
        if let r = p.revenue {
            Card {
                Stat(label: "MRR", value: money(r.mrr, r.currency), tint: Brand.accentText)
                Bars(values: r.weeklyRevenue)
                SectionLabel("Last 12 weeks")
            }
            Card {
                HStack { Stat(label: "Subscribers", value: "\(r.subscribers)"); Stat(label: "New, 30d", value: "\(r.newCustomers30d)") }
                HStack { Stat(label: "Churned, 30d", value: "\(r.churned30d)"); Stat(label: "Refunds, 30d", value: money(r.refunds30d, r.currency)) }
            }
            if !r.plans.isEmpty {
                Card {
                    SectionLabel("Plans")
                    ForEach(r.plans, id: \.name) { pl in HStack { Text(pl.name); Spacer(); Text(money(pl.mrr, r.currency)).monospacedDigit() }.foregroundStyle(Brand.fg) }
                }
            }
        } else { NotConnected(what: "revenue") }
    }

    @ViewBuilder private func traffic(_ p: ProjectSnapshot) -> some View {
        if let t = p.traffic {
            Card {
                Stat(label: "Visitors per day", value: t.visitorsPerDay.formatted(.number.precision(.fractionLength(0))), tint: Brand.accentText)
                Bars(values: t.weeklyVisitorsPerDay)
                SectionLabel("Last 12 weeks")
            }
            Card {
                HStack { Stat(label: "Visitors, 30d", value: t.visitors30d.formatted()); Stat(label: "Bounce", value: t.bounceRate.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "n/a") }
                if let s = t.avgVisitSeconds { Stat(label: "Average visit", value: "\(Int(s) / 60)m \(Int(s) % 60)s") }
            }
            if !t.sources.isEmpty {
                Card {
                    SectionLabel("Top sources")
                    ForEach(t.sources, id: \.name) { s in HStack { Text(s.name); Spacer(); Text(s.share.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit() }.foregroundStyle(Brand.fg) }
                }
            }
        } else { NotConnected(what: "traffic") }
    }

    @ViewBuilder private func chats(_ p: ProjectSnapshot) -> some View {
        if p.conversations.isEmpty { Card { Text("No Claude conversations for this project yet.").foregroundStyle(Brand.mute) } }
        ForEach(p.conversations, id: \.id) { c in
            Card {
                HStack {
                    Text(c.title).font(.headline).foregroundStyle(Brand.fg)
                    Spacer()
                    if c.state == "waiting" { Chip(text: "WAITING", color: Brand.waiting) } else if c.state == "tasks" { Chip(text: "TASKS", color: Brand.tasks) }
                }
                Text("\(c.messageCount) messages · \(relative(c.updatedAt))").font(.footnote).foregroundStyle(Brand.mute)
            }
        }
    }

    @ViewBuilder private func tasks(_ p: ProjectSnapshot) -> some View { TasksPanel(store: store, project: p) }

    private func labeled(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) { SectionLabel(k).frame(width: 48, alignment: .leading); Text(v).foregroundStyle(Brand.fg) }
    }
}

extension QuestionSnapshot: Identifiable {}

struct TabBar: View {
    @Binding var tab: ProjectDetailView.Tab
    /// The app's three documents sit on their own row so they are never scrolled out of sight.
    private static let docTabs: [ProjectDetailView.Tab] = [.changelog, .product, .pitch]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row(ProjectDetailView.Tab.allCases.filter { !Self.docTabs.contains($0) })
            row(Self.docTabs)
        }
    }
    private func row(_ tabs: [ProjectDetailView.Tab]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tabs, id: \.self) { t in
                    Button { tab = t } label: {
                        Text(t.rawValue).font(.system(size: 14, weight: .bold)).lineLimit(1)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(tab == t ? Brand.accent : Brand.panel, in: Capsule())
                            .overlay(Capsule().stroke(tab == t ? .clear : Brand.line))
                            .foregroundStyle(tab == t ? Brand.onAccent : Brand.mute)
                    }.buttonStyle(.plain).accessibilityAddTraits(tab == t ? .isSelected : [])
                }
            }
        }
    }
}

struct NotConnected: View {
    let what: String
    var body: some View {
        Card {
            Label("No \(what) connected", systemImage: "link.badge.plus").font(.headline).foregroundStyle(Brand.fg)
            Text("Connect a \(what) source in Harbor on your Mac (Connections). It will show up here after the next sync.").foregroundStyle(Brand.mute)
        }
    }
}

struct QuestionSheet: View {
    let q: QuestionSnapshot; let project: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel("\(project)\(q.branch.map { " · \($0)" } ?? "")")
                    Text(q.title).font(.title3.weight(.bold)).foregroundStyle(Brand.fg)
                    Text(relative(q.askedAt)).font(.footnote).foregroundStyle(Brand.mute)
                    Text(q.text ?? "The text of this question is not sent to your phone. Open Harbor on your Mac to read it.").foregroundStyle(Brand.fg)
                    Text("To answer, resume this conversation on your Mac.").font(.footnote).foregroundStyle(Brand.mute).padding(.top, 8)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Brand.bg).navigationTitle("Question")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.presentationDetents([.medium, .large])
    }
}
