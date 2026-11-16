import SwiftUI
import HarborDesign
import HarborConnectors

/// The native app dashboard: header with tabs, the tab's content, and "Health, explained" on the right.
struct DashboardView: View {
    @ObservedObject var model: AppModel
    let p: Project
    @State private var editing: Project?
    var body: some View {
        let f = Facts(p, model: model)
        GeometryReader { geo in
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    header(f)
                    if model.dashTab.isDocument { content(f).padding(.horizontal, 24).padding(.bottom, 20) }
                    else { ScrollView { content(f).padding(.horizontal, 24).padding(.bottom, 28) } }
                }.frame(minWidth: 0, maxWidth: .infinity)
                if geo.size.width > 960 { ScrollView { TasksView(p: p, model: model, panel: true).padding(14).padding(.top, 44) }.frame(width: 340).background(HarborColor.surface.opacity(0.4)).overlay(alignment: .leading) { Rectangle().fill(HarborColor.line).frame(width: 1) } }
            }
        }
        .sheet(item: $editing) { EditAppSheet(model: model, project: $0) }
        .background(HarborColor.canvas.ignoresSafeArea())
    }

    private func header(_ f: Facts) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Button { model.closeDashboard() } label: { Label("Apps", systemImage: "chevron.left").font(.system(size: 13, weight: .semibold)) }.buttonStyle(.plain).foregroundStyle(HarborColor.accentText)
                AppIconTile(id: p.id, symbol: p.card.symbol, size: 48)
                Text(p.name).font(HarborFont.display(26)).foregroundStyle(HarborColor.text).lineLimit(1).layoutPriority(1)
                Menu {
                    ForEach(AppModel.stages, id: \.self) { st in Button(st.capitalized) { model.lifecycle[p.id] = st } }
                } label: { SignalPill(model.stage(of: p).capitalized, color: HarborColor.waiting) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Change the stage")
                Button { editing = p } label: { Image(systemName: "pencil").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30) }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary).help("Rename or change icon")
                Spacer(minLength: 0)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { tabs; Spacer(minLength: 0); actions(f) }
                VStack(alignment: .leading, spacing: 10) { tabs; HStack(spacing: 10) { actions(f); Spacer(minLength: 0) } }
            }
        }.padding(.horizontal, 24).padding(.top, 58).padding(.bottom, 14)
    }

    /// Metrics tabs, then the three documents of the app (change log, product doc, founder's pitch) as their own group so they are never scrolled out of sight.
    private static let docTabs: [DashTab] = [.changelog, .product, .pitch]
    private func group(_ list: [DashTab]) -> some View { Segmented(items: list.map { ($0.title, $0) }, selection: $model.dashTab) }
    private var tabs: some View {
        let main = DashTab.allCases.filter { !Self.docTabs.contains($0) }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { group(main); group(Self.docTabs) }
            VStack(alignment: .leading, spacing: 8) { ScrollView(.horizontal, showsIndicators: false) { group(main) }; group(Self.docTabs) }
        }
    }
    private func actions(_ f: Facts) -> some View {
        HStack(spacing: 10) {
            LinkButton(title: "Open site", url: f.deployURL)
            LinkButton(title: "GitHub", url: f.repoURL)
            Button("Connections") { model.section = .connections }.buttonStyle(HarborButtonStyle(primary: false))
            if let c = p.conversations.first { Button("Open in Claude") { model.openInClaude(desktopId: c.desktopId, cwd: c.cwd) }.buttonStyle(HarborButtonStyle()) }
        }.lineLimit(1).fixedSize()
    }

    @ViewBuilder private func content(_ f: Facts) -> some View {
        switch model.dashTab {
        case .overview: overview(f)
        case .code: VStack(spacing: 16) { CodeCard(f: f); GrowthChart(f: f) }
        case .revenue: VStack(spacing: 16) { RevenueCard(f: f, model: model); GrowthChart(f: f) }
        case .traffic: VStack(spacing: 16) { TrafficCard(f: f, model: model); GrowthChart(f: f) }
        case .conversations: ConversationsCard(f: f, model: model, full: true)
        case .tasks: TasksView(p: p, model: model)
        case .marketing: TasksView(p: p, model: model, area: "marketing")
        case .changelog: ChangelogTab(p: p, model: model)
        case .product: AppDocTab(p: p, kind: .product)
        case .pitch: AppDocTab(p: p, kind: .pitch)
        }
    }

    private func overview(_ f: Facts) -> some View {
        let h = HarborCard.health(p.boxInput), w = p.weeklyConvos ?? [], wc = p.weeklyCommits ?? []
        let mineOpen = model.nodes.filter { $0.projectId == p.id && ($0.area ?? "").isEmpty && $0.kind == "task" && $0.status != "done" }.count
        func change(_ a: [Int]) -> String { a.count >= 2 ? { let d = a[a.count - 1] - a[a.count - 2]; return "\(d >= 0 ? "+" : "")\(d) vs last week" }() : "" }
        return VStack(spacing: 16) {
            HStack(spacing: 18) {
                HealthRing(h)
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.gist.isEmpty ? "No summary yet." : Project.clean(p.gist, limit: 400)).font(.system(size: 14)).foregroundStyle(HarborColor.text)
                    Text([p.lastActivityTs.map { "Last activity \(ago($0))" } ?? "No activity found", p.lastCommitTs.map { "last commit \(ago($0))" }, p.lastSessionTs.map { "last conversation \(ago($0))" }].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                }
                Spacer(minLength: 0)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous)).overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
            AttentionCard(f: f, model: model)
            HealthCard(p: p)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
                kpi("Commits, 30d", (p.hasRepo ?? true) ? "\(p.commits30d)" : "No git", (p.hasRepo ?? true) ? change(wc) : "", w: wc, tint: HarborColor.pr)
                kpi("Conversations, 30d", f.claudeConnected ? "\(p.sessions30d)" : "Connect", f.claudeConnected ? change(w) : "Claude Code", w: w, tint: HarborColor.tasks)
                kpi("Open tasks", "\(p.tasks + mineOpen)", mineOpen > 0 ? "\(mineOpen) yours" : "", w: [], tint: HarborColor.tasks)
                kpi("MRR", f.revenue.map { "\(currency($0.currency))\(whole($0.mrr))" } ?? "Connect", f.revenue != nil ? "live" : "Stripe or Lemon Squeezy", w: f.revenue?.weeklyRevenue.map { Int($0) } ?? [], tint: HarborColor.waiting)
                kpi("Visitors / day", f.traffic.map { whole($0.visitorsPerDay) } ?? "Connect", f.traffic != nil ? "live" : "Plausible or Google Analytics", w: f.traffic?.weeklyVisitorsPerDay.map { Int($0) } ?? [], tint: HarborColor.dirty)
            }
            GrowthChart(f: f)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 16, alignment: .top)], spacing: 16) {
                CodeCard(f: f); RevenueCard(f: f, model: model); TrafficCard(f: f, model: model); ConversationsCard(f: f, model: model)
            }
        }
    }

    private func kpi(_ label: String, _ value: String, _ note: String, w: [Int], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(HarborFont.mono(10)).foregroundStyle(HarborColor.textSecondary)
            Text(value).font(HarborFont.display(value == "Connect" || value == "No git" ? 18 : 26)).foregroundStyle(value == "Connect" ? HarborColor.accentText : HarborColor.text).lineLimit(1).minimumScaleFactor(0.6)
            if !w.isEmpty { Sparkline(w.map(Double.init), color: tint).frame(height: 24) }
            Text(note).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary).lineLimit(1)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(HarborColor.line))
    }
}
