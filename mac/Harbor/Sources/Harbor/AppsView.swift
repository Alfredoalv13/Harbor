import SwiftUI
import HarborDesign

/// Native Apps: every box as a corner card, with filters, search and sort.
struct AppsView: View {
    @ObservedObject var model: AppModel
    @State private var filter: Filter = .all
    @State private var query = ""
    @State private var sort: Sort = .needs
    @State private var editing: Project?
    enum Filter: String, CaseIterable { case all = "All", needs = "Needs you", building = "Building", shipped = "Shipped", paused = "Paused" }
    enum Sort: String, CaseIterable { case needs = "Needs you", name = "Name", quiet = "Quietest" }

    private var list: [Project] {
        var l = model.projects.filter { !model.hidden.contains($0.id) && !model.removed.contains($0.id) }
        switch filter {
        case .all: break
        case .needs: l = l.filter { HarborCard.state($0.boxInput).isLifted || (($0.prs ?? 0) > 0) || $0.tasks > 0 }
        case .building: l = l.filter { $0.stage == "building" }
        case .shipped: l = l.filter { $0.stage == "shipped" || $0.stage == "maintained" }
        case .paused: l = l.filter { $0.stage == "paused" }
        }
        if !query.isEmpty { l = l.filter { $0.name.localizedCaseInsensitiveContains(query) } }
        switch sort {
        case .needs: l.sort { (HarborCard.needsScore($0.boxInput), HarborCard.momentum($0.boxInput)) > (HarborCard.needsScore($1.boxInput), HarborCard.momentum($1.boxInput)) }
        case .name: l.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .quiet: l.sort { $0.staleDays > $1.staleDays }
        }
        return l
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(list.count) BOXES").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary)
                        Text("Apps").font(HarborFont.display(28)).foregroundStyle(HarborColor.text)
                    }
                    Spacer()
                    HStack(spacing: 6) { Image(systemName: "magnifyingglass").foregroundStyle(HarborColor.textSecondary); TextField("Search apps", text: $query).textFieldStyle(.plain) }
                        .padding(.horizontal, 12).frame(width: 220, height: 36).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(HarborColor.line))
                    Menu { Picker("Sort", selection: $sort) { ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) } } } label: { Label("Sort: \(sort.rawValue)", systemImage: "arrow.up.arrow.down").font(.system(size: 12.5, weight: .semibold)) }.menuStyle(.borderlessButton).fixedSize()
                }
                Segmented(items: Filter.allCases.map { ($0.rawValue, $0) }, selection: $filter)
                if model.sourceInfo["github"]?.status != "connected" && model.sourceInfo["github"] != nil {
                    UnlockBanner(sources: ["github"], what: "open pull requests and CI status on every card", model: model)
                }
                if list.isEmpty {
                    Text(model.projects.isEmpty ? "No projects yet. Choose your projects folder in the setup wizard." : "No projects match.").foregroundStyle(HarborColor.textSecondary).padding(.top, 40)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 440), spacing: 18, alignment: .top)], alignment: .leading, spacing: 30) {
                        ForEach(list) { p in Button { model.openDashboard(p.id) } label: { HarborCardView(p.card) }.buttonStyle(.plain).contextMenu { Button("Rename or change icon…") { editing = p } } }
                    }.padding(.top, 16)
                }
            }.padding(.horizontal, 24).padding(.top, 62).padding(.bottom, 28)
        }
        .background(HarborColor.canvas.ignoresSafeArea())
        .sheet(item: $editing) { EditAppSheet(model: model, project: $0) }
    }
}
