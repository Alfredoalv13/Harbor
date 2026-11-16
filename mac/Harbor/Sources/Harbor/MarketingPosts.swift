import SwiftUI
import HarborDesign
import HarborMarketing

private func compact(_ n: Int) -> String { n >= 10_000 ? String(format: "%.1fk", Double(n) / 1000) : n >= 1000 ? String(format: "%.1fk", Double(n) / 1000) : "\(n)" }

/// The posting log: one row per post, and the numbers at 24 hours, 7 days and 30 days.
struct PostsTab: View {
    @ObservedObject var mk: MarketingModel
    @State private var filter = "all"
    @State private var editing: String?
    @State private var adding = false

    private var rows: [PostLogEntry] {
        let now = Date()
        return mk.data.log.sorted { $0.date > $1.date }.filter {
            switch filter { case "due": !$0.dueWindows(now: now).isEmpty; case "unlinked": $0.ideaID == nil; default: true } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Segmented(items: [("All", "all"), ("Numbers due", "due"), ("No idea linked", "unlinked")], selection: $filter, compact: true)
                Text("\(rows.count) posts").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary)
                Spacer()
                if let t = mk.data.lastPostizImport { Text("Postiz read \(t.formatted(.relative(presentation: .named)))").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
                Button("Read Postiz now") { mk.importPostiz() }.buttonStyle(HarborButtonStyle(primary: false))
                Button("Add post") { adding = true }.buttonStyle(HarborButtonStyle())
            }
            if rows.isEmpty {
                MKPanel { MKEmpty(text: "No posts yet. Mark a scheduled item as posted, add one by hand (X numbers are yours to enter), or let Postiz bring in Instagram and LinkedIn.") }
            } else {
                ScrollView { LazyVStack(spacing: 8) { ForEach(rows) { e in row(e).onTapGesture { editing = e.id } } } }
            }
        }
        .sheet(item: Binding(get: { editing.map { Wrapped(id: $0) } }, set: { editing = $0?.id })) { PostSheet(mk: mk, id: $0.id) }
        .sheet(isPresented: $adding) { NewPostSheet(mk: mk) { editing = $0 } }
    }

    private func row(_ e: PostLogEntry) -> some View {
        let now = Date(), due = Set(e.dueWindows(now: now))
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) { Text(e.date.mkDay).font(.system(size: 13, weight: .bold)).foregroundStyle(HarborColor.text); Text(e.date.mkTime).font(.system(size: 11)).foregroundStyle(HarborColor.textSecondary) }.frame(width: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    SignalPill(e.channel.title, color: e.channel.color == HarborColor.text ? HarborColor.quiet : e.channel.color)
                    Text(mk.data.account(e.accountID)?.handle ?? e.accountID).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                    if let k = e.kind { Text(k.title).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
                }
                if let id = e.ideaID { Text("\(id) · \(mk.data.idea(id)?.hook ?? "")").font(.system(size: 13, weight: .semibold)).foregroundStyle(HarborColor.text).lineLimit(1) }
                else { Text(e.caption.isEmpty ? "No idea linked" : e.caption).font(.system(size: 12.5)).foregroundStyle(HarborColor.waiting).lineLimit(1) }
                HStack(spacing: 6) {
                    ForEach(MetricWindow.allCases) { w in
                        if let v = e.metrics(w)?.views { chip("\(w.short) \(compact(v))", HarborColor.dirty) }
                        else if due.contains(w) { chip("\(w.short) due", HarborColor.waiting) }
                        else { chip("\(w.short) –", HarborColor.quiet) }
                    }
                    if let v = e.latest?.views { chip("now \(compact(v))", HarborColor.pr) }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                if let u = webURL(e.link) { Link(destination: u) { Label("Open post", systemImage: "arrow.up.right.square").font(.system(size: 12, weight: .semibold)) }.foregroundStyle(HarborColor.accentText) }
                Text("by \(e.postedBy)").font(.system(size: 11)).foregroundStyle(HarborColor.textSecondary)
            }
        }
        .padding(12).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(HarborColor.line)).contentShape(Rectangle())
    }
    private func chip(_ t: String, _ c: Color) -> some View { Text(t).font(HarborFont.mono(10.5)).padding(.horizontal, 6).padding(.vertical, 2).foregroundStyle(c).background(c.opacity(0.14), in: Capsule()) }
}

struct NewPostSheet: View {
    @ObservedObject var mk: MarketingModel; var created: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var channel: Channel = .x; @State private var accountID = ""; @State private var date = Date(); @State private var link = ""
    @State private var ideaID = ""; @State private var kind: FormatKind = .text; @State private var by = "Me"
    private var accounts: [Account] { mk.data.accounts.filter { $0.channel == channel } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a post").font(HarborFont.display(20))
            HStack { Picker("Channel", selection: $channel) { ForEach(Channel.allCases) { Text($0.title).tag($0) } }.onChange(of: channel) { _, _ in accountID = accounts.first?.id ?? "" }
                Picker("Account", selection: $accountID) { ForEach(accounts) { Text($0.label).tag($0.id) } } }
            DatePicker("Posted", selection: $date)
            Picker("Idea", selection: $ideaID) { Text("None yet").tag(""); ForEach(mk.data.ideas) { Text("\($0.id) · \($0.hook.prefix(46))").tag($0.id) } }
            Picker("Version", selection: $kind) { ForEach(FormatKind.allCases) { Text($0.title).tag($0) } }
            MKText(label: "Link to the post", text: $link); MKText(label: "Posted by", text: $by)
            HStack { Spacer(); Button("Cancel") { dismiss() }.buttonStyle(HarborButtonStyle(primary: false)); Button("Add") { add() }.buttonStyle(HarborButtonStyle()).disabled(accountID.isEmpty) }
        }.padding(20).frame(width: 480).onAppear { accountID = accounts.first?.id ?? "" }
    }
    private func add() {
        let e = PostLogEntry(date: date, channel: channel, accountID: accountID, ideaID: ideaID.isEmpty ? nil : ideaID, kind: kind, link: link, postedBy: by)
        mk.edit { d in
            d.log.append(e)
            if let i = d.ideas.firstIndex(where: { $0.id == e.ideaID }), [.idea, .ready, .recorded, .edited].contains(d.ideas[i].status) { d.ideas[i].status = .posted }
        }
        dismiss(); created(e.id)
    }
}

/// One post: its details, and the numbers for each checkpoint.
struct PostSheet: View {
    @ObservedObject var mk: MarketingModel; let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var window = "d7"
    @State private var m = Metrics()
    @State private var loadedWindow = ""
    private var entry: PostLogEntry? { mk.data.log.first { $0.id == id } }
    private func bind(_ keyPath: WritableKeyPath<Metrics, Int?>) -> Binding<String> {
        Binding(get: { m[keyPath: keyPath].map(String.init) ?? "" }, set: { m[keyPath: keyPath] = Int($0.filter(\.isNumber)) })
    }
    var body: some View {
        MKSheet(title: "Post", width: 560) {
            if let e = entry {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Picker("Idea", selection: Binding(get: { e.ideaID ?? "" }, set: { v in mk.edit { d in if let k = d.log.firstIndex(where: { $0.id == id }) { d.log[k].ideaID = v.isEmpty ? nil : v } } })) {
                            Text("None").tag(""); ForEach(mk.data.ideas) { Text("\($0.id) · \($0.hook.prefix(40))").tag($0.id) } }
                        Picker("Version", selection: Binding(get: { e.kind }, set: { v in mk.edit { d in if let k = d.log.firstIndex(where: { $0.id == id }) { d.log[k].kind = v } } })) {
                            Text("Unknown").tag(FormatKind?.none); ForEach(FormatKind.allCases) { Text($0.title).tag(Optional($0)) } }
                    }
                    MKText(label: "Link", text: Binding(get: { e.link }, set: { v in mk.edit { d in if let k = d.log.firstIndex(where: { $0.id == id }) { d.log[k].link = v } } }))
                    MKText(label: "Posted by", text: Binding(get: { e.postedBy }, set: { v in mk.edit { d in if let k = d.log.firstIndex(where: { $0.id == id }) { d.log[k].postedBy = v } } }))
                    MKPanel(title: "NUMBERS") {
                        Segmented(items: MetricWindow.allCases.map { ("At \($0.short)", $0.rawValue) } + [("Latest", "latest")], selection: $window, compact: true)
                        let due = e.dueWindows(now: Date())
                        if !due.isEmpty { Label("Due now: \(due.map(\.short).joined(separator: ", ")). Check the post and enter what it shows.", systemImage: "clock.badge.exclamationmark").font(.system(size: 12.5)).foregroundStyle(HarborColor.waiting) }
                        Text("Enter the numbers as they stand \(window == "latest" ? "now" : "at the \(MetricWindow(rawValue: window)?.title ?? "") mark"), so posts compare fairly. Leave a box empty when you do not know it.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                            GridRow { num("Views or impressions", \.views); num("Likes", \.likes) }
                            GridRow { num("Replies or comments", \.replies); num("Reposts or shares", \.reposts) }
                            GridRow { num("Saves", \.saves); num("Profile visits", \.profileVisits) }
                            GridRow { num("Link clicks", \.linkClicks); num("Follows gained", \.follows) }
                        }
                        Button("Save numbers") { saveMetrics() }.buttonStyle(HarborButtonStyle())
                    }
                    Button("Delete this row", role: .destructive) { mk.edit { d in d.log.removeAll { $0.id == id }; for k in d.schedule.indices where d.schedule[k].logID == id { d.schedule[k].logID = nil; d.schedule[k].status = .scheduled } }; dismiss() }.buttonStyle(.plain).foregroundStyle(HarborColor.ci)
                }
                .onAppear { loadWindow() }.onChange(of: window) { _, _ in loadWindow() }
            }
        }
    }
    private func num(_ label: String, _ k: WritableKeyPath<Metrics, Int?>) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(label.uppercased()).font(HarborFont.mono(9.5, weight: .bold)).foregroundStyle(HarborColor.textSecondary); TextField("", text: bind(k)).textFieldStyle(.roundedBorder).frame(width: 150) }
    }
    private func loadWindow() { m = entry?.metrics[window] ?? Metrics() }
    private func saveMetrics() {
        var out = m; out.at = Date()
        mk.edit { d in if let k = d.log.firstIndex(where: { $0.id == id }) { if out.isEmpty { d.log[k].metrics[window] = nil } else { d.log[k].metrics[window] = out } } }
    }
}

// MARK: Scoreboard

/// What works: best and worst posts, by hook, category, format, channel and app; account medians over time; posts worth doubling down on; followers.
struct ScoreboardTab: View {
    @ObservedObject var mk: MarketingModel
    @AppStorage("marketing.score.window") private var window = "d7"
    @State private var dim = "hook"
    @State private var followerAccount = ""; @State private var followerCount = ""

    var body: some View {
        let s = ScoreboardBuilder.build(mk.data, window: window)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Segmented(items: MetricWindow.allCases.map { ("At \($0.short)", $0.rawValue) } + [("Latest", "latest")], selection: $window, compact: true)
                    Text(window == "latest" ? "Newest numbers, whatever the post's age." : "Only numbers taken at this mark, so young and old posts compare fairly.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                }
                if s.posts.isEmpty { MKPanel { MKEmpty(text: "No post has views recorded at this mark yet. Enter numbers on the Posts tab, or wait for Postiz.") } }
                else {
                    MKPanel(title: "DOUBLE DOWN: AT LEAST 2× THE ACCOUNT'S MEDIAN") {
                        if s.doubleDown.isEmpty { MKEmpty(text: "Nothing is beating its account's median by 2× yet. (Needs three other posts on the account.)") }
                        ForEach(s.doubleDown) { postRow($0, mk.data, flag: true) }
                    }
                    HStack(alignment: .top, spacing: 14) {
                        MKPanel(title: "BEST") { ForEach(s.best) { postRow($0, mk.data) } }
                        MKPanel(title: "WORST") { ForEach(s.worst) { postRow($0, mk.data) } }
                    }
                    MKPanel(title: "BY", trailing: AnyView(Segmented(items: [("Hook", "hook"), ("Category", "cat"), ("Format", "fmt"), ("Channel", "ch"), ("App", "app")], selection: $dim, compact: true))) {
                        let g = dim == "hook" ? s.byHook : dim == "cat" ? s.byCategory : dim == "fmt" ? s.byFormat : dim == "ch" ? s.byChannel : s.byApp
                        let top = g.map(\.medianViews).max() ?? 1
                        if g.isEmpty { MKEmpty(text: "Nothing to group yet. Link posts to ideas to see hooks, categories and apps.") }
                        ForEach(g) { x in
                            HStack(spacing: 10) {
                                Text(x.key).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.text).lineLimit(1).frame(width: 260, alignment: .leading)
                                GeometryReader { geo in Capsule().fill(HarborColor.accent).frame(width: max(4, geo.size.width * (x.medianViews / max(top, 1))), height: 8).frame(maxHeight: .infinity, alignment: .center) }.frame(height: 14)
                                Text("median \(Int(x.medianViews)) · \(x.posts) post\(x.posts == 1 ? "" : "s")").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary).frame(width: 170, alignment: .trailing)
                            }
                        }
                    }
                }
                MKPanel(title: "MEDIAN VIEWS PER ACCOUNT, WEEK BY WEEK") {
                    if s.accountMedians.isEmpty { MKEmpty(text: "Appears once posts have numbers at this mark.") }
                    ForEach(s.accountMedians.keys.sorted(), id: \.self) { a in
                        HStack(spacing: 12) {
                            Text(mk.data.accountLabel(a)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.text).frame(width: 190, alignment: .leading)
                            Sparkline((s.accountMedians[a] ?? []).map(\.medianViews), color: HarborColor.accent).frame(width: 160, height: 30)
                            Text("now \(Int(s.accountMedianNow[a] ?? 0))").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary)
                        }
                    }
                }
                MKPanel(title: "FOLLOWERS PER ACCOUNT, PER WEEK") {
                    ForEach(mk.data.accounts) { a in
                        let pts = s.followers[a.id] ?? []
                        HStack(spacing: 12) {
                            Text(a.label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.text).frame(width: 190, alignment: .leading)
                            if pts.count > 1 { Sparkline(pts.map { Double($0.count) }, color: HarborColor.dirty).frame(width: 160, height: 30) } else { Color.clear.frame(width: 160, height: 30) }
                            Text(pts.last.map { "\($0.count)" } ?? "no count yet").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary)
                            if let l = pts.last, pts.count > 1 { let dlt = l.count - pts[pts.count - 2].count; Text(dlt >= 0 ? "+\(dlt)" : "\(dlt)").font(HarborFont.mono(11)).foregroundStyle(dlt >= 0 ? HarborColor.dirty : HarborColor.ci) }
                        }
                    }
                    HStack {
                        Picker("Account", selection: $followerAccount) { ForEach(mk.data.accounts) { Text($0.label).tag($0.id) } }.frame(width: 260)
                        TextField("Followers this week", text: $followerCount).textFieldStyle(.roundedBorder).frame(width: 150)
                        Button("Save") { saveFollowers() }.buttonStyle(HarborButtonStyle(primary: false)).disabled(Int(followerCount) == nil)
                    }
                    Text("Instagram comes from Postiz. Add the X, YouTube and TikTok counts yourself once a week.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                }
            }.padding(.bottom, 10)
        }.onAppear { if followerAccount.isEmpty { followerAccount = mk.data.accounts.first?.id ?? "" } }
    }

    private func saveFollowers() {
        guard let n = Int(followerCount) else { return }
        let p = FollowerPoint(accountID: followerAccount, weekStart: Weeks.start(of: Date()), count: n)
        mk.edit { d in if let i = d.followers.firstIndex(where: { $0.id == p.id }) { d.followers[i] = p } else { d.followers.append(p) } }
        followerCount = ""
    }
    private func postRow(_ p: ScoredPost, _ d: MarketingData, flag: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(compact(p.views)).font(HarborFont.mono(13, weight: .bold)).foregroundStyle(HarborColor.text).frame(width: 52, alignment: .trailing)
            VStack(alignment: .leading, spacing: 1) {
                Text(p.hook.isEmpty ? (p.ideaID ?? "Post") : p.hook).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.text).lineLimit(1)
                Text("\(p.ideaID.map { $0 + " · " } ?? "")\(p.channel) · \(d.accountLabel(p.accountID)) · \(p.format ?? "") · \(p.date.mkDay)").font(.system(size: 11)).foregroundStyle(HarborColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let r = p.vsMedian { SignalPill(String(format: "%.1f× median", r), color: p.beatsMedian2x ? HarborColor.dirty : HarborColor.quiet) }
        }
    }
}
