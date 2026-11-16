import SwiftUI
import HarborDesign
import HarborMarketing

/// New comments from every channel, each with a drafted reply. Nothing here posts: you copy the reply and send it yourself, then mark it replied.
struct InboxTab: View {
    @ObservedObject var mk: MarketingModel
    @State private var filter: CommentStatus? = .new
    @State private var adding = false
    private var rows: [EngagementComment] { mk.data.comments.filter { filter == nil || $0.status == filter }.sorted { $0.date > $1.date } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Segmented(items: [("New", Optional(CommentStatus.new)), ("Replied", .replied), ("Skipped", .skipped), ("All", nil)], selection: $filter, compact: true)
                Spacer()
                Label("Nothing is ever posted for you", systemImage: "hand.raised").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                Button("Add a comment") { adding = true }.buttonStyle(HarborButtonStyle())
            }
            if rows.isEmpty { MKPanel { MKEmpty(text: filter == .new ? "No new comments. Instagram and LinkedIn comments arrive from Postiz; add the ones you find on X by hand." : "Nothing here.") } }
            else { ScrollView { LazyVStack(spacing: 10) { ForEach(rows) { CommentCard(mk: mk, comment: $0) } } } }
        }.sheet(isPresented: $adding) { NewCommentSheet(mk: mk) }
    }
}

struct CommentCard: View {
    @ObservedObject var mk: MarketingModel; let comment: EngagementComment
    @State private var draft = ""
    var body: some View {
        MKPanel {
            HStack(spacing: 6) {
                SignalPill(comment.channel.title, color: comment.channel.color == HarborColor.text ? HarborColor.quiet : comment.channel.color)
                Text(comment.author.isEmpty ? "Someone" : comment.author).font(.system(size: 13, weight: .bold)).foregroundStyle(HarborColor.text)
                Text("on \(mk.data.accountLabel(comment.accountID)) · \(comment.date.mkDay) \(comment.date.mkTime)").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                if let id = comment.ideaID { SignalPill(id, color: HarborColor.accentText) }
                Spacer()
                if comment.status != .new { SignalPill(comment.status == .replied ? "Replied" : "Skipped", color: comment.status == .replied ? HarborColor.dirty : HarborColor.quiet) }
            }
            Text(comment.text).font(.system(size: 13.5)).foregroundStyle(HarborColor.text).textSelection(.enabled)
            MKText(label: "Your drafted reply", text: $draft, lines: 3)
            HStack {
                CopyButton(text: draft, label: "Copy reply")
                if let u = webURL(comment.link.isEmpty ? comment.postLink : comment.link) { Link(destination: u) { Label("Open it", systemImage: "arrow.up.right.square") }.buttonStyle(HarborButtonStyle(primary: false)) }
                Spacer()
                if comment.status == .new {
                    Button("Skip") { mk.edit { $0.setComment(comment.id, status: .skipped, draft: draft) } }.buttonStyle(HarborButtonStyle(primary: false))
                    Button("Mark replied") { mk.edit { $0.setComment(comment.id, status: .replied, draft: draft) } }.buttonStyle(HarborButtonStyle()).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                } else { Button("Reopen") { mk.edit { $0.setComment(comment.id, status: .new) } }.buttonStyle(HarborButtonStyle(primary: false)) }
            }
        }
        .onAppear { draft = comment.draft }
        .onChange(of: comment.draft) { _, v in if v != draft { draft = v } }   // a draft approved from the agent feed
        .onChange(of: draft) { _, v in if v != comment.draft { mk.edit { $0.setComment(comment.id, draft: v) } } }
    }
}

struct NewCommentSheet: View {
    @ObservedObject var mk: MarketingModel
    @Environment(\.dismiss) private var dismiss
    @State private var channel: Channel = .x; @State private var accountID = ""; @State private var author = ""; @State private var text = ""; @State private var link = ""
    private var accounts: [Account] { mk.data.accounts.filter { $0.channel == channel } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a comment").font(HarborFont.display(20))
            HStack { Picker("Channel", selection: $channel) { ForEach(Channel.allCases) { Text($0.title).tag($0) } }.onChange(of: channel) { _, _ in accountID = accounts.first?.id ?? "" }
                Picker("Account", selection: $accountID) { ForEach(accounts) { Text($0.label).tag($0.id) } } }
            MKText(label: "Who wrote it", text: $author); MKText(label: "Comment", text: $text, lines: 3); MKText(label: "Link to it", text: $link)
            HStack { Spacer(); Button("Cancel") { dismiss() }.buttonStyle(HarborButtonStyle(primary: false))
                Button("Add") { mk.edit { $0.comments.append(EngagementComment(channel: channel, accountID: accountID, author: author, text: text, link: link)) }; dismiss() }.buttonStyle(HarborButtonStyle()).disabled(text.isEmpty || accountID.isEmpty) }
        }.padding(20).frame(width: 480).onAppear { accountID = accounts.first?.id ?? "" }
    }
}

// MARK: Outreach

/// Reddit threads and X people to reach out to, the draft, the status, and the competitors never to contact.
struct OutreachTab: View {
    @ObservedObject var mk: MarketingModel
    @State private var filter: OutreachStatus? = nil
    @State private var editing: String?
    @State private var skipHandle = ""; @State private var skipNote = ""

    private var rows: [OutreachItem] { mk.data.outreach.filter { filter == nil || $0.status == filter }.sorted { $0.foundAt > $1.foundAt } }
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Segmented(items: [("All", Optional<OutreachStatus>.none)] + OutreachStatus.allCases.map { ($0.title, Optional($0)) }, selection: $filter, compact: true)
                    Spacer(); Button("Add thread or person") { let o = OutreachItem(who: ""); mk.edit { $0.outreach.append(o) }; editing = o.id }.buttonStyle(HarborButtonStyle())
                }
                if rows.isEmpty { MKPanel { MKEmpty(text: "Nothing tracked. Add a Reddit thread or an X person: their problem, whether you reply in the thread or DM, and your draft.") } }
                else { ScrollView { LazyVStack(spacing: 8) { ForEach(rows) { row($0) } } } }
            }
            MKPanel(title: "SKIP LIST: COMPETITORS") {
                Text("Never contacted. An outreach item matching one of these is flagged.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                ForEach(mk.data.skipList) { s in
                    HStack { VStack(alignment: .leading) { Text(s.handle).font(.system(size: 13, weight: .semibold)); if !s.note.isEmpty { Text(s.note).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary) } }
                        Spacer(); Button { mk.edit { d in d.skipList.removeAll { $0.id == s.id } } } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(HarborColor.textSecondary) }
                }
                TextField("@handle or profile link", text: $skipHandle).textFieldStyle(.roundedBorder); TextField("Note (optional)", text: $skipNote).textFieldStyle(.roundedBorder)
                Button("Add to skip list") { mk.edit { $0.skipList.append(SkipEntry(handle: skipHandle, note: skipNote)) }; skipHandle = ""; skipNote = "" }.buttonStyle(HarborButtonStyle(primary: false)).disabled(skipHandle.trimmingCharacters(in: .whitespaces).isEmpty)
            }.frame(width: 300)
        }
        .sheet(item: Binding(get: { editing.map { Wrapped(id: $0) } }, set: { editing = $0?.id })) { OutreachSheet(mk: mk, id: $0.id) }
    }
    private func row(_ o: OutreachItem) -> some View {
        let skipped = mk.data.outreachIsSkipped(o)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) { SignalPill(o.platform.title, color: o.platform == .reddit ? HarborColor.accentText : HarborColor.quiet); SignalPill(o.mode.title, color: HarborColor.pr)
                    if skipped { SignalPill("COMPETITOR: SKIP", color: HarborColor.ci) }; Text(o.foundAt.mkDay).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary) }
                Text(o.who.isEmpty ? "(untitled)" : o.who).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(HarborColor.text).lineLimit(1)
                if !o.problem.isEmpty { Text(o.problem).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary).lineLimit(2) }
            }
            Spacer(minLength: 6)
            Menu { ForEach(OutreachStatus.allCases, id: \.self) { s in Button(s.title) { mk.edit { d in if let k = d.outreach.firstIndex(where: { $0.id == o.id }) { d.outreach[k].status = s } } } } } label: {
                SignalPill(o.status.title, color: o.status == .converted ? HarborColor.dirty : o.status == .todo ? HarborColor.waiting : HarborColor.pr) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(12).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(skipped ? HarborColor.ci : HarborColor.line)).contentShape(Rectangle()).onTapGesture { editing = o.id }
    }
}

struct OutreachSheet: View {
    @ObservedObject var mk: MarketingModel; let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var o = OutreachItem(who: ""); @State private var loaded = false
    var body: some View {
        MKSheet(title: "Outreach", width: 560) {
            if loaded {
                VStack(alignment: .leading, spacing: 12) {
                    if mk.data.outreachIsSkipped(o) { Label("This looks like a competitor on your skip list. Do not contact them.", systemImage: "xmark.octagon.fill").foregroundStyle(HarborColor.ci).font(.system(size: 12.5, weight: .semibold)) }
                    HStack { Picker("Where", selection: $o.platform) { ForEach(OutreachPlatform.allCases, id: \.self) { Text($0.title).tag($0) } }
                        Picker("How", selection: $o.mode) { ForEach(OutreachMode.allCases, id: \.self) { Text($0.title).tag($0) } }
                        Picker("Status", selection: $o.status) { ForEach(OutreachStatus.allCases, id: \.self) { Text($0.title).tag($0) } } }
                    MKText(label: o.platform == .reddit ? "Thread title or person" : "Person", text: $o.who); MKText(label: "Link", text: $o.link)
                    DatePicker("Found", selection: $o.foundAt, displayedComponents: .date)
                    Picker("App", selection: $o.app) { Text("None").tag(""); ForEach(mk.data.apps) { Text($0.name).tag($0.name) } }
                    MKText(label: "Their problem", text: $o.problem, lines: 3); MKText(label: "Draft", text: $o.draft, lines: 6); MKText(label: "Notes", text: $o.notes, lines: 2)
                    HStack { CopyButton(text: o.draft, label: "Copy draft"); if let u = webURL(o.link) { Link(destination: u) { Label("Open", systemImage: "arrow.up.right.square") }.buttonStyle(HarborButtonStyle(primary: false)) }
                        Spacer(); Button("Delete", role: .destructive) { mk.edit { d in d.outreach.removeAll { $0.id == id } }; dismiss() }.buttonStyle(.plain).foregroundStyle(HarborColor.ci) }
                }
            }
        }
        .onAppear { if let x = mk.data.outreach.first(where: { $0.id == id }) { o = x; loaded = true } }
        .onDisappear { if loaded { mk.edit { d in if let k = d.outreach.firstIndex(where: { $0.id == id }) { d.outreach[k] = o } } } }
    }
}
