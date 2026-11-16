import SwiftUI
import HarborDesign
import HarborMarketing

/// Week and month calendar of scheduled and posted items for every channel, with the repost planner and spacing rules.
struct CalendarTab: View {
    @ObservedObject var mk: MarketingModel
    @AppStorage("marketing.cal.mode") private var mode = "month"
    @State private var anchor = Date()
    @State private var channel: Channel?
    @State private var scheduling: Date?
    @State private var openItem: String?

    private var cal: Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }
    private struct Entry: Identifiable { var id: String; var date: Date; var channel: Channel; var accountID: String; var text: String; var status: ScheduleStatus; var scheduledID: String?; var conflict: Bool }

    private var entries: [Entry] {
        let d = mk.data
        var out: [Entry] = d.schedule.filter { $0.status != .skipped || true }.map { s in
            let conflict = s.status == .scheduled && !Spacing.conflicts(for: s, among: d.schedule.filter { $0.status == .scheduled }, rules: d.spacing, accounts: d.accounts).isEmpty
            return Entry(id: s.id, date: s.date, channel: s.channel, accountID: s.accountID, text: "\(s.ideaID) · \(s.repost == 0 ? "R0" : "R\(s.repost)")", status: s.status, scheduledID: s.id, conflict: conflict) }
        let linked = Set(d.schedule.compactMap(\.logID))
        out += d.log.filter { !linked.contains($0.id) }.map { Entry(id: "log-" + $0.id, date: $0.date, channel: $0.channel, accountID: $0.accountID, text: $0.ideaID ?? "Posted", status: .posted, scheduledID: nil, conflict: false) }
        return out.filter { channel == nil || $0.channel == channel }.sorted { $0.date < $1.date }
    }
    private func range() -> (start: Date, end: Date) {
        if mode == "week" { let s = Weeks.start(of: anchor); return (s, cal.date(byAdding: .day, value: 7, to: s)!) }
        let m = cal.dateInterval(of: .month, for: anchor)!; let s = Weeks.start(of: m.start)
        let e = cal.date(byAdding: .day, value: 1, to: Weeks.start(of: m.end.addingTimeInterval(-1)))!.addingTimeInterval(6 * 86400)
        return (s, e)
    }
    private var title: String {
        mode == "week" ? { let r = range(); return "\(r.start.mkDay) – \(cal.date(byAdding: .day, value: 6, to: r.start)!.mkDay)" }() : anchor.formatted(.dateTime.month(.wide).year())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(HarborButtonStyle(primary: false))
                Button("Today") { anchor = Date() }.buttonStyle(HarborButtonStyle(primary: false))
                Button { shift(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(HarborButtonStyle(primary: false))
                Text(title).font(HarborFont.display(20)).foregroundStyle(HarborColor.text).frame(minWidth: 150, alignment: .leading)
                Segmented(items: [("Week", "week"), ("Month", "month")], selection: $mode, compact: true)
                Spacer()
                HStack(spacing: 6) {
                    Text("X accounts apart").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                    Stepper(value: Binding(get: { mk.data.spacing.xCrossAccountHours }, set: { v in mk.edit { $0.spacing.xCrossAccountHours = v } }), in: 0...24, step: 0.5) {
                        Text(mk.data.spacing.xCrossAccountHours == 0 ? "off" : "\(mk.data.spacing.xCrossAccountHours.formatted()) h").font(HarborFont.mono(12)) }
                }.help("Posts on the two X accounts are kept at least this far apart.")
                Button("Schedule…") { scheduling = anchor }.buttonStyle(HarborButtonStyle())
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Segmented(items: [("All channels", Optional<Channel>.none)] + Channel.allCases.map { ($0.title, Optional($0)) }, selection: $channel, compact: true)
            }
            let r = range(), days = stride(from: 0, to: Int(r.end.timeIntervalSince(r.start) / 86400.0 + 0.5), by: 1).compactMap { cal.date(byAdding: .day, value: $0, to: r.start) }
            VStack(spacing: 0) {
                HStack(spacing: 0) { ForEach(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], id: \.self) { Text($0).font(HarborFont.mono(10.5)).foregroundStyle(HarborColor.textSecondary).frame(maxWidth: .infinity).padding(.vertical, 6) } }
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                        ForEach(days, id: \.self) { day in cell(day) }
                    }
                }
            }
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(HarborColor.line)).clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .sheet(item: Binding(get: { scheduling.map { DateWrap(date: $0) } }, set: { scheduling = $0?.date })) { ScheduleSheet(mk: mk, start: $0.date) }
        .sheet(item: Binding(get: { openItem.map { Wrapped(id: $0) } }, set: { openItem = $0?.id })) { ItemSheet(mk: mk, id: $0.id) }
    }

    private func cell(_ day: Date) -> some View {
        let items = entries.filter { cal.isDate($0.date, inSameDayAs: day) }
        let today = cal.isDateInToday(day), dim = mode == "month" && !cal.isDate(day, equalTo: anchor, toGranularity: .month)
        return VStack(alignment: .leading, spacing: 3) {
            HStack { Text("\(cal.component(.day, from: day))").font(HarborFont.mono(11.5)).foregroundStyle(today ? HarborColor.onAccent : HarborColor.textSecondary)
                .padding(.horizontal, 5).background(today ? HarborColor.accent : .clear, in: Capsule()); Spacer()
                Button { scheduling = cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) } label: { Image(systemName: "plus") }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary).opacity(0.6) }
            ForEach(items) { e in
                Button { if let s = e.scheduledID { openItem = s } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: e.status == .posted ? "checkmark.circle.fill" : e.status == .skipped ? "minus.circle" : e.channel.symbol).font(.system(size: 9))
                        Text("\(e.date.mkTime) \(e.text)").lineLimit(1)
                        if e.conflict { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(HarborColor.waiting) }
                    }.font(.system(size: 10.5, weight: .semibold)).padding(.horizontal, 5).padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(e.status == .skipped ? HarborColor.textSecondary : HarborColor.text).strikethrough(e.status == .skipped)
                        .background(e.channel.color.opacity(e.status == .posted ? 0.25 : 0.12), in: RoundedRectangle(cornerRadius: 5))
                }.buttonStyle(.plain).help("\(mk.data.accountLabel(e.accountID)) · \(e.text)")
            }
            Spacer(minLength: 0)
        }
        .padding(5).frame(minHeight: mode == "week" ? 360 : 96, alignment: .topLeading).opacity(dim ? 0.45 : 1)
        .overlay(alignment: .topTrailing) { Rectangle().fill(HarborColor.line).frame(width: 0.5) }.overlay(alignment: .bottom) { Rectangle().fill(HarborColor.line).frame(height: 0.5) }
    }
    private func shift(_ n: Int) { anchor = cal.date(byAdding: mode == "week" ? .weekOfYear : .month, value: n, to: anchor) ?? anchor }
}
struct DateWrap: Identifiable { let date: Date; var id: TimeInterval { date.timeIntervalSince1970 } }

/// Schedule one post, or plan the original and its five reposts in one go.
struct ScheduleSheet: View {
    @ObservedObject var mk: MarketingModel; let start: Date
    @Environment(\.dismiss) private var dismiss
    @State private var ideaID = ""; @State private var channel: Channel = .instagram; @State private var accountID = ""
    @State private var kind: FormatKind = .video; @State private var when = Date(); @State private var reposts = true
    @State private var issues: [String: [TruthIssue]] = [:]

    private var ideas: [Idea] { mk.data.ideas.filter { [.recorded, .edited, .posted, .reposting, .ready].contains($0.status) } }
    private var accounts: [Account] { mk.data.accounts.filter { $0.channel == channel } }
    private var steps: [RepostStep] {
        guard let i = mk.data.idea(ideaID) else { return [] }
        if reposts { return RepostPlanner.plan(idea: i, first: when, channel: channel, accountID: accountID, existing: mk.data.schedule, data: mk.data) }
        return [RepostStep(item: ScheduledItem(date: when, channel: channel, accountID: accountID, ideaID: i.id, kind: kind), versionMissing: false, label: "")]
    }
    var body: some View {
        MKSheet(title: "Schedule", width: 600) {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Idea", selection: $ideaID) { Text("Choose…").tag(""); ForEach(ideas) { Text("\($0.id) · \($0.hook.prefix(50))").tag($0.id) } }
                HStack {
                    Picker("Channel", selection: $channel) { ForEach(Channel.allCases) { Text($0.title).tag($0) } }.onChange(of: channel) { _, _ in accountID = accounts.first?.id ?? "" }
                    Picker("Account", selection: $accountID) { ForEach(accounts) { Text($0.label).tag($0.id) } }
                }
                HStack {
                    DatePicker("First post", selection: $when).labelsHidden()
                    if !reposts { Picker("Version", selection: $kind) { ForEach(FormatKind.allCases) { Text($0.title).tag($0) } } }
                }
                Toggle("Plan the repost series: R0, then R1 to R5 every 1 to 2 months", isOn: $reposts)
                if mk.data.idea(ideaID) != nil {
                    MKPanel(title: reposts ? "PLAN" : "THIS POST") {
                        ForEach(steps, id: \.item.id) { s in
                            let sp = Spacing.conflicts(for: s.item, among: mk.data.schedule, rules: mk.data.spacing, accounts: mk.data.accounts)
                            HStack(alignment: .top) {
                                Text(s.label.isEmpty ? "•" : s.label).font(HarborFont.mono(12)).foregroundStyle(HarborColor.accentText).frame(width: 30, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(s.item.date.formatted(date: .abbreviated, time: .shortened)) · \(s.item.kind.title)").font(.system(size: 13, weight: .semibold)).foregroundStyle(HarborColor.text)
                                    if s.versionMissing { Text("The \(s.item.kind.title.lowercased()) is not made yet. Add it to the idea's formats before this date.").font(.system(size: 11.5)).foregroundStyle(HarborColor.waiting) }
                                    ForEach(sp, id: \.message) { Text($0.message).font(.system(size: 11.5)).foregroundStyle(HarborColor.waiting) }
                                }
                            }
                        }
                    }
                }
                if !issues.isEmpty {
                    let all = issues.values.flatMap { $0 }, blocked = all.contains { $0.severity == .block }
                    MKPanel(title: blocked ? "BLOCKED BY THE CONTENT CHECK" : "CHECK THESE FIRST") {
                        ForEach(Array(Set(all.map(\.message))).sorted(), id: \.self) { Text($0).font(.system(size: 12.5)).foregroundStyle(blocked ? HarborColor.ci : HarborColor.waiting) }
                        if !blocked { Button("Schedule anyway") { place(override: true) }.buttonStyle(HarborButtonStyle()) }
                    }
                }
                HStack { Spacer(); Button("Schedule") { place(override: false) }.buttonStyle(HarborButtonStyle()).disabled(mk.data.idea(ideaID) == nil || accountID.isEmpty) }
            }
        }
        .onAppear { when = start; accountID = accounts.first?.id ?? "" }
    }
    private func place(override: Bool) {
        let items = steps.map(\.item)
        let problems = mk.edit { $0.schedule(items, override: override) }
        issues = problems
        if problems.isEmpty { dismiss() }
    }
}

/// One scheduled post: move it, log it as posted, skip it or remove it.
struct ItemSheet: View {
    @ObservedObject var mk: MarketingModel; let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""; @State private var by = "Me"
    private var item: ScheduledItem? { mk.data.schedule.first { $0.id == id } }
    var body: some View {
        MKSheet(title: item.map { "\($0.ideaID) · \($0.repost == 0 ? "R0" : "R\($0.repost)")" } ?? "Post", width: 520) {
            if let it = item, let idea = mk.data.idea(it.ideaID) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(idea.hook).font(.system(size: 15, weight: .bold)).foregroundStyle(HarborColor.text)
                    Text("\(mk.data.accountLabel(it.accountID)) · \(it.kind.title)").font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary)
                    if it.status == .scheduled {
                        DatePicker("When", selection: Binding(get: { it.date }, set: { v in mk.edit { d in if let k = d.schedule.firstIndex(where: { $0.id == id }) { d.schedule[k].date = v } } })).labelsHidden()
                        ForEach(Spacing.conflicts(for: it, among: mk.data.schedule.filter { $0.status == .scheduled }, rules: mk.data.spacing, accounts: mk.data.accounts), id: \.message) {
                            Label($0.message, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(HarborColor.waiting) }
                        ForEach(Array(TruthChecker.check(idea: idea, version: idea.version(it.kind), data: mk.data).enumerated()), id: \.offset) { _, t in
                            Label(t.message, systemImage: "checkmark.shield").font(.system(size: 12)).foregroundStyle(t.severity == .block ? HarborColor.ci : HarborColor.waiting) }
                        MKPanel(title: "IT WENT OUT") {
                            MKText(label: "Link to the post", text: $link); MKText(label: "Posted by", text: $by)
                            HStack { Button("Mark posted") { mk.edit { $0.markPosted(id, link: link, postedBy: by) }; dismiss() }.buttonStyle(HarborButtonStyle())
                                Button("Skip this one") { mk.edit { d in if let k = d.schedule.firstIndex(where: { $0.id == id }) { d.schedule[k].status = .skipped } }; dismiss() }.buttonStyle(HarborButtonStyle(primary: false)) }
                        }
                        Button("Remove from calendar", role: .destructive) { mk.edit { $0.unschedule(id) }; dismiss() }.buttonStyle(.plain).foregroundStyle(HarborColor.ci)
                    } else {
                        Text(it.status == .posted ? "Posted \(it.date.formatted(date: .abbreviated, time: .shortened)). See it under Posts." : "Skipped.").font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary)
                        if it.status == .skipped { Button("Put back") { mk.edit { d in if let k = d.schedule.firstIndex(where: { $0.id == id }) { d.schedule[k].status = .scheduled } } }.buttonStyle(HarborButtonStyle(primary: false)) }
                    }
                }
            } else { MKEmpty(text: "This item is gone.") }
        }
    }
}
