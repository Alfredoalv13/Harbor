import SwiftUI
import HarborDesign

/// Compact sidebar: labeled section icons and a dock of box icons, lifted when they need you.
struct RailView: View {
    @ObservedObject var model: AppModel
    private var dock: [Project] {
        model.projects.filter { !model.hidden.contains($0.id) && !model.removed.contains($0.id) }
            .sorted { HarborCard.needsScore($0.boxInput) > HarborCard.needsScore($1.boxInput) }.prefix(6).map { $0 }
    }
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "shippingbox.fill").font(.system(size: 24)).foregroundStyle(HarborColor.accent).padding(.bottom, 8)
            ForEach(AppSection.allCases) { s in
                Button { model.go(s) } label: {
                    VStack(spacing: 3) { Image(systemName: s.symbol).font(.system(size: 18, weight: .medium)); Text(s.title).font(.system(size: 10, weight: .semibold)) }
                        .foregroundStyle(model.section == s ? HarborColor.text : HarborColor.textSecondary).frame(width: 66, height: 52)
                        .background(model.section == s ? HarborColor.surface : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .leading) { if model.section == s { Capsule().fill(HarborColor.accent).frame(width: 4, height: 24).offset(x: -8) } }
                }.buttonStyle(.plain).accessibilityLabel(s.title)
            }
            Text("BOXES").font(HarborFont.mono(9.5)).foregroundStyle(HarborColor.textSecondary).padding(.top, 10)
            ForEach(dock) { p in
                let lift = HarborCard.state(p.boxInput).isLifted
                Button { model.openDashboard(p.id) } label: { AppIconTile(id: p.id, symbol: p.card.symbol, size: 40).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(lift ? HarborColor.accent : .clear, lineWidth: 3)).offset(x: lift ? 4 : 0) }
                    .buttonStyle(.plain).help(p.name).accessibilityLabel(p.name)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 48).padding(.horizontal, 10).frame(width: 88).frame(maxHeight: .infinity)
        .background(HarborColor.surfaceRaised.ignoresSafeArea())
        .overlay(alignment: .trailing) { Rectangle().fill(HarborColor.line).frame(width: 1).ignoresSafeArea() }
    }
}
