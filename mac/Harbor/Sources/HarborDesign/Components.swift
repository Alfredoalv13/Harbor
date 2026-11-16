import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Custom app icons the user imported (PNG data by project id). Views read it, so a new icon shows everywhere at once.
public final class AppIconStore: ObservableObject {
    public static let shared = AppIconStore()
    @Published public private(set) var data: [String: Data] = [:]
    private var cache: [String: Image] = [:]
    public func set(_ d: [String: Data]) { guard d != data else { return }; data = d; cache = [:] }
    public func image(_ id: String) -> Image? {
        if let i = cache[id] { return i }
        guard let d = data[id] else { return nil }
        #if canImport(AppKit)
        guard let ui = NSImage(data: d) else { return nil }; let i = Image(nsImage: ui)
        #else
        guard let ui = UIImage(data: d) else { return nil }; let i = Image(uiImage: ui)
        #endif
        cache[id] = i; return i
    }
}

public extension Path {
    /// Catmull-Rom curve through points, as cubic Béziers.
    static func smooth(_ pts: [CGPoint]) -> Path {
        var p = Path()
        guard let f = pts.first else { return p }
        p.move(to: f)
        for i in 0..<max(0, pts.count - 1) {
            let p0 = i > 0 ? pts[i - 1] : pts[i], p1 = pts[i], p2 = pts[i + 1], p3 = i + 2 < pts.count ? pts[i + 2] : p2
            p.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6), control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        return p
    }
}

/// The app's icon tile: color from the palette, glyph in black or white for contrast.
public struct AppIconTile: View {
    let id: String, symbol: String, size: CGFloat, custom: Bool
    public init(id: String, symbol: String, size: CGFloat = 44, custom: Bool = true) { self.id = id; self.symbol = symbol; self.size = size; self.custom = custom }
    @ObservedObject private var icons = AppIconStore.shared
    public var body: some View {
        let hex = AppColor.hex(for: id), c = Color(boxHex: hex)
        if custom, let img = icons.image(id) {
            img.resizable().scaledToFill().frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * HarborRadius.tile, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: size * 0.16, y: size * 0.1).accessibilityHidden(true)
        } else {
        RoundedRectangle(cornerRadius: size * HarborRadius.tile, style: .continuous)
            .fill(LinearGradient(colors: [c, c.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(AppColor.glyphIsDark(on: hex) ? Color(boxHex: 0x241812) : .white))
            .shadow(color: c.opacity(0.35), radius: size * 0.18, y: size * 0.12)
            .accessibilityHidden(true)
        }
    }
}

public struct SignalPill: View {
    let text: String, color: Color
    public init(_ text: String, color: Color) { self.text = text; self.color = color }
    public var body: some View {
        Text(text).font(.system(size: 10.5, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule()).foregroundStyle(color).lineLimit(1)
    }
}
public extension NeedChip.Kind {
    var color: Color { switch self { case .ask: HarborColor.waiting; case .ci: HarborColor.ci; case .pr: HarborColor.pr; case .task: HarborColor.tasks; case .dirty: HarborColor.dirty } }
}
public extension CardState {
    var label: String {
        switch self { case .needsYou(let s): "Needs you · \(s)"; case .toReview: "To review"; case .allClear: "All clear"; case .quiet(let d): "Quiet · \(d) d" }
    }
    var color: Color { switch self { case .needsYou: HarborColor.accentText; case .toReview: HarborColor.pr; case .allClear: HarborColor.dirty; case .quiet: HarborColor.quiet } }
}

public struct HealthPips: View {
    let value: Int?, tint: Color
    public init(_ value: Int?, tint: Color = HarborColor.accent) { self.value = value; self.tint = tint }
    public var body: some View {
        HStack(spacing: 6) {
            Text("HEALTH").font(HarborFont.mono(10)).foregroundStyle(HarborColor.textSecondary)
            HStack(spacing: 2.5) {
                ForEach(0..<10, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(i < Int(((value ?? 0) / 10 as Int)) ? tint : HarborColor.surfaceRaised)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(HarborColor.line, lineWidth: i < (value ?? 0) / 10 ? 0 : 1)).frame(width: 6, height: 7)
                }
            }
            Text(value.map(String.init) ?? "—").font(HarborFont.mono(11, weight: .bold)).foregroundStyle(HarborColor.textSecondary)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Health \(value.map(String.init) ?? "unknown") of 100")
    }
}

public struct Sparkline: View {
    let values: [Double], color: Color
    public init(_ values: [Double], color: Color) { self.values = values; self.color = color }
    public var body: some View {
        GeometryReader { g in
            let mx = max(values.max() ?? 0, 0.0001)
            if values.count < 2 || (values.max() ?? 0) == 0 {
                Path { p in p.move(to: CGPoint(x: 0, y: g.size.height - 3)); p.addLine(to: CGPoint(x: g.size.width, y: g.size.height - 3)) }
                    .stroke(HarborColor.line, style: StrokeStyle(lineWidth: 2, dash: [3, 4]))
            } else {
                let pts = values.enumerated().map { CGPoint(x: 3 + CGFloat($0.offset) * (g.size.width - 8) / CGFloat(values.count - 1), y: g.size.height - 3 - CGFloat($0.element / mx) * (g.size.height - 8)) }
                Path.smooth(pts).stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                if let l = pts.last { Circle().fill(color).frame(width: 6, height: 6).position(l) }
            }
        }.accessibilityHidden(true)
    }
}

public struct KPIStrip: View {
    let kpis: [KPI]
    public init(_ k: [KPI]) { kpis = k }
    public var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(Array(kpis.enumerated()), id: \.offset) { i, k in
                VStack(alignment: .leading, spacing: 1) {
                    Text(k.label.uppercased()).font(HarborFont.mono(9.5)).foregroundStyle(HarborColor.textSecondary).lineLimit(1)
                    if k.isConnectPrompt {
                        Text(k.value).font(.system(size: 13, weight: .bold)).foregroundStyle(HarborColor.accentText)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(HarborColor.line, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
                    } else {
                        Text(k.value).font(HarborFont.display(i == 0 ? 26 : 21)).foregroundStyle(HarborColor.text).minimumScaleFactor(0.6).lineLimit(1)
                    }
                    switch k.trend {
                    case .none: Text(" ").font(.system(size: 10.5))
                    case .up(let t): Text("▲ \(t)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(HarborColor.dirty)
                    case .down(let t): Text("▼ \(t)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(HarborColor.ci)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The corner card: icon on the top-right corner, state line, KPIs, needs-you chips, question, latest shipped, momentum and health.
public struct HarborCardView: View {
    let model: HarborCardModel
    public init(_ m: HarborCardModel) { model = m }
    public var body: some View {
        let c = Color(boxHex: AppColor.hex(for: model.id)), lifted = model.state.isLifted
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Circle().fill(model.state.color).frame(width: 8, height: 8)
                Text(model.state.label.uppercased()).font(HarborFont.mono(10.5, weight: .bold)).foregroundStyle(model.state.color).lineLimit(1)
            }.padding(.trailing, 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.name).font(HarborFont.display(19)).foregroundStyle(HarborColor.text).lineLimit(1).minimumScaleFactor(0.7).padding(.trailing, 56)
                Text(model.subtitle).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary).lineLimit(1)
            }
            KPIStrip(model.kpis)
            if !model.chips.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(model.chips.enumerated()), id: \.offset) { _, ch in SignalPill(ch.text, color: ch.kind.color) }
                    if model.overflowChips > 0 { SignalPill("+\(model.overflowChips)", color: HarborColor.quiet) }
                }
            }
            if let q = model.question {
                HStack(alignment: .top, spacing: 9) {
                    Rectangle().fill(HarborColor.waiting).frame(width: 3)
                    Text("“\(q)”").font(.system(size: 12.5)).foregroundStyle(HarborColor.text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }.fixedSize(horizontal: false, vertical: true)
            }
            if let s = model.shipped {
                HStack(spacing: 7) {
                    Image(systemName: s.kind == .feature ? "sparkles" : s.kind == .fix ? "ladybug" : s.kind == .release ? "tag" : "pencil").font(.system(size: 11, weight: .semibold))
                    Text({ switch s.kind { case .feature: "FEATURE"; case .fix: "FIX"; case .release: "RELEASE"; case .update: "UPDATE" } }()).font(HarborFont.mono(10, weight: .bold))
                    Text(s.text).font(.system(size: 12)).foregroundStyle(HarborColor.text).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(s.age).font(.system(size: 11)).foregroundStyle(HarborColor.textSecondary)
                }.foregroundStyle(s.kind == .feature ? HarborColor.accentText : s.kind == .fix ? HarborColor.dirty : HarborColor.textSecondary)
            }
            Divider().overlay(HarborColor.line)
            HStack { Sparkline(model.spark, color: c).frame(width: 92, height: 22); Spacer(); HealthPips(model.health, tint: c) }
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 13)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(lifted ? HarborColor.accent.opacity(0.55) : HarborColor.line, lineWidth: 1))
        .overlay(alignment: .topTrailing) { AppIconTile(id: model.id, symbol: model.symbol, size: 50).offset(x: -14, y: -16) }
        .shadow(color: lifted ? Color.black.opacity(0.22) : .clear, radius: 14, y: 8)
        .offset(y: lifted ? -3 : 0)
        .contentShape(RoundedRectangle(cornerRadius: HarborRadius.card))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(model.name), \(model.state.label)")
    }
}

/// Health as a ring with the number inside. Unknown shows a dashed ring.
public struct HealthRing: View {
    let score: Int?, size: CGFloat
    public init(_ score: Int?, size: CGFloat = 76) { self.score = score; self.size = size }
    static func color(_ n: Int) -> Color { n >= 80 ? HarborColor.dirty : n >= 60 ? HarborColor.waiting : HarborColor.ci }
    public var body: some View {
        ZStack {
            Circle().stroke(HarborColor.line, style: StrokeStyle(lineWidth: 8, dash: score == nil ? [3, 5] : []))
            if let n = score { Circle().trim(from: 0, to: CGFloat(n) / 100).stroke(Self.color(n), style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90)) }
            VStack(spacing: 0) {
                Text(score.map(String.init) ?? "–").font(HarborFont.display(size * 0.32)).foregroundStyle(HarborColor.text)
                if size > 60 { Text(score == nil ? "not enough data" : "health").font(HarborFont.mono(9)).foregroundStyle(HarborColor.textSecondary) }
            }
        }.frame(width: size, height: size).padding(4)
        .accessibilityElement(children: .ignore).accessibilityLabel(score.map { "Health \($0) of 100" } ?? "Health unknown")
    }
}
