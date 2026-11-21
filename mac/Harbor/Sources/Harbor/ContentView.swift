import SwiftUI
import HarborDesign

private let amber = BC.waiting

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var showInspector = true
    @State private var showLabels = false

    private var columnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(get: { model.sidebarMode == .full ? .all : .detailOnly },
                set: { v in if v == .all { model.sidebarMode = .full } else if model.sidebarMode == .full { model.sidebarMode = .rail } })
    }
    private var nativeVisible: Bool { model.section != .landscape }

    var body: some View {
        NavigationSplitView(columnVisibility: columnVisibility) {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            HStack(spacing: 0) {
                if model.sidebarMode == .rail { RailView(model: model) }
                ZStack {
                    WebScene(model: model).ignoresSafeArea(edges: model.screenOpen ? [] : .all) // screens get their own region between the panels; the 3D scene may run under them
                    if nativeVisible { nativeScreen }
                    if nativeVisible || model.section == .landscape { VStack(spacing: 0) { WindowDragArea().frame(height: 52); Spacer(minLength: 0) }.ignoresSafeArea(edges: .top) } // grab area under the toolbar
                    if let step = model.wizard { WizardView(model: model, step: step).transition(.opacity) }
                    if !model.sceneReady && model.section == .landscape {
                        ProgressView("Building the \(model.view.title.lowercased())").padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                    if model.sidebarMode == .hidden { revealTab }
                }
            }
            .inspector(isPresented: Binding(get: { showInspector && model.selectedID != nil && !model.screenOpen && model.section == .landscape }, set: { showInspector = $0 })) {
                Inspector(project: model.selected, model: model).inspectorColumnWidth(min: 260, ideal: 300, max: 380)
            }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button { model.cycleSidebar() } label: { Image(systemName: "sidebar.squares.leading") }.help("Cycle sidebar: full, rail, hidden (⌃⌘S)")
                }
                ToolbarItem(placement: .principal) {
                    if model.section == .landscape && !model.screenOpen {
                        Picker("View", selection: $model.view) {
                            ForEach(SceneView.allCases) { v in Label(v.title, systemImage: v.symbol).tag(v) }
                        }.pickerStyle(.segmented).frame(width: 330)
                    }
                }
                ToolbarItemGroup {
                    if model.section != .landscape {
                        TimelineView(.periodic(from: .now, by: 30)) { _ in
                            Text(model.config.scannedAt.map { "Scanned \($0.formatted(.relative(presentation: .named)))" } ?? "Not scanned yet").font(.caption).foregroundStyle(.secondary)
                        }
                        Button { model.rescan(); model.refreshMetrics() } label: { Image(systemName: "arrow.clockwise") }.help("Refresh now").disabled(model.scanning)
                    } else if model.section == .landscape && !model.screenOpen {
                        Image(systemName: model.hour < 6 || model.hour > 19 ? "moon.stars.fill" : "sun.max.fill").foregroundStyle(.secondary)
                        Slider(value: $model.hour, in: 0...24).frame(width: 90).help("Time of day")
                        Toggle(isOn: $model.dayCycle) { Image(systemName: "clock.arrow.circlepath") }.help("Run the day and night cycle")
                        Toggle(isOn: $model.orbit) { Image(systemName: "rotate.3d") }.help("Slow orbit")
                        Toggle(isOn: Binding(get: { model.labels.mode == "off" }, set: { model.labels.mode = $0 ? "off" : "smart" })) { Image(systemName: "eye.slash") }.help("Hide project names")
                        Button { showLabels.toggle() } label: { Image(systemName: "textformat.size") }.help("Label appearance")
                            .popover(isPresented: $showLabels, arrowEdge: .bottom) { LabelControls(model: model) }
                        Button { model.go(.apps) } label: { Image(systemName: "square.grid.2x2") }.help("Apps")
                        Button { model.home() } label: { Image(systemName: "scope") }.help("Reset camera")
                        Button { showInspector.toggle() } label: { Image(systemName: "sidebar.trailing") }.help("Toggle inspector")
                    }
                }
            }
        }
        .toolbar(removing: .sidebarToggle)
        .navigationTitle("Harbor")
        .frame(minWidth: 1000, minHeight: 640)
        .overlay { OnboardingOverlay(onboarding: model.onboarding) }
        .onAppear {
            NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
            // Debug hooks for capturing flicker: HB_ORBIT=1 starts the slow orbit, HB_VIEW picks the view.
            let env = ProcessInfo.processInfo.environment
            if let v = env["HB_VIEW"], let sv = SceneView(rawValue: v) { model.view = sv }
            if let wh = env["HB_WIN"]?.split(separator: ",").compactMap({ Double($0) }), wh.count == 2 { // debug: open at a given window size
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if let w = NSApp.windows.first { w.setFrame(NSRect(x: 40, y: 80, width: wh[0], height: wh[1]), display: true) } }
            }
            if let sec = env["HB_SECTION"], let s = AppSection(rawValue: sec) { model.go(s) }
            if let t = env["HB_MKTAB"], MKTab(rawValue: t) != nil { UserDefaults.standard.set(t, forKey: "marketing.tab") }
            if env["HB_ORBIT"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { model.orbit = true } }
        }
    }
}

extension ContentView {
    /// The native screens sit above the web scene, which stays alive underneath as the data source.
    @ViewBuilder var nativeScreen: some View {
        switch model.section {
        case .home: HomeView(model: model)
        case .apps:
            if let id = model.dashboardID, let p = model.projects.first(where: { $0.id == id }) { DashboardView(model: model, p: p) } else { AppsView(model: model) }
        case .marketing: MarketingView(model: model, mk: model.marketing)
        case .connections: ConnectionsView(model: model)
        case .landscape: EmptyView()
        }
    }
    /// A small tab on the left edge brings the sidebar back when it is hidden.
    var revealTab: some View {
        HStack { Button { model.sidebarMode = .full } label: { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(HarborColor.textSecondary).frame(width: 22, height: 70)
            .background(HarborColor.surface, in: UnevenRoundedRectangle(bottomTrailingRadius: 14, topTrailingRadius: 14)).overlay(UnevenRoundedRectangle(bottomTrailingRadius: 14, topTrailingRadius: 14).stroke(HarborColor.line)) }
            .buttonStyle(.plain).help("Show sidebar").accessibilityLabel("Show sidebar"); Spacer() }
    }
}

struct Sidebar: View {
    @ObservedObject var model: AppModel
    private var selection: Binding<String?> {
        Binding<String?>(get: { model.selectedID }, set: { (id: String?) in
            model.selectedID = id
            if let id { model.openDashboard(id) }   // one click opens the project's page
        })
    }
    var body: some View {
        List(selection: selection) {
            Section("Harbor") {
                ForEach(AppSection.allCases) { s in
                    Button { model.go(s) } label: { Label(s.title, systemImage: s.symbol).foregroundStyle(model.section == s ? HarborColor.accentText : Color.primary).fontWeight(model.section == s ? .semibold : .regular) }.buttonStyle(.plain)
                }
            }
            if model.section == .landscape {
                Section("Needs you") {
                    ForEach(GlyphKind.allCases) { g in
                        Toggle(isOn: Binding(get: { model.filters[g.key] ?? true }, set: { model.filters[g.key] = $0 })) {
                            Label(g.title, systemImage: g.symbol).foregroundStyle(g.color)
                        }.toggleStyle(.checkbox)
                    }
                }
            }
            Section("Your boxes") {
                ForEach(model.orderedProjects) { p in
                    HStack(spacing: 8) {
                        AppIconTile(id: p.id, symbol: p.card.symbol, size: 22)
                        Text(p.name).lineLimit(1)
                        Spacer()
                        if p.claude > 0 { Badge(symbol: "bubble.left.fill", count: p.claude, color: GlyphKind.claude.color) }
                        if (p.prs ?? 0) > 0 { Badge(symbol: "arrow.triangle.pull", count: p.prs ?? 0, color: GlyphKind.pr.color) }
                        if p.ci == "fail" { Image(systemName: "bolt.fill").foregroundStyle(GlyphKind.ci.color) }
                    }.tag(p.id)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("Open dashboard") { model.openDashboard(p.id) }
                            Button("Hide (bring back in Settings)") { model.hide(p.id) }
                            Button("Remove from map", role: .destructive) { model.removeProject(p.id) }
                        }
                }.onMove { model.moveProjects(from: $0, to: $1) }
            }
        }
        .listStyle(.sidebar)
        .overlay(alignment: .top) { WindowDragArea().frame(height: 30).ignoresSafeArea(edges: .top) } // the title-bar strip above the sidebar drags the window
        .searchable(text: $model.query, placement: .sidebar, prompt: "Find a project")
    }
}

struct Badge: View {
    let symbol: String; let count: Int; let color: Color
    var body: some View {
        HStack(spacing: 2) { Image(systemName: symbol); if count > 1 { Text("\(count)").monospacedDigit() } }
            .font(.caption).foregroundStyle(color)
    }
}

enum GlyphKind: String, CaseIterable, Identifiable {
    case claude, tasks, pr, ci, dirty, stale
    var id: String { rawValue }
    var key: String { rawValue }
    var title: String {
        switch self {
        case .claude: "Claude is waiting"; case .tasks: "Unfinished tasks"; case .pr: "Open pull request"
        case .ci: "CI failing"; case .dirty: "Uncommitted work"; case .stale: "Gone quiet"
        }
    }
    var symbol: String {
        switch self {
        case .claude: "bubble.left.fill"; case .tasks: "checklist"; case .pr: "arrow.triangle.pull"
        case .ci: "bolt.fill"; case .dirty: "pencil"; case .stale: "zzz"
        }
    }
    var color: Color {
        switch self {
        case .claude: amber; case .tasks: BC.tasks; case .pr: BC.pr
        case .ci: BC.ci; case .dirty: BC.dirty; case .stale: BC.stale
        }
    }
}

struct Inspector: View {
    let project: Project?
    @ObservedObject var model: AppModel
    @State private var draft = ""
    @State private var draftKind = "task"
    var body: some View {
        ScrollView {
            if let p = project {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.title2.bold())
                        Text("\(p.stage) · \(p.kind) · quiet \(p.staleDays)d").font(.caption).foregroundStyle(.secondary)
                    }
                    Button { model.openProject(p.id) } label: { Label("Open dashboard", systemImage: "chart.line.uptrend.xyaxis") }.buttonStyle(.borderedProminent).controlSize(.regular)
                    HStack {
                        Button { model.hide(p.id) } label: { Label("Hide", systemImage: "eye.slash") }
                        Button(role: .destructive) { model.removeProject(p.id) } label: { Label("Remove", systemImage: "trash") }
                    }.controlSize(.small)
                    Text(p.gist)
                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow { Stat("\(p.commits)", "commits"); Stat(p.ci == "unknown" ? "?" : p.ci == "none" ? "none" : p.ci == "ok" ? "pass" : "fail", p.ci == "unknown" ? "CI: connect GitHub" : "CI"); Stat(p.prs.map(String.init) ?? "?", p.prs == nil ? "PRs: connect GitHub" : "open PRs") }
                        GridRow { Stat("\(p.commits30d)", "commits, 30d"); Stat("\(p.sessions30d)", "conversations"); Stat(p.mrr.map { "$\($0)" } ?? "?", p.mrr == nil ? "MRR: not connected" : "MRR") }
                    }
                    Group {
                        Fact("LAST COMMIT", p.last, .orange); Fact("PREVIOUS", p.prev, .secondary); Fact("NOW", p.now, amber); Fact("NEXT", p.next, .green)
                    }
                    NotesAndTasks(model: model, projectId: p.id, draft: $draft, kind: $draftKind)
                    if !p.questions.isEmpty {
                        Text("WAITING ON YOU").font(.caption.bold()).foregroundStyle(amber)
                        ForEach(p.questions, id: \.self) { q in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(q.title.isEmpty ? "Claude Code conversation" : q.title).font(.callout.bold())
                                Text(q.text).font(.callout)
                                HStack {
                                    Button(q.desktopId == nil ? "New session in folder" : "Open in Claude") { model.openInClaude(desktopId: q.desktopId, cwd: q.cwd) }.buttonStyle(.borderedProminent)
                                    Menu("More") {
                                        Button("Resume in Terminal") { model.resume(sessionId: q.sessionId, cwd: q.cwd) }
                                        Button("Reveal transcript") { model.reveal(file: q.file) }
                                    }
                                }.controlSize(.small)
                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    if !p.conversations.isEmpty {
                        Text("RECENT CONVERSATIONS").font(.caption.bold()).foregroundStyle(.secondary)
                        ForEach(p.conversations.prefix(6)) { c in
                            HStack(alignment: .top) {
                                Image(systemName: c.state == "waiting" ? "bubble.left.fill" : c.state == "tasks" ? "checklist" : "bubble.left").foregroundStyle(c.state == "waiting" ? amber : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.title).lineLimit(2).font(.callout)
                                    Text("\(c.msgs) messages").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button { model.openInClaude(desktopId: c.desktopId, cwd: c.cwd) } label: { Image(systemName: "arrow.up.forward.app") }.buttonStyle(.borderless).help(c.desktopId == nil ? "Start a new Claude session in this folder" : "Open in Claude")
                            }
                        }
                    }
                }.padding()
            } else {
                ContentUnavailableView("No project selected", systemImage: "cursorarrow.click", description: Text("Click an island, building or container yard."))
                    .padding(.top, 60)
            }
        }
    }
}

struct Stat: View {
    let value: String, label: String
    init(_ v: String, _ l: String) { value = v; label = l }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { Text(value).font(.title3.bold()); Text(label).font(.caption2).foregroundStyle(.secondary) }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}
struct Fact: View {
    let title: String, text: String, color: Color
    init(_ t: String, _ x: String, _ c: Color) { title = t; text = x; color = c }
    var body: some View { VStack(alignment: .leading, spacing: 2) { Text(title).font(.caption2.bold()).foregroundStyle(color); Text(text).font(.callout) } }
}

struct LabelControls: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Picker("Show", selection: $model.labels.mode) {
                Text("Smart").tag("smart"); Text("All").tag("all"); Text("Needs you").tag("attention"); Text("Selected").tag("selected"); Text("Off").tag("off")
            }
            Picker("Style", selection: $model.labels.style) {
                Text("Frosted glass").tag("glass"); Text("Solid").tag("solid"); Text("Outline").tag("outline"); Text("Text only").tag("plain")
            }
            Picker("Tint", selection: $model.labels.tint) {
                Text("Dark").tag("dark"); Text("Light").tag("light"); Text("Amber").tag("amber"); Text("By kind").tag("kind")
            }
            Picker("Shape", selection: $model.labels.shape) { Text("Pill").tag("pill"); Text("Rounded").tag("rounded"); Text("Square").tag("square") }
            LabeledContent("Text size") { Slider(value: $model.labels.size, in: 10...26, step: 1) }
            LabeledContent("Height") { Slider(value: $model.labels.height, in: -2...10, step: 0.5) }
            LabeledContent("Opacity") { Slider(value: $model.labels.opacity, in: 0.15...1) }
            LabeledContent("Frost blur") { Slider(value: $model.labels.blur, in: 0...30, step: 1) }
            Toggle("Show icons", isOn: $model.labels.icons)
            Toggle("Shrink with distance", isOn: $model.labels.depthScale)
            Toggle("High contrast", isOn: $model.labels.contrast)
            Button("Reset") { model.labels = LabelPrefs() }
        }
        .formStyle(.grouped).frame(width: 340).padding(.vertical, 6)
    }
}

struct NotesAndTasks: View {
    @ObservedObject var model: AppModel
    let projectId: String
    @Binding var draft: String
    @Binding var kind: String
    var mine: [NodeItem] { model.nodes.filter { $0.projectId == projectId } }
    var body: some View {
        let open = mine.filter { $0.status != "done" && $0.kind != "idea" && $0.kind != "note" }.count
        let done = mine.filter { $0.status == "done" }.count
        VStack(alignment: .leading, spacing: 8) {
            Text("NOTES AND TASKS · \(open) open, \(done) done").font(.caption.bold()).foregroundStyle(.secondary)
            HStack {
                Picker("", selection: $kind) { ForEach(["task", "idea", "note", "bug", "question"], id: \.self) { Text($0.capitalized).tag($0) } }.labelsHidden().frame(width: 92)
                TextField("Add a task or an idea", text: $draft).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Add", action: add).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(mine) { n in
                HStack(alignment: .firstTextBaseline) {
                    if n.kind == "idea" || n.kind == "note" {
                        Image(systemName: n.kind == "idea" ? "lightbulb" : "note.text").foregroundStyle(.secondary)
                    } else {
                        Button { model.setNode(n.id, status: n.status == "done" ? "open" : "done") } label: { Image(systemName: n.status == "done" ? "checkmark.circle.fill" : "circle") }.buttonStyle(.borderless)
                    }
                    Text(n.text).strikethrough(n.status == "done").foregroundStyle(n.status == "done" ? .secondary : .primary)
                    Spacer()
                    if n.kind == "idea" || n.kind == "note" { Button("To task") { model.setNode(n.id, kind: "task") }.controlSize(.small) }
                    Button { model.deleteNode(n.id) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).foregroundStyle(.secondary)
                }
            }
        }
    }
    func add() {
        let t = draft.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
        model.addNode(project: projectId, text: t, kind: kind); draft = ""
    }
}
