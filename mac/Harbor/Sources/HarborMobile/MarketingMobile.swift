import SwiftUI
import HarborDesign
import HarborMarketing

private func copyText(_ s: String) {
    #if os(iOS)
    UIPasteboard.general.string = s
    #else
    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
    #endif
}
private func compact(_ n: Int) -> String { n >= 1000 ? String(format: "%.1fk", Double(n) / 1000) : "\(n)" }
private func usd(_ v: Double) -> String { v.formatted(.currency(code: "USD").precision(.fractionLength(v == v.rounded() ? 0 : 2))) }
private extension Date {
    var dayText: String { formatted(.dateTime.month(.abbreviated).day()) }
    var timeText: String { formatted(date: .omitted, time: .shortened) }
}
private extension IdeaStatus {
    var tint: Color { switch self { case .idea: Brand.mute; case .ready: Brand.waiting; case .recorded: Brand.pr; case .edited: Brand.tasks; case .posted: Brand.dirty; case .reposting: Brand.accentText } }
}

enum MKRoute: String, CaseIterable, Hashable, Identifiable {
    case library, record, calendar, posts, scoreboard, inbox, outreach, funnel, truth
    var id: String { rawValue }
    var title: String { switch self { case .library: "Content library"; case .record: "Recording queue"; case .calendar: "Calendar"; case .posts: "Posts and numbers"; case .scoreboard: "Scoreboard"
        case .inbox: "Engagement inbox"; case .outreach: "Outreach"; case .funnel: "Funnel"; case .truth: "Product truth list" } }
    var symbol: String { switch self { case .library: "books.vertical"; case .record: "video"; case .calendar: "calendar"; case .posts: "list.bullet.rectangle"; case .scoreboard: "trophy"
        case .inbox: "bubble.left.and.bubble.right"; case .outreach: "person.2"; case .funnel: "chart.bar.xaxis"; case .truth: "checkmark.shield" } }
}

/// Marketing on the iPhone and iPad: a read-only copy of the Mac's hub. Edits, scheduling and imports happen on the Mac.
struct MarketingMobileView: View {
    @ObservedObject var store: PhoneStore
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if store.sample { SampleBanner() }
                    if let m = store.marketing { Overview(m: m, now: Date()) } else { Empty().padding(.top, 40) }
                }.padding(.horizontal, 16).padding(.vertical, 20).frame(maxWidth: 900).frame(maxWidth: .infinity)
            }
            .background(Brand.bg).refreshable { await store.refresh() }
            .navigationTitle("Marketing")
            .navigationDestination(for: MKRoute.self) { r in
                if let m = store.marketing { MKScreen(route: r, m: m) }
            }
        }
    }
    private struct Empty: View {
        var body: some View {
            VStack(spacing: 10) {
                Image(systemName: "megaphone").font(.system(size: 40)).foregroundStyle(Brand.accent)
                Text("Nothing from Marketing yet").font(HarborFont.display(22)).foregroundStyle(Brand.fg)
                Text("Open Harbor on your Mac and let it sync. The Mac sends a read-only copy of your content library, calendar, posts and funnel. Turn it off in Settings on the Mac if you do not want it here.")
                    .font(.footnote).foregroundStyle(Brand.mute).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity)
        }
    }
}

private struct Overview: View {
    let m: MarketingSnapshot; let now: Date
    var body: some View {
        let ready = m.queue.count, due = m.log.filter { !$0.dueWindows(now: now).isEmpty }.count, newC = m.comments.filter { $0.status == .new }.count
        let next7 = m.schedule.filter { $0.status == .scheduled && $0.date >= now && $0.date < now.addingTimeInterval(7 * 86400) }.count
        let todo = m.outreach.filter { $0.status == .todo }.count, f = m.funnelTotals
        VStack(spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                Card { Stat(label: "Ready to record", value: "\(ready)", tint: ready > 0 ? Brand.waiting : Brand.fg) }
                Card { Stat(label: "Posting this week", value: "\(next7)") }
                Card { Stat(label: "Numbers due", value: "\(due)", tint: due > 0 ? Brand.waiting : Brand.fg) }
                Card { Stat(label: "New comments", value: "\(newC)", tint: newC > 0 ? Brand.accentText : Brand.fg) }
                Card { Stat(label: "Outreach to do", value: "\(todo)") }
                Card { VStack(alignment: .leading, spacing: 6) { Stat(label: "Founding 50", value: "\(f.foundingSold) / 50"); ProgressView(value: Double(f.foundingSold), total: 50).tint(Brand.accent) } }
            }
            if m.pendingSuggestions > 0 { Banner(text: "\(m.pendingSuggestions) suggestion\(m.pendingSuggestions == 1 ? "" : "s") from your agent waiting for approval on the Mac.", color: Brand.accentText) }
            VStack(spacing: 0) {
                ForEach(MKRoute.allCases) { r in
                    NavigationLink(value: r) {
                        HStack(spacing: 12) {
                            Image(systemName: r.symbol).frame(width: 26).foregroundStyle(Brand.accentText)
                            Text(r.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Brand.fg)
                            Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Brand.mute)
                        }.padding(14).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if r != MKRoute.allCases.last { Divider().overlay(Brand.line) }
                }
            }.background(Brand.panel, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.line))
            Text("Read only. Import, schedule and edit on the Mac. Updated \(relative(m.generatedAt)).").font(.footnote).foregroundStyle(Brand.mute)
        }
    }
}

private struct MKScreen: View {
    let route: MKRoute; let m: MarketingSnapshot
    var body: some View {
        ScrollView { VStack(spacing: 12) { content }.padding(.horizontal, 16).padding(.vertical, 16).frame(maxWidth: 900).frame(maxWidth: .infinity) }
            .background(Brand.bg).navigationTitle(route.title)
    }
    @ViewBuilder private var content: some View {
        switch route {
        case .library: LibraryM(m: m)
        case .record: RecordM(m: m)
        case .calendar: CalendarM(m: m)
        case .posts: PostsM(m: m)
        case .scoreboard: ScoreboardM(m: m)
        case .inbox: InboxM(m: m)
        case .outreach: OutreachM(m: m)
        case .funnel: FunnelM(m: m)
        case .truth: TruthM(m: m)
        }
    }
}

private struct Note: View { let text: String; var body: some View { Text(text).font(.footnote).foregroundStyle(Brand.mute).frame(maxWidth: .infinity, alignment: .leading) } }
private func pill(_ t: String, _ c: Color) -> some View { Chip(text: t, color: c) }

// MARK: Library

private struct LibraryM: View {
    let m: MarketingSnapshot
    @State private var query = ""; @State private var cat: IdeaCategory?; @State private var lang: Language?; @State private var status: IdeaStatus?; @State private var flag = "all"
    @State private var open: Idea?
    private var list: [Idea] {
        m.ideas.filter { i in (cat == nil || i.category == cat) && (lang == nil || i.language == lang) && (status == nil || i.status == status)
            && (flag == "all" || (flag == "verify" && i.verify) || (flag == "hold" && i.hold))
            && (query.isEmpty || i.id.localizedCaseInsensitiveContains(query) || i.hook.localizedCaseInsensitiveContains(query)) }
    }
    var body: some View {
        TextField("Search ideas", text: $query).textFieldStyle(.roundedBorder)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                Menu { Button("All categories") { cat = nil }; ForEach(IdeaCategory.allCases) { c in Button(c.title) { cat = c } } } label: { pill(cat?.title ?? "Category", cat == nil ? Brand.mute : Brand.accentText) }
                Menu { Button("Any language") { lang = nil }; ForEach(Language.allCases) { l in Button(l.title) { lang = l } } } label: { pill(lang?.title ?? "Language", lang == nil ? Brand.mute : Brand.accentText) }
                Menu { Button("Any status") { status = nil }; ForEach(IdeaStatus.allCases) { s in Button(s.title) { status = s } } } label: { pill(status?.title ?? "Status", status == nil ? Brand.mute : Brand.accentText) }
                Menu { Button("All flags") { flag = "all" }; Button("VERIFY") { flag = "verify" }; Button("HOLD") { flag = "hold" } } label: { pill(flag == "all" ? "Flags" : flag.uppercased(), flag == "all" ? Brand.mute : Brand.waiting) }
            }
        }
        Note(text: "\(list.count) of \(m.ideas.count) ideas")
        ForEach(list) { i in
            Button { open = i } label: {
                Card {
                    HStack(alignment: .firstTextBaseline) { Text(i.id).font(.system(size: 12, design: .monospaced)).foregroundStyle(Brand.accentText); Spacer(); pill(i.status.title, i.status.tint) }
                    Text(i.hook.isEmpty ? "(no hook)" : i.hook).font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.fg).multilineTextAlignment(.leading)
                    HStack(spacing: 6) { pill(i.category.title, Brand.pr); pill(i.language == .es ? "Spanish" : "English", Brand.tasks); if i.verify { pill("VERIFY", Brand.waiting) }; if i.hold { pill("HOLD", Brand.ci) } }
                }
            }.buttonStyle(.plain)
        }
        .sheet(item: $open) { IdeaDetailM(idea: $0, fileName: m.fileNames[$0.id]) }
    }
}

private struct IdeaDetailM: View {
    let idea: Idea; let fileName: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 6) { pill(idea.status.title, idea.status.tint); pill(idea.category.title, Brand.pr); pill(idea.language == .es ? "Spanish" : "English", Brand.tasks); if idea.verify { pill("VERIFY", Brand.waiting) }; if idea.hold { pill("HOLD", Brand.ci) } }
                    Text(idea.hook).font(HarborFont.display(24)).foregroundStyle(Brand.fg)
                    Card { SectionLabel("Story brief"); Text(idea.brief).foregroundStyle(Brand.fg).textSelection(.enabled); Button("Copy brief") { copyText(idea.hook + "\n\n" + idea.brief) }.buttonStyle(.bordered) }
                    if !idea.proof.isEmpty { Card { SectionLabel("Proof on screen"); Text(idea.proof).foregroundStyle(Brand.fg) } }
                    if let f = fileName { Card { SectionLabel("Next file name"); Text(f).font(.system(size: 13, design: .monospaced)).foregroundStyle(Brand.fg).textSelection(.enabled); Button("Copy file name") { copyText(f) }.buttonStyle(.bordered) } }
                    if !idea.versions.isEmpty { Card { SectionLabel("Formats"); ForEach(idea.versions) { v in HStack { Text(v.kind.title).foregroundStyle(Brand.fg); Spacer(); pill(v.state.rawValue.capitalized, v.state == .posted ? Brand.dirty : Brand.mute) } } } }
                    if !idea.note.isEmpty { Card { SectionLabel("Notes"); Text(idea.note).foregroundStyle(Brand.fg) } }
                }.padding(16)
            }.background(Brand.bg).navigationTitle(idea.id)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: Record

private struct RecordM: View {
    let m: MarketingSnapshot
    @State private var open: Idea?
    var body: some View {
        let q = m.queue.compactMap { id in m.ideas.first { $0.id == id } }
        if q.isEmpty { Note(text: "Nothing is ready to record. Mark ideas Ready on the Mac.") }
        ForEach(Array(q.enumerated()), id: \.element.id) { n, i in
            Button { open = i } label: {
                Card {
                    HStack { Text("#\(n + 1)").font(.system(size: 12, design: .monospaced)).foregroundStyle(Brand.mute); Text(i.id).font(.system(size: 12, design: .monospaced)).foregroundStyle(Brand.accentText); Spacer(); if i.verify { pill("VERIFY", Brand.waiting) } }
                    Text(i.hook).font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.fg).multilineTextAlignment(.leading)
                    if let f = m.fileNames[i.id] { Text(f).font(.system(size: 11, design: .monospaced)).foregroundStyle(Brand.mute) }
                }
            }.buttonStyle(.plain)
        }
        .sheet(item: $open) { Teleprompter(idea: $0, fileName: m.fileNames[$0.id]) }
        Note(text: "Raw clips go in ~/Desktop/HarborContent/raw/ on the Mac.")
    }
}

/// The brief in big type for reading while you record. Tap to start and stop the scroll.
private struct Teleprompter: View {
    let idea: Idea; let fileName: String?
    @Environment(\.dismiss) private var dismiss
    @State private var size = 30.0; @State private var speed = 35.0; @State private var offset = 0.0; @State private var running = false
    private let tick = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: size * 0.8) {
                    Text(idea.hook).font(.system(size: size * 1.15, weight: .heavy))
                    Text(idea.brief).font(.system(size: size, weight: .semibold))
                    if !idea.proof.isEmpty { Text("ON SCREEN: " + idea.proof).font(.system(size: size * 0.7, weight: .bold)).foregroundStyle(Color.orange) }
                }.foregroundStyle(.white).padding(.horizontal, 20).frame(width: geo.size.width, alignment: .leading).offset(y: geo.size.height * 0.3 - offset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
            }.background(Color.black).contentShape(Rectangle()).onTapGesture { running.toggle() }
            VStack(spacing: 8) {
                HStack { Button(running ? "Pause" : "Start") { running.toggle() }.buttonStyle(.borderedProminent).tint(Brand.accent); Button("Top") { offset = 0; running = false }.buttonStyle(.bordered); Spacer(); Button("Close") { dismiss() }.buttonStyle(.bordered) }
                HStack { Image(systemName: "gauge.with.dots.needle.33percent"); Slider(value: $speed, in: 10...120); Image(systemName: "textformat.size"); Slider(value: $size, in: 20...64) }.foregroundStyle(Brand.mute)
            }.padding(12).background(Brand.bg)
        }.onReceive(tick) { _ in if running { offset += speed / 30 } }
    }
}

// MARK: Calendar

private struct CalendarM: View {
    let m: MarketingSnapshot
    @State private var channel: Channel?
    var body: some View {
        let now = Date(), start = Calendar.current.startOfDay(for: now.addingTimeInterval(-14 * 86400))
        let items = m.schedule.filter { $0.date >= start && (channel == nil || $0.channel == channel) }.sorted { $0.date < $1.date }
        let linked = Set(m.schedule.compactMap(\.logID))
        let posted = m.log.filter { $0.date >= start && (channel == nil || $0.channel == channel) && !linked.contains($0.id) }
        let days = Dictionary(grouping: items.map { Row(id: $0.id, date: $0.date, channel: $0.channel, account: $0.accountID, text: "\($0.ideaID) · \($0.repost == 0 ? "R0" : "R\($0.repost)") · \($0.kind.title)", status: $0.status) }
            + posted.map { Row(id: "l" + $0.id, date: $0.date, channel: $0.channel, account: $0.accountID, text: $0.ideaID ?? "Posted", status: .posted) }, by: { Calendar.current.startOfDay(for: $0.date) })
        ScrollView(.horizontal, showsIndicators: false) {
            HStack { Button { channel = nil } label: { pill("All", channel == nil ? Brand.accentText : Brand.mute) }
                ForEach(Channel.allCases) { c in Button { channel = c } label: { pill(c.title, channel == c ? Brand.accentText : Brand.mute) } } }
        }
        Note(text: "Posts on the two X accounts are kept \(m.spacingHours.formatted()) hours apart.")
        if days.isEmpty { Note(text: "Nothing scheduled or posted in this range.") }
        ForEach(days.keys.sorted(), id: \.self) { d in
            Card {
                Text(d.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).font(.system(size: 14, weight: .bold)).foregroundStyle(Calendar.current.isDateInToday(d) ? Brand.accentText : Brand.fg)
                ForEach((days[d] ?? []).sorted { $0.date < $1.date }) { r in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(r.date.timeText).font(.system(size: 12, design: .monospaced)).foregroundStyle(Brand.mute).frame(width: 64, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.text).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(r.status == .skipped ? Brand.mute : Brand.fg).strikethrough(r.status == .skipped)
                            Text(m.accounts.first { $0.id == r.account }?.label ?? r.channel.title).font(.footnote).foregroundStyle(Brand.mute)
                        }
                        Spacer(); if r.status == .posted { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.dirty) }
                    }
                }
            }
        }
    }
    struct Row: Identifiable { let id: String; let date: Date; let channel: Channel; let account: String; let text: String; let status: ScheduleStatus }
}

// MARK: Posts

private struct PostsM: View {
    let m: MarketingSnapshot
    var body: some View {
        let now = Date(), rows = m.log.sorted { $0.date > $1.date }
        if rows.isEmpty { Note(text: "No posts logged yet.") }
        ForEach(rows) { e in
            let due = Set(e.dueWindows(now: now))
            Card {
                HStack { pill(e.channel.title, Brand.pr); Text(m.accounts.first { $0.id == e.accountID }?.handle ?? e.accountID).font(.footnote).foregroundStyle(Brand.mute); Spacer(); Text(e.date.dayText).font(.footnote).foregroundStyle(Brand.mute) }
                if let id = e.ideaID { Text("\(id) · \(m.ideas.first { $0.id == id }?.hook ?? "")").font(.system(size: 14, weight: .semibold)).foregroundStyle(Brand.fg) }
                else { Text(e.caption.isEmpty ? "No idea linked" : e.caption).font(.system(size: 13)).foregroundStyle(Brand.waiting) }
                HStack(spacing: 6) {
                    ForEach(MetricWindow.allCases) { w in
                        if let v = e.metrics(w)?.views { pill("\(w.short) \(compact(v))", Brand.dirty) } else if due.contains(w) { pill("\(w.short) due", Brand.waiting) } else { pill("\(w.short) –", Brand.mute) }
                    }
                    if let v = e.latest?.views { pill("now \(compact(v))", Brand.pr) }
                }
                if let u = webURL(e.link) { Link("Open post", destination: u).font(.footnote.weight(.semibold)).tint(Brand.accentText) }
            }
        }
    }
}

// MARK: Scoreboard

private struct ScoreboardM: View {
    let m: MarketingSnapshot
    @State private var window = "d7"; @State private var dim = "hook"
    var body: some View {
        let s = m.scoreboards[window] ?? m.scoreboards["d7"]
        Picker("Window", selection: $window) { ForEach(MetricWindow.allCases) { Text("At \($0.short)").tag($0.rawValue) }; Text("Latest").tag("latest") }.pickerStyle(.segmented)
        Note(text: window == "latest" ? "Newest numbers, whatever the post's age." : "Only numbers taken at this mark, so young and old posts compare fairly.")
        if let s, !s.posts.isEmpty {
            Card { SectionLabel("Double down: 2× the account's median")
                if s.doubleDown.isEmpty { Note(text: "Nothing beats its account's median by 2× yet.") }
                ForEach(s.doubleDown) { row($0) } }
            Card { SectionLabel("Best"); ForEach(s.best) { row($0) } }
            Card { SectionLabel("Worst"); ForEach(s.worst) { row($0) } }
            Card {
                Picker("By", selection: $dim) { Text("Hook").tag("hook"); Text("Category").tag("cat"); Text("Format").tag("fmt"); Text("Channel").tag("ch"); Text("App").tag("app") }.pickerStyle(.segmented)
                let g = dim == "hook" ? s.byHook : dim == "cat" ? s.byCategory : dim == "fmt" ? s.byFormat : dim == "ch" ? s.byChannel : s.byApp, top = max(g.map(\.medianViews).max() ?? 1, 1)
                ForEach(g) { x in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(x.key).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.fg).lineLimit(2)
                        GeometryReader { geo in Capsule().fill(Brand.accent).frame(width: max(4, geo.size.width * x.medianViews / top), height: 7) }.frame(height: 7)
                        Text("median \(Int(x.medianViews)) · \(x.posts) post\(x.posts == 1 ? "" : "s")").font(.footnote).foregroundStyle(Brand.mute)
                    }
                }
            }
            Card { SectionLabel("Median views per account, by week")
                ForEach(s.accountMedians.keys.sorted(), id: \.self) { a in
                    HStack { Text(m.accounts.first { $0.id == a }?.label ?? a).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.fg); Spacer()
                        Sparkline((s.accountMedians[a] ?? []).map(\.medianViews), color: Brand.accent).frame(width: 90, height: 26) }
                } }
        } else { Note(text: "No post has views recorded at this mark yet.") }
        Card { SectionLabel("Followers per account, per week")
            ForEach(m.accounts) { a in
                let pts = (s?.followers[a.id] ?? []).sorted { $0.weekStart < $1.weekStart }
                HStack { Text(a.label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.fg); Spacer()
                    if pts.count > 1 { Sparkline(pts.map { Double($0.count) }, color: Brand.dirty).frame(width: 70, height: 24) }
                    Text(pts.last.map { "\($0.count)" } ?? "–").font(.system(size: 13, design: .monospaced)).foregroundStyle(Brand.mute) }
            } }
    }
    private func row(_ p: ScoredPost) -> some View {
        HStack(spacing: 10) {
            Text(compact(p.views)).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(Brand.fg).frame(width: 52, alignment: .trailing)
            VStack(alignment: .leading, spacing: 1) { Text(p.hook.isEmpty ? (p.ideaID ?? "Post") : p.hook).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.fg).lineLimit(2)
                Text("\(p.channel) · \(p.date.dayText)").font(.footnote).foregroundStyle(Brand.mute) }
            Spacer(minLength: 4); if let r = p.vsMedian { pill(String(format: "%.1f×", r), p.beatsMedian2x ? Brand.dirty : Brand.mute) }
        }
    }
}

// MARK: Inbox, outreach

private struct InboxM: View {
    let m: MarketingSnapshot
    @State private var filter: CommentStatus? = .new
    var body: some View {
        Picker("Status", selection: $filter) { Text("New").tag(Optional(CommentStatus.new)); Text("Replied").tag(Optional(CommentStatus.replied)); Text("Skipped").tag(Optional(CommentStatus.skipped)); Text("All").tag(Optional<CommentStatus>.none) }.pickerStyle(.segmented)
        Note(text: "Nothing is posted for you. Copy a draft, send it yourself, then mark it replied on the Mac.")
        let rows = m.comments.filter { filter == nil || $0.status == filter }
        if rows.isEmpty { Note(text: "Nothing here.") }
        ForEach(rows) { c in
            Card {
                HStack { pill(c.channel.title, Brand.pr); Text(c.author.isEmpty ? "Someone" : c.author).font(.system(size: 14, weight: .bold)).foregroundStyle(Brand.fg); Spacer(); if c.status != .new { pill(c.status.rawValue.capitalized, c.status == .replied ? Brand.dirty : Brand.mute) } }
                Text(c.text).foregroundStyle(Brand.fg).textSelection(.enabled)
                if !c.draft.isEmpty { SectionLabel("Your drafted reply"); Text(c.draft).foregroundStyle(Brand.fg).textSelection(.enabled); Button("Copy reply") { copyText(c.draft) }.buttonStyle(.bordered) }
                else { Note(text: "No reply drafted yet.") }
                if let u = webURL(c.link.isEmpty ? c.postLink : c.link) { Link("Open it", destination: u).font(.footnote.weight(.semibold)).tint(Brand.accentText) }
            }
        }
    }
}

private struct OutreachM: View {
    let m: MarketingSnapshot
    var body: some View {
        if m.outreach.isEmpty { Note(text: "No threads or people tracked.") }
        ForEach(m.outreach) { o in
            Card {
                HStack { pill(o.platform.title, Brand.accentText); pill(o.mode.title, Brand.pr); Spacer(); pill(o.status.title, o.status == .converted ? Brand.dirty : o.status == .todo ? Brand.waiting : Brand.pr) }
                Text(o.who.isEmpty ? "(untitled)" : o.who).font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.fg)
                if !o.problem.isEmpty { Text(o.problem).font(.footnote).foregroundStyle(Brand.mute) }
                if !o.draft.isEmpty { SectionLabel("Draft"); Text(o.draft).foregroundStyle(Brand.fg).textSelection(.enabled); Button("Copy draft") { copyText(o.draft) }.buttonStyle(.bordered) }
                if let u = webURL(o.link) { Link("Open", destination: u).font(.footnote.weight(.semibold)).tint(Brand.accentText) }
            }
        }
        Card { SectionLabel("Skip list: competitors, never contacted")
            if m.skipList.isEmpty { Note(text: "Empty.") }
            ForEach(m.skipList) { s in VStack(alignment: .leading) { Text(s.handle).font(.system(size: 14, weight: .semibold)).foregroundStyle(Brand.fg); if !s.note.isEmpty { Text(s.note).font(.footnote).foregroundStyle(Brand.mute) } } } }
    }
}

// MARK: Funnel, truth

private struct FunnelM: View {
    let m: MarketingSnapshot
    var body: some View {
        let f = m.funnelTotals
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            Card { Stat(label: "Site visits", value: "\(f.visits)") }
            Card { Stat(label: "Trials started", value: "\(f.trialsStarted)") }
            Card { Stat(label: "Trials activated", value: "\(f.trialsActivated)") }
            Card { Stat(label: "Paid", value: "\(f.paid)") }
            Card { Stat(label: "Revenue", value: usd(f.revenue)) }
            Card { VStack(alignment: .leading, spacing: 6) { Stat(label: "Founding 50", value: "\(f.foundingSold) / 50"); ProgressView(value: Double(f.foundingSold), total: 50).tint(Brand.accent); Text("\(f.foundingLeft) left").font(.footnote).foregroundStyle(Brand.mute) } }
        }
        Card { SectionLabel("Week by week")
            if m.funnel.isEmpty { Note(text: "No weeks entered on the Mac yet.") }
            ForEach(m.funnel.sorted { $0.weekStart > $1.weekStart }.prefix(12)) { w in
                VStack(alignment: .leading, spacing: 2) {
                    Text("Week of \(w.weekStart.dayText) · \(w.app)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.fg)
                    Text("\(w.visits) visits · \(w.trialsStarted) trials · \(w.trialsActivated) activated · \(w.foundingSold)/50 seats · \(w.paid) paid · \(usd(w.revenue))").font(.footnote).foregroundStyle(Brand.mute)
                }
            } }
        Card { SectionLabel("What brought them in")
            if m.attribution.isEmpty { Note(text: "No conversions linked yet.") }
            ForEach(m.attribution) { a in VStack(alignment: .leading, spacing: 2) { Text(a.label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.fg).lineLimit(2)
                Text("\(a.conversions) conversion\(a.conversions == 1 ? "" : "s") · \(a.paid) paid · \(usd(a.revenue))").font(.footnote).foregroundStyle(Brand.mute) } } }
    }
}

private struct TruthM: View {
    let m: MarketingSnapshot
    var body: some View {
        ForEach(m.apps) { app in
            Card {
                Text(app.name).font(HarborFont.display(20)).foregroundStyle(Brand.fg)
                SectionLabel("Approved claims")
                ForEach(m.claims.filter { $0.app == app.name && $0.kind == .approved }) { c in Label(c.text, systemImage: "checkmark.circle.fill").foregroundStyle(Brand.fg).font(.system(size: 14)).symbolRenderingMode(.multicolor) }
                SectionLabel("Banned claims")
                ForEach(m.claims.filter { $0.app == app.name && $0.kind == .banned }) { c in VStack(alignment: .leading) { Label(c.text, systemImage: "xmark.circle.fill").foregroundStyle(Brand.ci).font(.system(size: 14)); if !c.note.isEmpty { Text(c.note).font(.footnote).foregroundStyle(Brand.mute) } } }
                SectionLabel("Pricing")
                ForEach(m.prices.filter { $0.app == app.name }) { p in HStack { Text(p.plan).foregroundStyle(Brand.fg); Spacer(); Text(p.price).font(.system(size: 13, design: .monospaced)).foregroundStyle(Brand.mute) } }
            }
        }
        Note(text: "Content is checked against this list before it goes on the calendar, on the Mac.")
    }
}
