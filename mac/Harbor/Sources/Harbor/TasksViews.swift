import SwiftUI
import HarborDesign

let marketingTags = ["Asset", "Content", "Copy revision", "Campaign", "Other"]

/// Tasks plus general notes for one project. `area` nil = product work, "marketing" = marketing work.
/// `panel` is the compact right-hand version (always a list); otherwise the center version with Board and List.
struct TasksView: View {
    let p: Project; @ObservedObject var model: AppModel
    var area: String? = nil
    var panel = false
    @AppStorage("tasks.layout") private var layout = "board"
    @State private var draft = ""; @State private var kind = "task"; @State private var tag = "Asset"

    private var mine: [NodeItem] { model.nodes.filter { $0.projectId == p.id && ($0.area ?? "") == (area ?? "") } }
    private var tasks: [NodeItem] { mine.filter { $0.kind != "note" && $0.kind != "idea" } }
    private var notes: [NodeItem] { mine.filter { $0.kind == "note" || $0.kind == "idea" } }
    private var title: String { area == "marketing" ? "Marketing" : "Tasks and notes" }

    var body: some View {
        let open = tasks.filter { $0.status != "done" }.count
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(HarborFont.display(panel ? 16 : 17)).foregroundStyle(HarborColor.text)
                Text("\(open) open").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                Spacer()
                if !panel { IconSegmented(items: [("rectangle.split.3x1", "board", "Board"), ("list.bullet", "list", "List")], selection: $layout) }
            }
            addBar
            if area == "marketing" && tasks.isEmpty && notes.isEmpty {
                Text("Register what you are working on or should work on: asset creation, content and writing revisions, campaigns.").font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary)
            }
            if !panel && layout == "board" {
                HStack(alignment: .top, spacing: 12) { column("Open", "open", HarborColor.waiting); column("In progress", "doing", HarborColor.pr); column("Done", "done", HarborColor.dirty) }
            } else {
                ForEach(["open", "doing", "done"], id: \.self) { st in ForEach(tasks.filter { $0.status == st }) { TaskRow(n: $0, model: model) } }
                if tasks.isEmpty { Text("No tasks yet.").font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary) }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("GENERAL NOTES").font(HarborFont.mono(10.5, weight: .bold)).foregroundStyle(HarborColor.textSecondary)
                ForEach(notes) { TaskRow(n: $0, model: model) }
                if notes.isEmpty { Text("Notes and ideas that are not tasks yet. Pick Note or Idea above.").font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary) }
            }.padding(.top, 6)
            if p.tasks > 0 && area == nil { Text("Claude's own task lists add \(p.tasks) more open items.").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
    }

    private var addBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Picker("Kind", selection: $kind) { ForEach(["task", "bug", "question", "note", "idea"], id: \.self) { Text($0.capitalized).tag($0) } }.labelsHidden().frame(width: 96)
                if area == "marketing" { Picker("Category", selection: $tag) { ForEach(marketingTags, id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 116) }
                if !panel { field; addButton }
            }
            if panel { HStack(spacing: 8) { field; addButton } }
        }
    }
    private var field: some View { TextField(area == "marketing" ? "Add a marketing task or note" : "Add a task or a note", text: $draft).textFieldStyle(.roundedBorder).onSubmit(add) }
    private var addButton: some View { Button("Add", action: add).buttonStyle(HarborButtonStyle()).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty) }
    private func add() {
        let t = draft.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
        model.addNode(project: p.id, text: t, kind: kind, area: area, tag: area == "marketing" ? tag : nil); draft = ""
    }

    private func column(_ t: String, _ st: String, _ c: Color) -> some View {
        let items = tasks.filter { $0.status == st }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(.system(size: 12.5, weight: .bold)).foregroundStyle(HarborColor.text); Text("\(items.count)").font(HarborFont.mono(11)).foregroundStyle(HarborColor.textSecondary) }
            ForEach(items) { n in TaskRow(n: n, model: model, card: true).draggable(n.id) }
            if items.isEmpty { Text("Drag a task here").font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary).frame(maxWidth: .infinity, minHeight: 40) }
            Spacer(minLength: 0)
        }
        .padding(10).frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
        .background(HarborColor.surfaceRaised.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .dropDestination(for: String.self) { ids, _ in ids.forEach { model.setNode($0, status: st) }; return !ids.isEmpty }
    }
}

/// One task or note: tick, kind, text, and a note area for context about it.
struct TaskRow: View {
    let n: NodeItem; @ObservedObject var model: AppModel; var card = false
    @State private var open = false
    @State private var detail = ""
    @State private var text = ""
    @FocusState private var focus: Bool
    private var isTask: Bool { n.kind != "note" && n.kind != "idea" }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if isTask {
                    Button { model.setNode(n.id, status: n.status == "done" ? "open" : "done") } label: { Image(systemName: n.status == "done" ? "checkmark.circle.fill" : n.status == "doing" ? "circle.lefthalf.filled" : "circle").foregroundStyle(n.status == "done" ? HarborColor.dirty : n.status == "doing" ? HarborColor.pr : HarborColor.textSecondary) }.buttonStyle(.plain).accessibilityLabel(n.status == "done" ? "Mark open" : "Mark done")
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        SignalPill(n.kind.uppercased(), color: n.kind == "bug" ? HarborColor.ci : n.kind == "question" ? HarborColor.waiting : HarborColor.quiet)
                        if let t = n.tag, !t.isEmpty { SignalPill(t.uppercased(), color: HarborColor.tasks) }
                    }
                    Text(n.text).font(.system(size: 13)).foregroundStyle(n.status == "done" ? HarborColor.textSecondary : HarborColor.text).strikethrough(n.status == "done").fixedSize(horizontal: false, vertical: true)
                    if !open, let d = n.detail, !d.isEmpty { NoteText(text: d) }
                }
                Spacer(minLength: 0)
                Button { open.toggle(); if open { detail = n.detail ?? ""; text = n.text } } label: { Image(systemName: (n.detail ?? "").isEmpty ? "text.bubble" : "text.bubble.fill").foregroundStyle(HarborColor.textSecondary) }.buttonStyle(.plain).help("Notes on this item")
                Menu {
                    if isTask { Button("Open") { model.setNode(n.id, status: "open") }; Button("In progress") { model.setNode(n.id, status: "doing") }; Button("Done") { model.setNode(n.id, status: "done") } }
                    else { Button("Turn into a task") { model.setNode(n.id, kind: "task") } }
                    Divider()
                    if n.area == "marketing" { Button("Move to Tasks and notes") { model.setNode(n.id, area: "product") } } else { Button("Send to Marketing") { model.setNode(n.id, area: "marketing") } }
                    Button("Delete", role: .destructive) { model.deleteNode(n.id) }
                } label: { Image(systemName: "ellipsis").foregroundStyle(HarborColor.textSecondary) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            if open {
                TextField("Task", text: $text).textFieldStyle(.roundedBorder).onSubmit(save)
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $detail).font(.system(size: 13)).scrollContentBackground(.hidden).focused($focus)
                        .padding(.horizontal, 3).padding(.vertical, 4).frame(minHeight: 84, maxHeight: 220)
                    if detail.isEmpty { Text("Add context: what is this about, links, what done looks like. Press Return for a new line.").font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary).padding(.horizontal, 8).padding(.vertical, 4).allowsHitTesting(false) }
                }
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(HarborColor.line))
                HStack { Spacer(); Button("Cancel") { open = false }.buttonStyle(HarborButtonStyle(primary: false)); Button("Save", action: save).buttonStyle(HarborButtonStyle()) }
            }
        }
        .padding(card ? 10 : 6).frame(maxWidth: .infinity, alignment: .leading)
        .background(card ? HarborColor.surface : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(card ? HarborColor.line : .clear))
    }
    private func save() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        model.setNode(n.id, text: t.isEmpty ? n.text : t, detail: detail); open = false
    }
}

/// A note under a task: short ones sit inline, long ones get a fixed window you can scroll to read the whole thing.
struct NoteText: View {
    let text: String
    private var long: Bool { text.split(separator: "\n", omittingEmptySubsequences: false).count > 3 || text.count > 180 }
    var body: some View {
        let t = Text(text).font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        if long { ScrollView { t }.frame(height: 60) } else { t }
    }
}
