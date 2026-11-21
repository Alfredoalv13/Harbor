import SwiftUI
import HarborDesign

struct HarborButtonStyle: ButtonStyle {
    var primary = true
    func makeBody(configuration: Configuration) -> some View { StyledLabel(configuration: configuration, primary: primary) }
    private struct StyledLabel: View {
        let configuration: Configuration; let primary: Bool
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label.font(.system(size: 13.5, weight: .bold)).padding(.horizontal, 16).padding(.vertical, 9)
                .foregroundStyle(primary ? HarborColor.onAccent : HarborColor.text)
                .background(primary ? HarborColor.accent : HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: HarborRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: HarborRadius.control, style: .continuous).stroke(primary ? .clear : HarborColor.line))
                .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.85 : 1)
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
    }
}

/// The native Home screen: pulse, the lifted open loop, compare or shipped, then the boxes.
struct HomeView: View {
    @ObservedObject var model: AppModel
    private var focus: Bool { model.sidebarMode == .hidden }
    private var boxes: [Project] {
        model.projects.filter { !model.hidden.contains($0.id) && !model.removed.contains($0.id) }
            .sorted { (HarborCard.needsScore($0.boxInput), HarborCard.momentum($0.boxInput)) > (HarborCard.needsScore($1.boxInput), HarborCard.momentum($1.boxInput)) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                OnboardingChip(model: model, onboarding: model.onboarding)
                if model.projects.isEmpty { empty } else {
                    PulseStrip(boxes: boxes, model: model)
                    if !focus { HStack(alignment: .top, spacing: 18) { LiftedCard(boxes: boxes, model: model).frame(maxWidth: 430); CompareCard(boxes: boxes, model: model) }.frame(height: 300) }
                    boxesSection
                }
            }
            .padding(.horizontal, 24).padding(.top, 62).padding(.bottom, 28)
        }
        .background(HarborColor.canvas.ignoresSafeArea())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month().day()).uppercased()).font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary)
            Text("Home").font(HarborFont.display(28)).foregroundStyle(HarborColor.text)
        }
    }
    private var empty: some View {
        Card { VStack(alignment: .leading, spacing: 10) {
            Text("No boxes yet").font(HarborFont.display(20)).foregroundStyle(HarborColor.text)
            Text("Choose your project folder and Harbor will scan it.").foregroundStyle(HarborColor.textSecondary)
            Button("Open setup") { model.go(.connections) }.buttonStyle(HarborButtonStyle())
        } }.frame(height: 160)
    }
    private var boxesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text(focus ? "Focus: your boxes" : "Your boxes").font(HarborFont.display(19)).foregroundStyle(HarborColor.text); Spacer()
                if !focus { Button("See all \(boxes.count)") { model.go(.apps) }.buttonStyle(.plain).font(HarborFont.mono(12)).foregroundStyle(HarborColor.accentText) } }
            let shown = focus ? boxes : Array(boxes.prefix(6))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: focus ? 270 : 300, maximum: 440), spacing: 18, alignment: .top)], alignment: .leading, spacing: 30) {
                ForEach(shown) { p in
                    Button { model.openDashboard(p.id) } label: { HarborCardView(p.card) }.buttonStyle(.plain)
                }
            }.padding(.top, 16)
        }
    }
}

struct PulseStrip: View {
    let boxes: [Project]; @ObservedObject var model: AppModel
    var body: some View {
        let asks = boxes.reduce(0) { $0 + $1.claude }, askBoxes = boxes.filter { $0.claude > 0 }.count, prs = boxes.reduce(0) { $0 + ($1.prs ?? 0) }
        let wk = boxes.reduce(0) { $0 + ($1.weeklyCommits?.last ?? 0) }, ch = boxes.reduce(0) { $0 + ($1.weeklyConvos?.last ?? 0) }
        let mrr = boxes.compactMap(\.mrr), vis = boxes.compactMap(\.visitors)
        HStack(spacing: 0) {
            cell("Needs you", asks == 0 ? "All clear" : "\(asks) ask\(asks == 1 ? "" : "s")", "in \(askBoxes) box\(askBoxes == 1 ? "" : "es") · \(prs) PR\(prs == 1 ? "" : "s")", nil)
            Divider()
            cell("This week", "\(wk) commits", "\(ch) chats", nil)
            Divider()
            cell("Revenue", mrr.isEmpty ? "Connect" : "$\(mrr.reduce(0, +).formatted())", mrr.isEmpty ? "Stripe or Lemon Squeezy" : "MRR across \(mrr.count) box\(mrr.count == 1 ? "" : "es")", mrr.isEmpty ? { model.go(.connections) } : nil)
            Divider()
            cell("Visitors", vis.isEmpty ? "Connect" : "\(vis.reduce(0, +).formatted()) / day", vis.isEmpty ? "Plausible or Google Analytics" : "across \(vis.count) box\(vis.count == 1 ? "" : "es")", vis.isEmpty ? { model.go(.connections) } : nil)
        }
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HarborColor.line))
    }
    private func cell(_ label: String, _ value: String, _ caption: String, _ connect: (() -> Void)?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(HarborFont.mono(10.5)).foregroundStyle(HarborColor.textSecondary)
            if let connect {
                Button(action: connect) { Text(value).font(.system(size: 14, weight: .bold)).foregroundStyle(HarborColor.accentText).padding(.horizontal, 10).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(HarborColor.line, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))) }.buttonStyle(.plain)
            } else { Text(value).font(HarborFont.display(24)).foregroundStyle(HarborColor.text).lineLimit(1).minimumScaleFactor(0.7) }
            Text(caption).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary).lineLimit(1)
        }.padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LiftedCard: View {
    let boxes: [Project]; @ObservedObject var model: AppModel
    var body: some View {
        if let p = boxes.first(where: { HarborCard.state($0.boxInput).isLifted }) {
            let m = p.card, next = boxes.filter { HarborCard.state($0.boxInput).isLifted && $0.id != p.id }.prefix(3)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    AppIconTile(id: m.id, symbol: m.symbol, size: 62)
                    VStack(alignment: .leading, spacing: 2) { Text("LIFTED · NEEDS YOU FIRST").font(HarborFont.mono(10.5, weight: .bold)).foregroundStyle(HarborColor.accentText); Text(m.name).font(HarborFont.display(24)).foregroundStyle(HarborColor.text).lineLimit(1) }
                }
                HStack(spacing: 6) { ForEach(Array(m.chips.enumerated()), id: \.offset) { _, c in SignalPill(c.text, color: c.kind.color) } }
                if let q = m.question {
                    HStack(alignment: .top, spacing: 10) {
                        Rectangle().fill(HarborColor.waiting).frame(width: 3)
                        VStack(alignment: .leading, spacing: 2) { Text("CLAUDE IS WAITING").font(HarborFont.mono(10, weight: .bold)).foregroundStyle(HarborColor.waiting); Text(q).font(.system(size: 13.5)).foregroundStyle(HarborColor.text).lineLimit(3) }
                    }.fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    if let q = p.questions.first { Button { model.resume(sessionId: q.sessionId, cwd: q.cwd) } label: { Label("Resume in Claude Code", systemImage: "arrow.right") }.buttonStyle(HarborButtonStyle()) }
                    Button("Open dashboard") { model.openDashboard(p.id) }.buttonStyle(HarborButtonStyle(primary: false))
                }
                Spacer(minLength: 0)
                if !next.isEmpty {
                    HStack(spacing: 8) { Text("Next in line").font(.system(size: 12, weight: .semibold)).foregroundStyle(HarborColor.textSecondary)
                        ForEach(Array(next)) { n in Button { model.openDashboard(n.id) } label: { HStack(spacing: 5) { AppIconTile(id: n.id, symbol: n.card.symbol, size: 24); Text(HarborCard.state(n.boxInput).label.replacingOccurrences(of: "Needs you · ", with: "")).font(.system(size: 12, weight: .semibold)).foregroundStyle(HarborColor.textSecondary) } }.buttonStyle(.plain) } }
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
            .overlay(alignment: .top) { UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6).fill(HarborColor.accent).frame(height: 6).padding(.horizontal, 18) }
            .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
            .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
        } else {
            Card { VStack(alignment: .leading, spacing: 8) { Image(systemName: "checkmark.seal").font(.system(size: 34)).foregroundStyle(HarborColor.dirty); Text("All clear").font(HarborFont.display(24)).foregroundStyle(HarborColor.text); Text("No agent is waiting and nothing is failing.").foregroundStyle(HarborColor.textSecondary) } }
        }
    }
}

struct CompareCard: View {
    let boxes: [Project]; @ObservedObject var model: AppModel
    private var series: [Project] {
        let pick: (Project) -> Int = { p in model.homeMetric == .chats ? (p.weeklyConvos ?? []).reduce(0, +) : (p.weeklyCommits ?? []).reduce(0, +) }
        return Array(boxes.sorted { pick($0) > pick($1) }.filter { pick($0) > 0 }.prefix(5))
    }
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Segmented(items: [("Compare", HomeTab.compare), ("Shipped", .shipped)], selection: $model.homeTab)
                    Spacer()
                    if model.homeTab == .compare {
                        IconSegmented(items: [("list.bullet", HomeCompare.board, "Board"), ("chart.xyaxis.line", .lines, "Lines")], selection: $model.homeCompare)
                        Segmented(items: [("Chats", HomeMetric.chats), ("Commits", .commits)], selection: $model.homeMetric, compact: true)
                    }
                }
                if model.homeTab == .shipped { ShippedList(boxes: boxes, model: model) }
                else if series.isEmpty { Text("No activity in the last 12 weeks.").foregroundStyle(HarborColor.textSecondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else if model.homeCompare == .board { BoardList(series: series, metric: model.homeMetric, model: model) }
                else { LinesChart(series: series, metric: model.homeMetric) }
            }
        }
    }
}

struct Segmented<T: Hashable>: View {
    let items: [(String, T)]; @Binding var selection: T; var compact = false
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                Button { selection = it.1 } label: {
                    Text(it.0).font(.system(size: compact ? 11.5 : 12.5, weight: .bold)).padding(.horizontal, compact ? 10 : 14).padding(.vertical, compact ? 5 : 7)
                        .foregroundStyle(selection == it.1 ? (compact ? HarborColor.onAccent : HarborColor.text) : HarborColor.textSecondary)
                        .background(selection == it.1 ? (compact ? HarborColor.accent : HarborColor.surface) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(selection == it.1 && !compact ? HarborColor.line : .clear))
                }.buttonStyle(.plain).accessibilityAddTraits(selection == it.1 ? .isSelected : [])
            }
        }.padding(3).background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HarborColor.line))
    }
}
struct IconSegmented<T: Hashable>: View {
    let items: [(String, T, String)]; @Binding var selection: T
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                Button { selection = it.1 } label: { Image(systemName: it.0).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 24).foregroundStyle(selection == it.1 ? HarborColor.onAccent : HarborColor.textSecondary)
                    .background(selection == it.1 ? HarborColor.accent : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous)) }
                    .buttonStyle(.plain).help(it.2).accessibilityLabel(it.2).accessibilityAddTraits(selection == it.1 ? .isSelected : [])
            }
        }.padding(3).background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(HarborColor.line))
    }
}

func weekly(_ p: Project, _ m: HomeMetric) -> [Int] { (m == .chats ? p.weeklyConvos : p.weeklyCommits) ?? [] }

struct BoardList: View {
    let series: [Project]; let metric: HomeMetric; @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(series.enumerated()), id: \.element.id) { i, p in
                let w = weekly(p, metric), recent = w.suffix(4).reduce(0, +), prior = w.dropLast(4).suffix(4).reduce(0, +)
                let c = Color(boxHex: AppColor.hex(for: p.id))
                Button { model.openDashboard(p.id) } label: {
                    HStack(spacing: 12) {
                        AppIconTile(id: p.id, symbol: p.card.symbol, size: 30)
                        Text(p.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(HarborColor.text).lineLimit(1).frame(width: 130, alignment: .leading)
                        Sparkline(w.map(Double.init), color: c).frame(height: 30)
                        Text("\(recent)").font(HarborFont.mono(13, weight: .bold)).foregroundStyle(HarborColor.text).frame(width: 44, alignment: .trailing)
                        DeltaPill(recent: recent, prior: prior).frame(width: 58)
                    }.padding(.vertical, 4).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if i < series.count - 1 { Divider().overlay(HarborColor.line) }
            }
            Spacer(minLength: 0)
        }
    }
}
struct DeltaPill: View {
    let recent: Int, prior: Int
    var body: some View {
        let trend = HarborCard.delta(recent: [recent], prior: [prior])
        var text = "—"
        var good = true
        switch trend {
        case .none: break
        case .up(let t): text = t == "new" || t.hasSuffix("×") ? t : "+" + t
        case .down(let t): text = "-" + t; good = false
        }
        let color: Color = good ? HarborColor.dirty : HarborColor.ci
        return Text(text).font(.system(size: 11, weight: .bold)).foregroundStyle(color).padding(.horizontal, 7).padding(.vertical, 3).background(color.opacity(0.16), in: Capsule())
    }
}

struct LinesChart: View {
    let series: [Project]; let metric: HomeMetric
    var body: some View {
        let mx = Double(max(1, series.flatMap { weekly($0, metric) }.max() ?? 1))
        VStack(spacing: 4) {
            GeometryReader { g in
                let w = g.size.width - 28, h = g.size.height - 12
                let point: (Int, Int) -> CGPoint = { i, v in CGPoint(x: 6 + CGFloat(i) * w / 11, y: 6 + h - CGFloat(Double(v) / mx) * h) }
                ZStack(alignment: .topLeading) {
                    ForEach(0..<4, id: \.self) { k in Path { p in let y = 6 + CGFloat(k) * h / 3; p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y)) }.stroke(HarborColor.line, lineWidth: 1) }
                    ForEach(Array(series.enumerated()), id: \.element.id) { i, p in
                        let v = weekly(p, metric)
                        if v.count == 12 {
                            Path.smooth(v.enumerated().map { point($0.offset, $0.element) }).stroke(Color(boxHex: AppColor.hex(for: p.id)), style: StrokeStyle(lineWidth: i == 0 ? 3.2 : 2, lineCap: .round, lineJoin: .round))
                            AppIconTile(id: p.id, symbol: p.card.symbol, size: 22).position(x: point(11, v[11]).x + 8, y: point(11, v[11]).y)
                        }
                    }
                }
            }
            HStack { ForEach([0, 4, 8, 11], id: \.self) { i in Text(weekLabel(i)).font(.system(size: 11)).foregroundStyle(HarborColor.textSecondary); if i != 11 { Spacer() } } }
        }
    }
}
func weekLabel(_ i: Int) -> String { Calendar.current.date(byAdding: .day, value: -(11 - i) * 7, to: .now)!.formatted(.dateTime.month(.abbreviated).day()) }

struct ShippedList: View {
    let boxes: [Project]; @ObservedObject var model: AppModel
    var body: some View {
        let rows = boxes.compactMap { p in HarborCard.shipped(from: Project.clean(p.last)).map { (p, $0) } }.sorted { ($0.1.kind == .update ? 1 : 0, $0.1.ageDays) < ($1.1.kind == .update ? 1 : 0, $1.1.ageDays) }.prefix(5)
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.0.id) { i, r in
                Button { model.openDashboard(r.0.id) } label: {
                    HStack(spacing: 12) {
                        AppIconTile(id: r.0.id, symbol: r.0.card.symbol, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) { Text({ switch r.1.kind { case .feature: "FEATURE"; case .fix: "FIX"; case .release: "RELEASE"; case .update: "UPDATE" } }()).font(HarborFont.mono(9.5, weight: .bold)).foregroundStyle(r.1.kind == .feature ? HarborColor.accentText : r.1.kind == .fix ? HarborColor.dirty : HarborColor.textSecondary)
                                Text(r.1.text).font(.system(size: 12.5, weight: .bold)).foregroundStyle(HarborColor.text).lineLimit(1) }
                            Text(r.0.name).font(HarborFont.mono(10.5)).foregroundStyle(HarborColor.textSecondary)
                        }
                        Spacer(); Text(r.1.age).font(.system(size: 11)).foregroundStyle(HarborColor.textSecondary)
                    }.padding(.vertical, 5).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if i < rows.count - 1 { Divider().overlay(HarborColor.line) }
            }
            Spacer(minLength: 0)
        }
    }
}
