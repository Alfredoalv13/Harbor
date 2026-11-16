import SwiftUI
import HarborDesign
import HarborMarketing

enum MKTab: String, CaseIterable, Identifiable {
    case library, record, calendar, log, scoreboard, inbox, outreach, funnel, truth, feed
    var id: String { rawValue }
    var title: String {
        switch self { case .library: "Library"; case .record: "Record"; case .calendar: "Calendar"; case .log: "Posts"; case .scoreboard: "Scoreboard"; case .inbox: "Inbox"
        case .outreach: "Outreach"; case .funnel: "Funnel"; case .truth: "Truth list"; case .feed: "Agent feed" }
    }
}

/// The Marketing hub: content library, recording queue, calendar, posting log, scoreboard, inbox, outreach, funnel, product truth and the agent feed.
struct MarketingView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var mk: MarketingModel
    @AppStorage("marketing.tab") private var tab: MKTab = .library

    private func title(_ t: MKTab) -> String {
        switch t {
        case .inbox: mk.newComments > 0 ? "Inbox · \(mk.newComments)" : "Inbox"
        case .log: mk.metricsDue > 0 ? "Posts · \(mk.metricsDue) due" : "Posts"
        case .feed: mk.pendingSuggestions > 0 ? "Agent feed · \(mk.pendingSuggestions)" : "Agent feed"
        default: t.title }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("CONTENT, POSTS AND WHAT WORKS").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary)
                Text("Marketing").font(HarborFont.display(28)).foregroundStyle(HarborColor.text)
            }
            ScrollView(.horizontal, showsIndicators: false) { Segmented(items: MKTab.allCases.map { (title($0), $0) }, selection: $tab) }
            if mk.demo {
                HStack(spacing: 10) {
                    Image(systemName: "theatermasks.fill").foregroundStyle(HarborColor.accentText)
                    Text("Demo content. Every name, number and post here is invented. Your real marketing data is untouched.").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.text)
                    Spacer()
                    Button("Reset demo") { mk.setDemo(true, reset: true) }.buttonStyle(HarborButtonStyle(primary: false))
                    Button("Exit demo") { mk.setDemo(false) }.buttonStyle(HarborButtonStyle())
                }.padding(.horizontal, 12).padding(.vertical, 8).background(HarborColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            }
            if !mk.notice.isEmpty {
                HStack { Text(mk.notice).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary); Spacer(); Button { mk.notice = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary) }
                    .padding(.horizontal, 12).padding(.vertical, 8).background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 10))
            }
            Group {
                switch tab {
                case .library: LibraryTab(mk: mk)
                case .record: RecordTab(mk: mk)
                case .calendar: CalendarTab(mk: mk)
                case .log: PostsTab(mk: mk)
                case .scoreboard: ScoreboardTab(mk: mk)
                case .inbox: InboxTab(mk: mk)
                case .outreach: OutreachTab(mk: mk)
                case .funnel: FunnelTab(mk: mk)
                case .truth: TruthTab(mk: mk)
                case .feed: FeedTab(mk: mk)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 24).padding(.top, 62).padding(.bottom, 20)
        .background(HarborColor.canvas.ignoresSafeArea())
    }
}

// MARK: Shared pieces

extension Channel {
    var color: Color { switch self { case .x: HarborColor.text; case .instagram: Color(boxHex: 0xD4506A); case .linkedin: HarborColor.pr; case .youtube: HarborColor.ci; case .tiktok: HarborColor.dirty } }
}
extension IdeaStatus {
    var color: Color { switch self { case .idea: HarborColor.quiet; case .ready: HarborColor.waiting; case .recorded: HarborColor.pr; case .edited: HarborColor.tasks; case .posted: HarborColor.dirty; case .reposting: HarborColor.accentText } }
}

struct MKPanel<Content: View>: View {
    var title: String? = nil; var trailing: AnyView? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || trailing != nil { HStack { if let title { Text(title).font(HarborFont.mono(10.5, weight: .bold)).foregroundStyle(HarborColor.textSecondary) }; Spacer(); trailing } }
            content
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
    }
}

struct MKEmpty: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6) }
}

struct CopyButton: View {
    let text: String; var label = "Copy"
    @State private var done = false
    var body: some View {
        Button { copyToPasteboard(text); done = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { done = false } } label: { Label(done ? "Copied" : label, systemImage: done ? "checkmark" : "doc.on.doc") }
            .buttonStyle(HarborButtonStyle(primary: false))
    }
}

/// A labelled text field or editor.
struct MKText: View {
    let label: String; @Binding var text: String; var lines = 1
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(HarborFont.mono(10, weight: .bold)).foregroundStyle(HarborColor.textSecondary)
            if lines > 1 { TextEditor(text: $text).font(.system(size: 13)).frame(minHeight: CGFloat(lines) * 18).padding(4).scrollContentBackground(.hidden)
                .background(HarborColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(HarborColor.line)) }
            else { TextField("", text: $text).textFieldStyle(.roundedBorder) }
        }
    }
}

struct MKSheet<Content: View>: View {
    let title: String; var width: CGFloat = 560
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(title).font(HarborFont.display(20)).foregroundStyle(HarborColor.text); Spacer(); Button("Done") { dismiss() }.buttonStyle(HarborButtonStyle()).keyboardShortcut(.defaultAction) }.padding(18)
            Divider()
            ScrollView { content.padding(18).frame(maxWidth: .infinity, alignment: .leading) }
        }.frame(width: width, height: 640).background(HarborColor.canvas)
    }
}

extension Date {
    var mkDay: String { formatted(.dateTime.month(.abbreviated).day()) }
    var mkTime: String { formatted(date: .omitted, time: .shortened) }
}

// MARK: Library

struct LibraryTab: View {
    @ObservedObject var mk: MarketingModel
    @State private var query = ""
    @State private var cat: IdeaCategory?
    @State private var lang: Language?
    @State private var status: IdeaStatus?
    @State private var flag = "all"
    @State private var app = "all"
    @State private var editing: String?
    @State private var creating = false

    private var list: [Idea] {
        mk.data.ideas.filter { i in
            (cat == nil || i.category == cat) && (lang == nil || i.language == lang) && (status == nil || i.status == status) && (app == "all" || i.app == app)
                && (flag == "all" || (flag == "verify" && i.verify) || (flag == "hold" && i.hold))
                && (query.isEmpty || i.id.localizedCaseInsensitiveContains(query) || i.hook.localizedCaseInsensitiveContains(query) || i.brief.localizedCaseInsensitiveContains(query))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 6) { Image(systemName: "magnifyingglass").foregroundStyle(HarborColor.textSecondary); TextField("Search ideas", text: $query).textFieldStyle(.plain) }
                    .padding(.horizontal, 12).frame(width: 240, height: 34).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(HarborColor.line))
                Text("\(list.count) of \(mk.data.ideas.count)").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary)
                Spacer()
                Button("Import ideas.json…") { pickFile() }.buttonStyle(HarborButtonStyle(primary: false)).disabled(mk.demo)
                if !mk.demo { Button("Demo") { mk.setDemo(true) }.buttonStyle(HarborButtonStyle(primary: false)).help("Show invented sample content, kept apart from your real data") }
                Button("New idea") { creating = true }.buttonStyle(HarborButtonStyle())
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Segmented(items: [("All", Optional<IdeaCategory>.none)] + IdeaCategory.allCases.map { ($0.title, Optional($0)) }, selection: $cat, compact: true)
                    Segmented(items: [("Any language", Optional<Language>.none)] + Language.allCases.map { ($0.title, Optional($0)) }, selection: $lang, compact: true)
                    Segmented(items: [("Any status", Optional<IdeaStatus>.none)] + IdeaStatus.allCases.map { ($0.title, Optional($0)) }, selection: $status, compact: true)
                    Segmented(items: [("All flags", "all"), ("VERIFY", "verify"), ("HOLD", "hold")], selection: $flag, compact: true)
                    if mk.data.apps.count > 1 { Picker("App", selection: $app) { Text("All apps").tag("all"); ForEach(mk.data.apps) { Text($0.name).tag($0.name) } }.labelsHidden().frame(width: 130) }
                }
            }
            if mk.data.ideas.isEmpty {
                MKPanel { VStack(alignment: .leading, spacing: 8) {
                    Text("No ideas yet").font(.system(size: 15, weight: .bold)).foregroundStyle(HarborColor.text)
                    Text("Import the content studio's ideas.json (the 279 ideas) so nothing is retyped, or add one by hand. Re-importing is safe: ideas already here keep their status, flags and versions.").font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary)
                    HStack { Button("Choose ideas.json…") { pickFile() }.buttonStyle(HarborButtonStyle()); Button("Show me demo content") { mk.setDemo(true) }.buttonStyle(HarborButtonStyle(primary: false)) }
                } }
            } else {
                ScrollView { LazyVStack(spacing: 8) { ForEach(list) { i in IdeaRow(mk: mk, idea: i).onTapGesture { editing = i.id } } }.padding(.bottom, 8) }
            }
        }
        .sheet(item: Binding(get: { editing.map { Wrapped(id: $0) } }, set: { editing = $0?.id })) { IdeaSheet(mk: mk, ideaID: $0.id) }
        .sheet(isPresented: $creating) { NewIdeaSheet(mk: mk) { editing = $0 } }
    }
    private func pickFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]; p.allowsMultipleSelection = false; p.message = "Choose the content studio's ideas.json"
        if p.runModal() == .OK, let u = p.url { mk.importIdeas(from: u) }
    }
}
struct Wrapped: Identifiable { let id: String }

struct IdeaRow: View {
    @ObservedObject var mk: MarketingModel; let idea: Idea
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(idea.id).font(HarborFont.mono(11.5)).foregroundStyle(HarborColor.accentText).frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                Text(idea.hook.isEmpty ? "(no hook yet)" : idea.hook).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(HarborColor.text).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    SignalPill(idea.app, color: HarborColor.quiet); SignalPill(idea.category.title, color: HarborColor.pr); SignalPill(idea.language == .es ? "Spanish" : "English", color: HarborColor.tasks)
                    if idea.verify { SignalPill("VERIFY", color: HarborColor.waiting) }
                    if idea.hold { SignalPill("HOLD", color: HarborColor.ci) }
                    if !idea.versions.isEmpty { Text(idea.versions.map { $0.kind.title }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(HarborColor.textSecondary).lineLimit(1) }
                }
            }
            Spacer(minLength: 8)
            Menu { ForEach(IdeaStatus.allCases) { s in Button(s.title) { mk.edit { $0.setStatus(idea.id, s) } } } } label: { SignalPill(idea.status.title, color: idea.status.color) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(12).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(HarborColor.line)).contentShape(Rectangle())
    }
}

struct NewIdeaSheet: View {
    @ObservedObject var mk: MarketingModel; var created: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var app = ""; @State private var hook = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New idea").font(HarborFont.display(20))
            Picker("App", selection: $app) { ForEach(mk.data.apps) { Text($0.name).tag($0.name) } }
            MKText(label: "Hook", text: $hook)
            Text("The id is assigned for you (\(mk.data.nextIdeaID(app: app.isEmpty ? (mk.data.apps.first?.name ?? "") : app))).").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
            HStack { Spacer(); Button("Cancel") { dismiss() }.buttonStyle(HarborButtonStyle(primary: false))
                Button("Create") { make() }.buttonStyle(HarborButtonStyle()).disabled(hook.trimmingCharacters(in: .whitespaces).isEmpty) }
        }.padding(20).frame(width: 440).onAppear { app = mk.data.apps.first?.name ?? "" }
    }
    private func make() {
        let id = mk.edit { d -> String in let a = app.isEmpty ? (d.apps.first?.name ?? "App") : app; let id = d.nextIdeaID(app: a); d.ideas.append(Idea(id: id, app: a, hook: hook)); return id }
        dismiss(); created(id)
    }
}

/// One idea: its text, flags, the formats it comes in, the recorded takes, and the content check.
struct IdeaSheet: View {
    @ObservedObject var mk: MarketingModel; let ideaID: String
    @State private var draft = Idea(id: "", app: "")
    @State private var loaded = false
    @State private var newKind: FormatKind = .mirrored
    var body: some View {
        MKSheet(title: ideaID, width: 640) {
            if loaded {
                VStack(alignment: .leading, spacing: 14) {
                    MKText(label: "Hook", text: $draft.hook)
                    MKText(label: "Story brief", text: $draft.brief, lines: 6)
                    MKText(label: "Proof to show on screen", text: $draft.proof, lines: 3)
                    HStack {
                        Picker("Category", selection: $draft.category) { ForEach(IdeaCategory.allCases) { Text($0.title).tag($0) } }
                        Picker("Language", selection: $draft.language) { ForEach(Language.allCases) { Text($0.title).tag($0) } }
                        Picker("Status", selection: $draft.status) { ForEach(IdeaStatus.allCases) { Text($0.title).tag($0) } }
                    }
                    HStack(spacing: 18) {
                        Toggle("VERIFY (a claim needs checking)", isOn: $draft.verify); Toggle("HOLD (do not post)", isOn: $draft.hold)
                    }
                    MKText(label: "Notes", text: $draft.note, lines: 2)
                    checks
                    formats
                    if !draft.takes.isEmpty {
                        MKPanel(title: "RECORDED TAKES") { ForEach(draft.takes, id: \.n) { Text("Take \($0.n) · \($0.file) · \($0.at.mkDay)").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary) } }
                    }
                    HStack { Button("Save") { save() }.buttonStyle(HarborButtonStyle()); Button("Revert") { load() }.buttonStyle(HarborButtonStyle(primary: false))
                        Spacer(); Button("Delete idea", role: .destructive) { mk.edit { d in d.ideas.removeAll { $0.id == ideaID }; d.schedule.removeAll { $0.ideaID == ideaID && $0.status == .scheduled } } }.buttonStyle(.plain).foregroundStyle(HarborColor.ci) }
                }
            }
        }
        .onAppear(perform: load).onDisappear { if loaded { save() } }
    }
    private func load() { if let i = mk.data.idea(ideaID) { draft = i; loaded = true } }
    private func save() { var i = draft; i.updatedAt = Date(); mk.edit { d in if let k = d.ideas.firstIndex(where: { $0.id == i.id }) { if i.status != .ready { i.queueRank = nil }; d.ideas[k] = i } } }

    private var checks: some View {
        let issues = TruthChecker.check(idea: draft, version: nil, data: mk.data)
        return Group {
            if !issues.isEmpty {
                MKPanel(title: "CONTENT CHECK") { ForEach(Array(issues.enumerated()), id: \.offset) { _, t in
                    Label(t.message, systemImage: t.severity == .block ? "xmark.octagon.fill" : "exclamationmark.triangle.fill").font(.system(size: 12.5)).foregroundStyle(t.severity == .block ? HarborColor.ci : HarborColor.waiting) } }
            }
        }
    }
    private var formats: some View {
        MKPanel(title: "FORMATS OF THIS IDEA", trailing: AnyView(HStack {
            Picker("", selection: $newKind) { ForEach(FormatKind.allCases) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 150)
            Button("Add") { draft.versions.append(IdeaVersion(kind: newKind)) }.buttonStyle(HarborButtonStyle(primary: false)) })) {
            if draft.versions.isEmpty { MKEmpty(text: "Video, mirrored video, new-hook video, single image, carousel and text post. Add the versions you plan to make; the repost planner uses them.") }
            ForEach($draft.versions) { $v in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(v.kind.title).font(.system(size: 13, weight: .bold)).foregroundStyle(HarborColor.text)
                        Picker("", selection: $v.state) { ForEach(VersionState.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }.labelsHidden().frame(width: 100)
                        Spacer(); Button { draft.versions.removeAll { $0.id == v.id } } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary)
                    }
                    if v.kind == .newHook { MKText(label: "New hook", text: Binding(get: { v.hook ?? "" }, set: { v.hook = $0 })) }
                    if v.kind == .text { MKText(label: "Post text", text: Binding(get: { v.text ?? "" }, set: { v.text = $0 }), lines: 3) }
                    MKText(label: "File or link", text: Binding(get: { v.file ?? "" }, set: { v.file = $0.isEmpty ? nil : $0 }))
                }.padding(.vertical, 4)
                Divider()
            }
        }
    }
}
