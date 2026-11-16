import SwiftUI
import AppKit
import HarborDesign
import HarborSync

/// Reads the shared agent folder (`~/Harbor Agent/worklog`). Cheap to poll: it re-reads only when the folder changes.
@MainActor
final class ChangeLogStore: ObservableObject {
    static let shared = ChangeLogStore()
    @Published private(set) var events: [ChangeEvent] = []
    private var stamp = ""

    private static func fingerprint(_ root: URL) -> String {
        let dir = root.appendingPathComponent("worklog", isDirectory: true).path
        let m = ((try? FileManager.default.attributesOfItem(atPath: dir))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(m)-\((try? FileManager.default.contentsOfDirectory(atPath: dir).count) ?? 0)"
    }
    func refresh(force: Bool = false) async {
        let root = Prefs.agentRoot, s = Self.fingerprint(root)
        guard force || s != stamp else { return }
        stamp = s
        events = await Task.detached { ChangeLog.load(root: root) }.value
    }
}

/// Shows `sub` inside the agent folder in Finder, falling back to the folder itself (created if missing) so the button always does something.
func revealAgentFolder(_ sub: String? = nil) {
    let root = Prefs.agentRoot, fm = FileManager.default
    try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    let target = sub.map { root.appendingPathComponent($0, isDirectory: true) }.flatMap { fm.fileExists(atPath: $0.path) ? $0 : nil } ?? root
    NSWorkspace.shared.activateFileViewerSelecting([target])
}

func copyToPasteboard(_ s: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }

extension ChangeKind {
    var color: Color {
        switch self {
        case .feature: HarborColor.accentText; case .fix: HarborColor.ci; case .improvement: HarborColor.pr; case .design: HarborColor.tasks; case .release: HarborColor.dirty
        case .legal: HarborColor.quiet; case .website: HarborColor.pr; case .docs: HarborColor.quiet; case .infra: HarborColor.quiet; case .marketing: HarborColor.waiting
        case .decision: HarborColor.waiting; case .other: HarborColor.quiet
        }
    }
}

// MARK: change log

/// Everything that changed in one app, newest first: the shared memory agents read before they start and write when they finish.
struct ChangelogTab: View {
    let p: Project; @ObservedObject var model: AppModel
    @ObservedObject private var store = ChangeLogStore.shared
    @State private var filter: ChangeKind?
    @State private var query = ""
    @State private var logging = false
    @State private var copied = false

    private var mine: [ChangeEvent] { ChangeLog.events(for: p.name, id: p.id, in: store.events) }
    private var shown: [ChangeEvent] {
        mine.filter { (filter == nil || $0.kind == filter) && (query.isEmpty || [$0.event, $0.details ?? "", $0.version ?? "", $0.actor].contains { $0.localizedCaseInsensitiveContains(query) }) }
    }
    private var days: [(day: Date, items: [ChangeEvent])] {
        let cal = Calendar.current
        let g = Dictionary(grouping: shown) { cal.startOfDay(for: $0.date ?? .distantPast) }
        return g.keys.sorted(by: >).map { ($0, g[$0]!) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            toolbar
            if mine.isEmpty { empty } else {
                StateStrip(events: mine)
                kindChips
                if shown.isEmpty { Text("Nothing matches.").font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary).padding(.top, 8) }
                ForEach(days, id: \.day) { d in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(dayTitle(d.day).uppercased()).font(HarborFont.mono(10.5, weight: .bold)).foregroundStyle(HarborColor.textSecondary).padding(.top, 6)
                        VStack(spacing: 0) {
                            ForEach(Array(d.items.enumerated()), id: \.element.id) { i, e in
                                if i > 0 { Divider().overlay(HarborColor.line) }
                                ChangeRow(e: e)
                            }
                        }.background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(HarborColor.line))
                    }
                }
            }
        }
        .task { while !Task.isCancelled { await store.refresh(); try? await Task.sleep(nanoseconds: 3_000_000_000) } }
        .sheet(isPresented: $logging) { LogChangeSheet(p: p) }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Change log").font(HarborFont.display(17)).foregroundStyle(HarborColor.text)
                Text("\(mine.count) \(mine.count == 1 ? "entry" : "entries")").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) { Image(systemName: "magnifyingglass").foregroundStyle(HarborColor.textSecondary); TextField("Search", text: $query).textFieldStyle(.plain) }
                .padding(.horizontal, 10).frame(width: 170, height: 32).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(HarborColor.line))
            Menu {
                Button("Copy instructions for this app's CLAUDE.md") { copyToPasteboard(ChangeLogText.agentSnippet(app: p.name)); flashCopied() }
                Button("Show the log folder in Finder") { revealAgentFolder("worklog") }
            } label: { Label(copied ? "Copied" : "Agent setup", systemImage: copied ? "checkmark" : "cpu").font(.system(size: 12.5, weight: .semibold)) }.menuStyle(.borderlessButton).fixedSize()
            Button { logging = true } label: { Label("Log a change", systemImage: "plus") }.buttonStyle(HarborButtonStyle())
        }
    }

    private var kindChips: some View {
        let counts = Dictionary(grouping: mine, by: \.kind).mapValues(\.count)
        let present = ChangeKind.allCases.filter { counts[$0] != nil }
        return ScrollView(.horizontal, showsIndicators: false) {
            Segmented(items: [("All \(mine.count)", ChangeKind?.none)] + present.map { ("\($0.title) \(counts[$0]!)", Optional($0)) }, selection: $filter, compact: true)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "list.bullet.rectangle").font(.system(size: 26)).foregroundStyle(HarborColor.accentText)
            Text("No changes logged for \(ChangeLog.shortName(p.name)) yet").font(HarborFont.display(17)).foregroundStyle(HarborColor.text)
            Text("Every time an agent or you changes the app (a fix, a feature, a UI tweak, a release, legal text, the website) it logs one entry here. Add the instructions below to the app's CLAUDE.md and every agent that works on it will read this log first and write to it when it finishes.")
                .font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Copy instructions for CLAUDE.md") { copyToPasteboard(ChangeLogText.agentSnippet(app: p.name)); flashCopied() }.buttonStyle(HarborButtonStyle())
                Button("Log the first change") { logging = true }.buttonStyle(HarborButtonStyle(primary: false))
                if copied { Text("Copied").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
            }
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous)).overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
    }

    private func flashCopied() { copied = true; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false } }
    private func dayTitle(_ d: Date) -> String {
        if d == .distantPast { return "Undated" }
        let c = Calendar.current
        if c.isDateInToday(d) { return "Today" }
        if c.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().year())
    }
}

/// Where the app stands, from its own log: latest version, last change, recent activity, anything flagged.
private struct StateStrip: View {
    let events: [ChangeEvent]
    var body: some View {
        let now = Date(), week = now.addingTimeInterval(-7 * 86_400), fortnight = now.addingTimeInterval(-14 * 86_400)
        let version = events.first { !($0.version ?? "").isEmpty }
        let flagged = events.filter { ["blocked", "needs review"].contains(($0.status ?? "").lowercased()) && ($0.date ?? .distantPast) > fortnight }.count
        HStack(spacing: 12) {
            stat("LATEST VERSION", version?.version ?? "Not logged", version.flatMap(\.date).map { "logged \(rel($0))" } ?? "Add --version when releasing")
            stat("LAST CHANGE", events.first?.date.map(rel) ?? "Unknown", events.first.map { "\($0.kind.title) by \($0.actor)" } ?? "")
            stat("LAST 7 DAYS", "\(events.filter { ($0.date ?? .distantPast) > week }.count)", "entries")
            stat("FLAGGED", "\(flagged)", flagged == 0 ? "nothing blocked or waiting" : "blocked or needs review, 14 days", warn: flagged > 0)
        }
    }
    private func rel(_ d: Date) -> String { d.formatted(.relative(presentation: .named)) }
    private func stat(_ label: String, _ value: String, _ note: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(HarborFont.mono(10)).foregroundStyle(HarborColor.textSecondary)
            Text(value).font(HarborFont.display(20)).foregroundStyle(warn ? HarborColor.ci : HarborColor.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(note).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary).lineLimit(1)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(HarborColor.line))
    }
}

private struct ChangeRow: View {
    let e: ChangeEvent
    @State private var open = false
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: e.kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(e.kind.color).frame(width: 30, height: 30)
                .background(e.kind.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(e.event).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(HarborColor.text).fixedSize(horizontal: false, vertical: true)
                    if let v = e.version, !v.isEmpty { SignalPill("v\(v.hasPrefix("v") ? String(v.dropFirst()) : v)", color: HarborColor.dirty) }
                    if let s = e.status, !["done", ""].contains(s.lowercased()) { SignalPill(s, color: ["blocked"].contains(s.lowercased()) ? HarborColor.ci : HarborColor.waiting) }
                }
                if let d = e.details, !d.isEmpty {
                    Text(d).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary).lineLimit(open ? nil : 2).fixedSize(horizontal: false, vertical: true)
                        .onTapGesture { open.toggle() }.help(open ? "Collapse" : "Show all")
                }
                Text("\(e.kind.title) · \(e.actor)\(e.date.map { " · " + $0.formatted(date: .omitted, time: .shortened) } ?? "")")
                    .font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
            }
            Spacer(minLength: 0)
            if let l = e.link, let u = URL(string: l), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
                Button { NSWorkspace.shared.open(u) } label: { Image(systemName: "arrow.up.right.square") }.buttonStyle(.plain).foregroundStyle(HarborColor.accentText).help(l)
            }
        }.padding(.horizontal, 14).padding(.vertical, 12)
    }
}

struct LogChangeSheet: View {
    let p: Project
    @Environment(\.dismiss) private var dismiss
    @State private var kind = ChangeKind.improvement
    @State private var event = ""
    @State private var details = ""
    @State private var version = ""
    @State private var link = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Log a change to \(ChangeLog.shortName(p.name))").font(HarborFont.display(20)).foregroundStyle(HarborColor.text)
            Picker("Type", selection: $kind) { ForEach(ChangeKind.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) } }
            TextField("What changed (one line)", text: $event).textFieldStyle(.roundedBorder)
            TextEditor(text: $details).font(.system(size: 13)).frame(height: 90).overlay(RoundedRectangle(cornerRadius: 6).stroke(HarborColor.line))
                .overlay(alignment: .topLeading) { if details.isEmpty { Text("Details: what and why (optional)").foregroundStyle(.tertiary).padding(6).allowsHitTesting(false) } }
            HStack { TextField("Version (optional)", text: $version).textFieldStyle(.roundedBorder); TextField("Link: PR, commit, page (optional)", text: $link).textFieldStyle(.roundedBorder) }
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(HarborColor.ci) }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction); Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(event.trimmingCharacters(in: .whitespaces).isEmpty) }
        }.padding(24).frame(width: 480)
    }

    private func save() {
        func opt(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
        let e = ChangeEvent(id: ChangeLog.newID(actor: "Me"), when: ISO8601DateFormatter().string(from: Date()), actor: "Me", app: ChangeLog.shortName(p.name),
                            type: kind.rawValue, version: opt(version), status: "Done", event: event.trimmingCharacters(in: .whitespacesAndNewlines), details: opt(details), link: opt(link))
        do { try ChangeLog.write(e, root: Prefs.agentRoot); Task { await ChangeLogStore.shared.refresh(force: true) }; dismiss() }
        catch { self.error = "Could not write to \(Prefs.agentRoot.path)." }
    }
}
