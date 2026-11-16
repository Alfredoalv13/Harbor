import SwiftUI
import HarborDesign
import HarborMarketing

private func money(_ v: Double) -> String { v.formatted(.currency(code: "USD").precision(.fractionLength(v == v.rounded() ? 0 : 2))) }
private func pct(_ v: Double?) -> String { v.map { String(format: "%.1f%%", $0 * 100) } ?? "–" }

// MARK: Funnel

/// The numbers that matter, week by week, and which post or thread brought each conversion in.
struct FunnelTab: View {
    @ObservedObject var mk: MarketingModel
    @State private var app = "all"
    @State private var span = "all"
    @State private var editingWeek: FunnelWeek?
    @State private var addingConversion = false

    private var appName: String? { app == "all" ? nil : app }
    var body: some View {
        let since: Date? = span == "4w" ? Calendar.current.date(byAdding: .weekOfYear, value: -4, to: Date()) : nil
        let s = FunnelMath.summary(mk.data, app: appName, since: since)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Segmented(items: [("All time", "all"), ("Last 4 weeks", "4w")], selection: $span, compact: true)
                    if mk.data.apps.count > 1 { Picker("App", selection: $app) { Text("All apps").tag("all"); ForEach(mk.data.apps) { Text($0.name).tag($0.name) } }.labelsHidden().frame(width: 140) }
                    Spacer()
                    Button("Add a week") { editingWeek = FunnelWeek(weekStart: Weeks.start(of: Date()), app: appName ?? mk.data.apps.first?.name ?? "") }.buttonStyle(HarborButtonStyle())
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                    tile("Site visits", "\(s.visits)", nil)
                    tile("Trials started", "\(s.trialsStarted)", pct(s.trialRate) + " of visits")
                    tile("Trials activated", "\(s.trialsActivated)", pct(s.activationRate) + " of trials")
                    VStack(alignment: .leading, spacing: 6) {
                        Text("FOUNDING 50").font(HarborFont.mono(10, weight: .bold)).foregroundStyle(HarborColor.textSecondary)
                        Text("\(s.foundingSold) / \(FunnelMath.foundingSeats)").font(HarborFont.display(26)).foregroundStyle(HarborColor.text)
                        ProgressView(value: Double(s.foundingSold), total: Double(FunnelMath.foundingSeats)).tint(HarborColor.accent)
                        Text("\(s.foundingLeft) seats left").font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(HarborColor.line))
                    tile("Paid conversions", "\(s.paid)", pct(s.paidRate) + " of activated")
                    tile("Revenue", money(s.revenue), nil)
                }
                MKPanel(title: "WEEK BY WEEK") {
                    let weeks = mk.data.funnel.filter { (appName == nil || $0.app == appName) && (since == nil || $0.weekStart >= since!) }.sorted { $0.weekStart > $1.weekStart }
                    if weeks.isEmpty { MKEmpty(text: "No weeks entered. Add the week's visits, trials, seats sold, paid conversions and revenue. Revenue and traffic connectors can fill these in later.") }
                    else {
                        Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 6) {
                            GridRow { ForEach(["Week of", "App", "Visits", "Trials", "Activated", "Seats", "Paid", "Revenue"], id: \.self) { Text($0.uppercased()).font(HarborFont.mono(9.5, weight: .bold)).foregroundStyle(HarborColor.textSecondary) } }
                            ForEach(weeks) { w in
                                GridRow {
                                    Text(w.weekStart.mkDay).gridColumnAlignment(.leading); Text(w.app).gridColumnAlignment(.leading)
                                    Text("\(w.visits)"); Text("\(w.trialsStarted)"); Text("\(w.trialsActivated)"); Text("\(w.foundingSold)/50"); Text("\(w.paid)"); Text(money(w.revenue))
                                }.font(.system(size: 12.5)).foregroundStyle(HarborColor.text).contentShape(Rectangle()).onTapGesture { editingWeek = w }
                            }
                        }
                    }
                }
                MKPanel(title: "REVENUE BY APP") {
                    let r = FunnelMath.revenueByApp(mk.data)
                    if r.isEmpty { MKEmpty(text: "Nothing yet.") }
                    ForEach(Array(r.enumerated()), id: \.offset) { _, x in HStack { Text(x.app).font(.system(size: 13, weight: .semibold)); Spacer(); Text(money(x.revenue)).font(HarborFont.mono(12)) }.foregroundStyle(HarborColor.text) }
                }
                MKPanel(title: "WHAT BROUGHT THEM IN", trailing: AnyView(Button("Add a conversion") { addingConversion = true }.buttonStyle(HarborButtonStyle(primary: false)))) {
                    let a = FunnelMath.attribution(mk.data)
                    if a.isEmpty { MKEmpty(text: "Log each trial or sale and link it to the post or thread that brought it in, when you know.") }
                    ForEach(a) { x in HStack { Text(x.label).font(.system(size: 12.5)).foregroundStyle(HarborColor.text).lineLimit(1); Spacer()
                        Text("\(x.conversions) conversion\(x.conversions == 1 ? "" : "s") · \(x.paid) paid · \(money(x.revenue))").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary) } }
                    ForEach(mk.data.conversions.sorted { $0.date > $1.date }.prefix(8)) { c in
                        HStack { Text("\(c.date.mkDay) · \(c.kind.title) · \(c.app)").font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary); Spacer()
                            Button { mk.edit { d in d.conversions.removeAll { $0.id == c.id } } } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary) }
                    }
                }
            }.padding(.bottom, 10)
        }
        .sheet(item: $editingWeek) { WeekSheet(mk: mk, week: $0) }
        .sheet(isPresented: $addingConversion) { ConversionSheet(mk: mk) }
    }
    private func tile(_ t: String, _ v: String, _ sub: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t.uppercased()).font(HarborFont.mono(10, weight: .bold)).foregroundStyle(HarborColor.textSecondary)
            Text(v).font(HarborFont.display(26)).foregroundStyle(HarborColor.text)
            Text(sub ?? " ").font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(HarborColor.line))
    }
}

extension FunnelWeek: @retroactive Hashable {}

struct WeekSheet: View {
    @ObservedObject var mk: MarketingModel; @State var week: FunnelWeek
    @Environment(\.dismiss) private var dismiss
    private func n(_ k: WritableKeyPath<FunnelWeek, Int>) -> Binding<String> { Binding(get: { String(week[keyPath: k]) }, set: { week[keyPath: k] = Int($0.filter(\.isNumber)) ?? 0 }) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Funnel week").font(HarborFont.display(20))
            HStack { DatePicker("Week of", selection: Binding(get: { week.weekStart }, set: { week.weekStart = Weeks.start(of: $0) }), displayedComponents: .date)
                Picker("App", selection: $week.app) { ForEach(mk.data.apps) { Text($0.name).tag($0.name) } } }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow { f("Site visits", n(\.visits)); f("Trials started", n(\.trialsStarted)) }
                GridRow { f("Trials activated", n(\.trialsActivated)); f("Founding 50 sold so far (of 50)", n(\.foundingSold)) }
                GridRow { f("Paid conversions", n(\.paid)); f("Revenue (USD)", Binding(get: { week.revenue == 0 ? "" : String(week.revenue) }, set: { week.revenue = Double($0) ?? 0 })) }
            }
            HStack { Button("Remove", role: .destructive) { mk.edit { d in d.funnel.removeAll { $0.id == week.id } }; dismiss() }.buttonStyle(.plain).foregroundStyle(HarborColor.ci)
                Spacer(); Button("Cancel") { dismiss() }.buttonStyle(HarborButtonStyle(primary: false)); Button("Save") { mk.edit { $0.upsertFunnel(week) }; dismiss() }.buttonStyle(HarborButtonStyle()) }
        }.padding(20).frame(width: 540)
    }
    private func f(_ l: String, _ b: Binding<String>) -> some View { VStack(alignment: .leading, spacing: 3) { Text(l.uppercased()).font(HarborFont.mono(9.5, weight: .bold)).foregroundStyle(HarborColor.textSecondary); TextField("", text: b).textFieldStyle(.roundedBorder).frame(width: 220) } }
}

struct ConversionSheet: View {
    @ObservedObject var mk: MarketingModel
    @Environment(\.dismiss) private var dismiss
    @State private var c = Conversion(app: "", kind: .paid); @State private var amount = ""; @State private var source = "none"
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a conversion").font(HarborFont.display(20))
            HStack { Picker("App", selection: $c.app) { ForEach(mk.data.apps) { Text($0.name).tag($0.name) } }; Picker("What", selection: $c.kind) { ForEach(ConversionKind.allCases, id: \.self) { Text($0.title).tag($0) } } }
            DatePicker("When", selection: $c.date, displayedComponents: .date)
            MKText(label: "Amount (USD, if paid)", text: $amount)
            Picker("Brought in by", selection: $source) {
                Text("Not known").tag("none")
                ForEach(mk.data.log.sorted { $0.date > $1.date }.prefix(40)) { e in Text("Post · \(e.date.mkDay) · \(e.ideaID ?? e.channel.title)").tag("log:" + e.id) }
                ForEach(mk.data.outreach) { Text("\($0.platform.title) · \($0.who.prefix(40))").tag("out:" + $0.id) }
            }
            MKText(label: "Note", text: $c.note)
            HStack { Spacer(); Button("Cancel") { dismiss() }.buttonStyle(HarborButtonStyle(primary: false)); Button("Add") { add() }.buttonStyle(HarborButtonStyle()) }
        }.padding(20).frame(width: 500).onAppear { c.app = mk.data.apps.first?.name ?? "" }
    }
    private func add() {
        var x = c; x.amount = Double(amount) ?? 0
        if source.hasPrefix("log:") { x.logID = String(source.dropFirst(4)) } else if source.hasPrefix("out:") { x.outreachID = String(source.dropFirst(4)) }
        mk.edit { $0.conversions.append(x) }; dismiss()
    }
}

// MARK: Product truth

/// Approved claims, banned claims and pricing for each app. Content is checked against this before it goes on the calendar.
struct TruthTab: View {
    @ObservedObject var mk: MarketingModel
    @State private var app = ""
    @State private var newText = ""; @State private var newNote = ""; @State private var newKind: ClaimKind = .approved
    @State private var plan = ""; @State private var price = ""
    @State private var sample = ""
    private var appName: String { app.isEmpty ? (mk.data.apps.first?.name ?? "") : app }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Picker("App", selection: $app) { ForEach(mk.data.apps) { Text($0.name).tag($0.name) } }.frame(width: 220)
                    Spacer()
                    Text("A banned claim blocks scheduling. A price that is not listed, or a VERIFY flag, asks for a second look.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                }
                HStack(alignment: .top, spacing: 14) {
                    claims(.approved, "APPROVED CLAIMS", HarborColor.dirty)
                    claims(.banned, "BANNED CLAIMS", HarborColor.ci)
                }
                MKPanel(title: "ADD A CLAIM") {
                    HStack { Picker("", selection: $newKind) { Text("Approved").tag(ClaimKind.approved); Text("Banned").tag(ClaimKind.banned) }.labelsHidden().frame(width: 120)
                        TextField("e.g. works in airplane mode, Wi-Fi off", text: $newText).textFieldStyle(.roundedBorder); TextField("Why (optional)", text: $newNote).textFieldStyle(.roundedBorder).frame(width: 220)
                        Button("Add") { mk.edit { $0.claims.append(Claim(app: appName, kind: newKind, text: newText, note: newNote)) }; newText = ""; newNote = "" }.buttonStyle(HarborButtonStyle()).disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty) }
                }
                MKPanel(title: "CURRENT PRICING") {
                    let list = mk.data.prices.filter { $0.app == appName }
                    if list.isEmpty { MKEmpty(text: "No prices listed for \(appName).") }
                    ForEach(list) { p in HStack { Text(p.plan).font(.system(size: 13, weight: .semibold)); Spacer(); Text(p.price).font(HarborFont.mono(12))
                        Button { mk.edit { d in d.prices.removeAll { $0.id == p.id } } } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary) }.foregroundStyle(HarborColor.text) }
                    HStack { TextField("Plan, e.g. Founding 50", text: $plan).textFieldStyle(.roundedBorder); TextField("Price, e.g. $49 once", text: $price).textFieldStyle(.roundedBorder).frame(width: 180)
                        Button("Add") { mk.edit { $0.prices.append(PriceEntry(app: appName, plan: plan, price: price)) }; plan = ""; price = "" }.buttonStyle(HarborButtonStyle(primary: false)).disabled(plan.isEmpty || price.isEmpty) }
                }
                MKPanel(title: "TRY A DRAFT") {
                    MKText(label: "Paste copy to check it against \(appName)'s list", text: $sample, lines: 4)
                    let probe = Idea(id: "DRAFT", app: appName, hook: sample)
                    let issues = TruthChecker.check(idea: probe, version: nil, data: mk.data)
                    if sample.isEmpty { EmptyView() } else if issues.isEmpty { Label("No banned claims or unlisted prices found.", systemImage: "checkmark.shield").font(.system(size: 12.5)).foregroundStyle(HarborColor.dirty) }
                    ForEach(Array(issues.enumerated()), id: \.offset) { _, t in Label(t.message, systemImage: t.severity == .block ? "xmark.octagon.fill" : "exclamationmark.triangle.fill").font(.system(size: 12.5)).foregroundStyle(t.severity == .block ? HarborColor.ci : HarborColor.waiting) }
                }
            }.padding(.bottom, 10)
        }
    }
    private func claims(_ kind: ClaimKind, _ title: String, _ c: Color) -> some View {
        MKPanel(title: title) {
            let list = mk.data.claims.filter { $0.app == appName && $0.kind == kind }
            if list.isEmpty { MKEmpty(text: kind == .approved ? "None yet." : "None yet. Add phrases you must never say, like \u{201C}changes your tone\u{201D}.") }
            ForEach(list) { cl in
                HStack(alignment: .top) {
                    Image(systemName: kind == .approved ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(c)
                    VStack(alignment: .leading, spacing: 2) { Text(cl.text).font(.system(size: 13, weight: .semibold)).foregroundStyle(HarborColor.text); if !cl.note.isEmpty { Text(cl.note).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary) } }
                    Spacer(); Button { mk.edit { d in d.claims.removeAll { $0.id == cl.id } } } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary)
                }
            }
        }
    }
}

// MARK: Agent feed

/// The read-only JSON feed for an outside agent, and the suggestions it sends back for approval.
struct FeedTab: View {
    @ObservedObject var mk: MarketingModel
    @State private var showToken = false

    private var base: String { "http://127.0.0.1:\(mk.feedPort)" }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                MKPanel(title: "READ-ONLY FEED") {
                    Toggle("Serve the marketing data as JSON on this Mac", isOn: $mk.feedOn)
                    Text("It listens on 127.0.0.1 only, and every request needs the token below. To reach it from outside, run ngrok yourself, and share the ngrok address and token only with the agent you trust. Harbor must be running.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                    if let p = mk.feedProblem { Label(p, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12.5)).foregroundStyle(HarborColor.ci) }
                    HStack { Text("Port").font(.system(size: 12.5)); TextField("", value: $mk.feedPort, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 80)
                        SignalPill(mk.feedOn ? "Running" : "Off", color: mk.feedOn ? HarborColor.dirty : HarborColor.quiet) }
                    if mk.feedOn {
                    HStack(spacing: 8) {
                            Text("Token").font(.system(size: 12.5))
                            Text(showToken ? mk.token : String(repeating: "•", count: 24)).font(HarborFont.mono(11.5)).textSelection(.enabled).lineLimit(1)
                            Button(showToken ? "Hide" : "Show") { showToken.toggle() }.buttonStyle(.plain).foregroundStyle(HarborColor.accentText)
                            CopyButton(text: mk.token); Button("New token") { mk.newToken() }.buttonStyle(HarborButtonStyle(primary: false)).help("Replaces the token. The old one stops working at once.")
                        }
                    } else { Text("Turn the feed on to create your token.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
                    Text("To expose it:").font(.system(size: 12, weight: .bold)).foregroundStyle(HarborColor.text)
                    HStack { Text("ngrok http \(mk.feedPort)").font(HarborFont.mono(12)).textSelection(.enabled); CopyButton(text: "ngrok http \(mk.feedPort)") }
                    Text("Then the agent reads, for example:").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                    let curl = "curl -H \"Authorization: Bearer <token>\" https://<your-ngrok-address>/v1/index"
                    HStack { Text(curl).font(HarborFont.mono(11)).textSelection(.enabled).lineLimit(2); CopyButton(text: curl) }
                    Text("Send the token in the Authorization header. It also works as ?token=, but then it can end up in logs.").font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
                    Text("Endpoints: " + MarketingFeed.names.map { "/v1/" + $0 }.joined(separator: "  ")).font(HarborFont.mono(10.5)).foregroundStyle(HarborColor.textSecondary).textSelection(.enabled)
                }
                MKPanel(title: "SUGGESTIONS FROM THE AGENT") {
                    Toggle("Let the agent send suggestions", isOn: Binding(get: { mk.acceptSuggestions }, set: { mk.setAccept($0) })).disabled(!mk.feedOn)
                    Text("Ideas, flags, truth list entries, outreach, comments, calendar suggestions, recorded X posts, numbers and draft replies. They wait here. Nothing changes until you approve it, you can undo an approval, and nothing is ever posted or sent.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                    let waiting = mk.data.pendingSuggestions.sorted { $0.receivedAt < $1.receivedAt }
                    if waiting.isEmpty { MKEmpty(text: "Nothing waiting.") }
                    ForEach(waiting) { s in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.summary(mk.data)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.text)
                                if let d = s.draft { Text(d).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary).lineLimit(4) }
                                ForEach(s.checks ?? [], id: \.self) { Text($0).font(.system(size: 11.5)).foregroundStyle($0.hasPrefix("block") ? HarborColor.ci : HarborColor.waiting) }
                                if !s.note.isEmpty { Text(s.note).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary) }
                            }
                            Spacer(); Button("Reject") { mk.edit { $0.reject(suggestion: s.id) } }.buttonStyle(HarborButtonStyle(primary: false)); Button("Approve") { _ = mk.edit { $0.approve(suggestion: s.id) } }.buttonStyle(HarborButtonStyle())
                        }
                    }
                    if waiting.count > 1 { HStack { Button("Approve all \(waiting.count)") { _ = mk.edit { $0.approveAllPending() } }.buttonStyle(HarborButtonStyle()); Button("Reject all") { mk.edit { $0.rejectAllPending() } }.buttonStyle(HarborButtonStyle(primary: false)) } }
                    Text("Agents send these with POST /v1/suggestions. Every kind and an example of each is in docs/AGENT_FEED.md.").font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
                }
                MKPanel(title: "DECIDED") {
                    let done = mk.data.suggestions.filter { $0.status != .pending }.sorted { ($0.decidedAt ?? .distantPast) > ($1.decidedAt ?? .distantPast) }.prefix(25)
                    if done.isEmpty { MKEmpty(text: "Nothing decided yet.") }
                    ForEach(Array(done)) { s in
                        HStack(alignment: .top) {
                            SignalPill(s.status.rawValue.capitalized, color: s.status == .approved ? HarborColor.dirty : s.status == .failed ? HarborColor.ci : HarborColor.quiet)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.summary(mk.data)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.text).lineLimit(2)
                                Text(((s.decidedAt?.formatted(date: .abbreviated, time: .shortened)) ?? "") + (s.result.map { " · " + $0 } ?? "")).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
                            }
                            Spacer()
                            if s.status == .approved, s.undo != nil { Button("Undo") { _ = mk.edit { $0.undo(suggestion: s.id) } }.buttonStyle(HarborButtonStyle(primary: false)) }
                        }
                    }
                }
                MKPanel(title: "RECENT REQUESTS") {
                    if mk.hits.isEmpty { MKEmpty(text: "None yet.") }
                    ForEach(Array(mk.hits.suffix(8).reversed().enumerated()), id: \.offset) { _, h in
                        Text("\(h.at.mkTime)  \(h.status)  \(h.path)").font(HarborFont.mono(11)).foregroundStyle(h.status >= 400 ? HarborColor.waiting : HarborColor.textSecondary) }
                }
                MKPanel(title: "POSTIZ (METRICS FEED)") {
                    Text("Instagram and LinkedIn numbers and new comments are read from ~/.harbor/postiz-metrics (latest.json and comments.json) every 10 minutes. The files are only read, never changed. X numbers are entered by hand until Postiz has X.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                    HStack { if let t = mk.data.lastPostizImport { Text("Last read \(t.formatted(.relative(presentation: .named)))").font(.system(size: 12)) } else { Text("Not read yet").font(.system(size: 12)) }
                        Spacer(); Button("Read now") { mk.importPostiz() }.buttonStyle(HarborButtonStyle(primary: false)) }.foregroundStyle(HarborColor.text)
                }
            }.padding(.bottom, 10)
        }
    }
}
