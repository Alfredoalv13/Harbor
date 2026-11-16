import SwiftUI
import HarborSync

extension ProjectSnapshot {
    /// "1 question · CI failing · 2 PRs", same wording as the Mac menu bar.
    var summaryLine: String {
        var parts: [String] = []
        if claudeQuestions > 0 { parts.append(claudeQuestions == 1 ? "1 question" : "\(claudeQuestions) questions") }
        if ci == "fail" { parts.append("CI failing") }
        if let n = prs, n > 0 { parts.append(n == 1 ? "1 PR" : "\(n) PRs") }
        if tasks > 0 { parts.append(tasks == 1 ? "1 task" : "\(tasks) tasks") }
        if dirty { parts.append("uncommitted") }
        return parts.isEmpty ? (staleDays >= 30 ? "Quiet for \(staleDays) days" : "Nothing waiting") : parts.joined(separator: " · ")
    }
    var kindSymbol: String { switch kind { case "ios": "iphone"; case "mac": "macwindow"; case "web": "globe"; default: "shippingbox" } }
}

func relative(_ iso: String?, now: Date = Date()) -> String {
    guard let iso, let d = ISO8601DateFormatter().date(from: iso) else { return "" }
    return relative(d, now: now)
}
func relative(_ d: Date, now: Date = Date()) -> String {
    if abs(now.timeIntervalSince(d)) < 60 { return "just now" }
    let f = RelativeDateTimeFormatter(); f.unitsStyle = .short
    return f.localizedString(for: d, relativeTo: now)
}
func money(_ v: Double, _ code: String) -> String { v.formatted(.currency(code: code).precision(.fractionLength(0))) }

struct Chip: View {
    let text: String; let color: Color
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .overlay(Capsule().stroke(color, lineWidth: 1)).foregroundStyle(color)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(Brand.panel, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.line, lineWidth: 1))
    }
}

struct SectionLabel: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text.uppercased()).font(.system(size: 11, design: .monospaced)).tracking(1).foregroundStyle(Brand.mute) }
}

struct Stat: View {
    let label: String; let value: String; var tint: Color = Brand.fg
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionLabel(label)
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(tint).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 12 weekly values, oldest first, last bar highlighted.
struct Bars: View {
    let values: [Double]; var color: Color = Brand.accent
    var body: some View {
        let mx = max(values.max() ?? 1, 0.0001)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                RoundedRectangle(cornerRadius: 3).fill(color.opacity(i == values.count - 1 ? 1 : 0.55))
                    .frame(height: max(3, 56 * v / mx))
            }
        }.frame(height: 56, alignment: .bottom).accessibilityHidden(true)
    }
}
