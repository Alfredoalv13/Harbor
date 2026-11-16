import SwiftUI
import HarborSync
import HarborDesign

struct ProjectsView: View {
    @ObservedObject var store: PhoneStore
    @State private var query = ""
    @AppStorage("projects.sort") private var sort: Sort = .manual
    @State private var dragging: String?
    @State private var showHidden = false
    enum Sort: String, CaseIterable { case manual = "My order", attention = "Needs you", name = "Name", quiet = "Quietest" }

    private var list: [ProjectSnapshot] {
        let hidden = store.hiddenIDs
        var l = store.visible.filter { showHidden || !hidden.contains($0.id) }
        if !query.isEmpty { l = l.filter { $0.name.localizedCaseInsensitiveContains(query) } }
        switch sort {
        case .manual: l = store.inManualOrder(l)
        case .attention: l.sort { (HarborCard.needsScore($0.boxInput), HarborCard.momentum($0.boxInput)) > (HarborCard.needsScore($1.boxInput), HarborCard.momentum($1.boxInput)) }
        case .name: l.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .quiet: l.sort { $0.staleDays > $1.staleDays }
        }
        return l
    }

    /// Dragging only makes sense when the whole list is on screen in the shared order.
    private var canReorder: Bool { sort == .manual && query.isEmpty && !showHidden }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 30) {
                    if store.sample { SampleBanner() }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 24, alignment: .top)], spacing: 30) {
                        ForEach(list, id: \.id) { p in
                            NavigationLink(value: p.id) { HarborCardView(p.card) }.buttonStyle(.plain)
                                .opacity(dragging == p.id ? 0.4 : 1)
                                .modifier(Reorder(enabled: canReorder, id: p.id, dragging: $dragging) { moved, before in store.moveProject(moved, before: before, in: list) })
                        }
                    }
                    if canReorder && list.count > 1 {
                        Text("Drag an app onto another to move it. Drop here to send it to the end.").font(.footnote).foregroundStyle(Brand.mute)
                            .frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                            .onDrop(of: [.text], isTargeted: nil) { _ in
                                defer { dragging = nil }
                                guard let moved = dragging else { return false }
                                store.moveProject(moved, before: nil, in: list); return true
                            }
                    }
                    if list.isEmpty { Text(query.isEmpty ? "No projects yet." : "No project matches \u{201C}\(query)\u{201D}.").foregroundStyle(Brand.mute).padding(.top, 60) }
                }.padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 24).frame(maxWidth: 1180).frame(maxWidth: .infinity)
            }
            .background(Brand.bg)
            .searchable(text: $query, prompt: "Find a project")
            .refreshable { await store.refresh() }
            .navigationTitle("Apps")
            .navigationDestination(for: String.self) { ProjectDetailView(store: store, id: $0) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Sort", selection: $sort) { ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        Toggle("Show hidden", isOn: $showHidden)
                    } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                }
            }
        }
    }
}

/// Drag a card onto another to put it in front of it; drag onto the space after the last card to send it to the end.
private struct Reorder: ViewModifier {
    let enabled: Bool; let id: String
    @Binding var dragging: String?
    let move: (_ moved: String, _ before: String?) -> Void
    func body(content: Content) -> some View {
        if enabled {
            content
                .onDrag { dragging = id; return NSItemProvider(object: id as NSString) }
                .onDrop(of: [.text], isTargeted: nil) { providers in
                    defer { dragging = nil }
                    guard let moved = dragging, moved != id else { return false }
                    move(moved, id); return true
                }
        } else { content }
    }
}
