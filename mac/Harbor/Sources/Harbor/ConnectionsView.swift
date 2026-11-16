import SwiftUI
import HarborDesign
import HarborConnectors

/// Native Connections: status of every source, test and manage actions, and which source feeds which project.
/// Keys and mapping are still edited in the setup wizard.
struct ConnectionsView: View {
    @ObservedObject var model: AppModel
    struct Source: Identifiable { let id: String, name: String, symbol: String, unlocks: [String] }
    static let sources: [Source] = [
        .init(id: "folders", name: "Project folders", symbol: "folder", unlocks: ["The project list", "Commits and weekly activity", "Uncommitted work", "Last activity times"]),
        .init(id: "claude", name: "Claude Code", symbol: "sparkles", unlocks: ["Questions Claude is waiting on", "Unfinished tasks", "Conversation counts and links"]),
        .init(id: "github", name: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", unlocks: ["Open pull requests", "CI status", "Links to the repo, Actions and PRs"]),
        .init(id: "lemonsqueezy", name: "Lemon Squeezy", symbol: "leaf", unlocks: ["MRR, subscribers and churn", "Revenue by plan", "Revenue chart"]),
        .init(id: "stripe", name: "Stripe", symbol: "creditcard", unlocks: ["MRR, subscribers and churn", "Revenue by plan", "Revenue chart"]),
        .init(id: "plausible", name: "Plausible", symbol: "chart.bar", unlocks: ["Visitors per day", "Traffic sources", "Bounce rate and visit length"]),
        .init(id: "ga", name: "Google Analytics", symbol: "chart.line.uptrend.xyaxis", unlocks: ["Visitors per day", "Traffic sources", "Bounce rate and visit length"]),
    ]
    private var connected: Int { Self.sources.filter { model.sourceInfo[$0.id]?.status == "connected" }.count }
    private var boxes: [Project] { model.projects.filter { !model.hidden.contains($0.id) && !model.removed.contains($0.id) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("KEYS STAY IN YOUR KEYCHAIN").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary)
                    Text("Connections").font(HarborFont.display(28)).foregroundStyle(HarborColor.text)
                }
                progress
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 420), spacing: 18, alignment: .top)], alignment: .leading, spacing: 30) {
                    ForEach(Self.sources) { sourceCard($0) }
                }.padding(.top, 14)
                mapping
            }.padding(.horizontal, 24).padding(.top, 62).padding(.bottom, 28)
        }
        .background(HarborColor.canvas.ignoresSafeArea())
    }

    private var progress: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 2) { Text("CONNECTED").font(HarborFont.mono(10.5)).foregroundStyle(HarborColor.textSecondary); Text("\(connected) of \(Self.sources.count)").font(HarborFont.display(24)).foregroundStyle(HarborColor.text) }
            GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(HarborColor.surfaceRaised); Capsule().fill(HarborColor.accent).frame(width: g.size.width * CGFloat(connected) / CGFloat(Self.sources.count)) } }.frame(height: 10)
            Button("Setup wizard") { model.openWizard("welcome") }.buttonStyle(HarborButtonStyle(primary: false))
            Button(model.scanning ? "Refreshing…" : "Refresh now") { model.rescan(); model.refreshMetrics() }.buttonStyle(HarborButtonStyle()).disabled(model.scanning)
        }.padding(.horizontal, 18).padding(.vertical, 12)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HarborColor.line))
    }

    private func sourceCard(_ s: Source) -> some View {
        let info = model.sourceInfo[s.id], ok = info?.status == "connected", bad = info?.status == "error"
        let color: Color = ok ? HarborColor.dirty : bad ? HarborColor.ci : HarborColor.quiet
        let hex = HarborColor.appHex[(Self.sources.firstIndex { $0.id == s.id } ?? 0) % HarborColor.appHex.count]
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) { Circle().fill(color).frame(width: 8, height: 8); Text((ok ? "Connected" : bad ? "Problem" : "Not connected").uppercased()).font(HarborFont.mono(10.5, weight: .bold)).foregroundStyle(color) }.padding(.trailing, 56)
            Text(s.name).font(HarborFont.display(19)).foregroundStyle(HarborColor.text).padding(.trailing, 56)
            Text(s.unlocks.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let d = info?.detail { Text(d).font(.system(size: 12)).foregroundStyle(HarborColor.text).fixedSize(horizontal: false, vertical: true) }
            if let t = model.testResults[s.id] { Text(t.message).font(.system(size: 12, weight: .semibold)).foregroundStyle(t.ok ? HarborColor.dirty : HarborColor.ci).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Spacer()
                if ok || bad { Button("Test") { model.testSource(s.id) }.buttonStyle(HarborButtonStyle(primary: false)) }
                Button(ok ? "Manage" : "Set up") { model.openWizard(s.id) }.buttonStyle(HarborButtonStyle(primary: !ok))
            }
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 13).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
        .overlay(alignment: .topTrailing) {
            let c = Color(boxHex: hex)
            RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LinearGradient(colors: [c, c.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 50, height: 50)
                .overlay(Image(systemName: s.symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(AppColor.glyphIsDark(on: hex) ? Color(boxHex: 0x241812) : .white)).offset(x: -14, y: -16).accessibilityHidden(true)
        }
    }

    private var mapping: some View {
        SectionCard(title: "Which source feeds which project", trailing: "Edit the details in the wizard's Projects step.") {
            VStack(spacing: 0) {
                HStack { header("PROJECT", 170); header("REPO", nil); header("REVENUE", nil); header("TRAFFIC", nil) }.padding(.bottom, 6)
                ForEach(Array(boxes.prefix(60).enumerated()), id: \.element.id) { i, p in
                    let m = model.mapping[p.id] ?? ProjectMapping(), live = model.metrics[p.id]
                    HStack {
                        Text(p.name).font(.system(size: 12.5, weight: .bold)).foregroundStyle(HarborColor.text).frame(width: 170, alignment: .leading).lineLimit(1)
                        cell((m.repo?.isEmpty == false ? m.repo : p.repo) ?? "No repo found", warn: (m.repo?.isEmpty != false) && p.repo == nil)
                        cell(source(m.revenue, m.revenueRef, live: live?.revenue != nil), warn: false)
                        cell(source(m.traffic, m.trafficRef, live: live?.traffic != nil), warn: false)
                    }.padding(.vertical, 5)
                    if i < min(boxes.count, 60) - 1 { Divider().overlay(HarborColor.line) }
                }
                if boxes.isEmpty { Text("No projects to map yet.").foregroundStyle(HarborColor.textSecondary) }
            }
            Button("Edit project mapping") { model.openWizard("projects") }.buttonStyle(HarborButtonStyle())
        }
    }
    private func header(_ t: String, _ w: CGFloat?) -> some View { Text(t).font(HarborFont.mono(10)).foregroundStyle(HarborColor.textSecondary).frame(width: w, alignment: .leading).frame(maxWidth: w == nil ? .infinity : nil, alignment: .leading) }
    private func cell(_ t: String, warn: Bool) -> some View { Text(t).font(.system(size: 12.5)).foregroundStyle(warn ? HarborColor.waiting : HarborColor.text).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1) }
    private func source(_ id: String?, _ ref: String?, live: Bool) -> String {
        guard let id, !id.isEmpty else { return "Not set up" }
        return (sourceNames[id] ?? id) + ((ref?.isEmpty == false) ? " · \(ref!)" : "") + (live ? " · live" : "")
    }
}
