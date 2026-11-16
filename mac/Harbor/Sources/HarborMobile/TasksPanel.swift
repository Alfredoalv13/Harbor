import SwiftUI
import HarborSync
import HarborDesign

let phoneKinds = ["task", "bug", "question", "note", "idea"]
let phoneMarketingTags = ["Asset", "Content", "Copy revision", "Campaign", "Other"]

/// Your own tasks and notes for one project: add, tick off, edit, add context, delete. Changes go to the Mac through iCloud.
struct TasksPanel: View {
    @ObservedObject var store: PhoneStore
    let project: ProjectSnapshot
    @State private var area = ""            // "" = product, "marketing"
    @State private var draft = ""
    @State private var kind = "task"
    @State private var tag = "Asset"
    @State private var editing: NodeSnapshot?
    @FocusState private var typing: Bool

    private var mine: [NodeSnapshot] { store.nodes(for: project.id).filter { ($0.area ?? "") == area } }
    private func isTask(_ n: NodeSnapshot) -> Bool { n.kind != "note" && n.kind != "idea" }
    private var tasks: [NodeSnapshot] { mine.filter(isTask) }
    private var notes: [NodeSnapshot] { mine.filter { !isTask($0) } }

    var body: some View {
        let open = tasks.filter { $0.status != "done" }.count
        VStack(alignment: .leading, spacing: 16) {
            Card {
                HStack {
                    SectionLabel("Your tasks and notes")
                    Spacer()
                    Text("\(open) open").font(.footnote).foregroundStyle(Brand.mute)
                }
                Picker("Area", selection: $area) { Text("Product").tag(""); Text("Marketing").tag("marketing") }.pickerStyle(.segmented)
                addBar
                if store.syncPending { Label("Waiting to reach your Mac", systemImage: "arrow.triangle.2.circlepath").font(.footnote).foregroundStyle(Brand.mute) }
            }
            if tasks.isEmpty && notes.isEmpty {
                Card { Text(area == "marketing" ? "Register what you are working on or should work on: assets, content, copy revisions, campaigns." : "None yet. Add a task or a note above.").foregroundStyle(Brand.mute) }
            }
            ForEach([("open", "Open", Brand.waiting), ("doing", "In progress", Brand.pr), ("done", "Done", Brand.dirty)], id: \.0) { st, title, color in
                let items = tasks.filter { $0.status == st }
                if !items.isEmpty {
                    Card {
                        HStack(spacing: 6) { Circle().fill(color).frame(width: 8, height: 8); SectionLabel(title); Text("\(items.count)").font(.footnote).foregroundStyle(Brand.mute) }
                        ForEach(items, id: \.id) { row($0) }
                    }
                }
            }
            if !notes.isEmpty {
                Card { SectionLabel("General notes"); ForEach(notes, id: \.id) { row($0) } }
            }
            if project.tasks > 0 && area.isEmpty {
                Card { Label(project.tasks == 1 ? "1 unfinished task in Claude's list" : "\(project.tasks) unfinished tasks in Claude's list", systemImage: "checklist").foregroundStyle(Brand.tasks) }
            }
        }
        .sheet(item: $editing) { n in NodeEditor(store: store, node: n) }
    }

    private var addBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Kind", selection: $kind) { ForEach(phoneKinds, id: \.self) { Text($0.capitalized).tag($0) } }
                    if area == "marketing" { Picker("Category", selection: $tag) { ForEach(phoneMarketingTags, id: \.self) { Text($0).tag($0) } } }
                } label: {
                    HStack(spacing: 4) { Text(kind.capitalized); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)) }
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Brand.fg).padding(.horizontal, 10).frame(minHeight: 44)
                        .background(Brand.bg, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Brand.line))
                }
                TextField(area == "marketing" ? "Add a marketing task or note" : "Add a task or a note", text: $draft)
                    .focused($typing).submitLabel(.done).onSubmit(add).textFieldStyle(.roundedBorder).frame(minHeight: 44)
                Button(action: add) { Image(systemName: "plus").font(.system(size: 16, weight: .bold)).foregroundStyle(Brand.onAccent).frame(width: 44, height: 44).background(Brand.accent, in: Circle()) }
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty).opacity(draft.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1).accessibilityLabel("Add")
            }
        }
    }

    private func add() {
        guard store.addNode(project: project.id, text: draft, kind: kind, area: area.isEmpty ? nil : area, tag: area == "marketing" ? tag : nil) != nil else { return }
        draft = ""
    }

    private func row(_ n: NodeSnapshot) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if isTask(n) {
                Button { store.setNode(n.id, status: n.status == "done" ? "open" : "done") } label: {
                    Image(systemName: n.status == "done" ? "checkmark.circle.fill" : n.status == "doing" ? "circle.lefthalf.filled" : "circle")
                        .font(.system(size: 22)).foregroundStyle(n.status == "done" ? Brand.dirty : n.status == "doing" ? Brand.pr : Brand.mute).frame(width: 44, height: 44)
                }.accessibilityLabel(n.status == "done" ? "Mark open" : "Mark done")
            }
            VStack(alignment: .leading, spacing: 6) {
                Button { editing = n } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Chip(text: n.kind.uppercased(), color: n.kind == "bug" ? Brand.ci : n.kind == "question" ? Brand.waiting : Brand.mute)
                            if let t = n.tag, !t.isEmpty { Chip(text: t.uppercased(), color: Brand.tasks) }
                        }
                        Text(n.text).foregroundStyle(n.status == "done" ? Brand.mute : Brand.fg).strikethrough(n.status == "done").multilineTextAlignment(.leading)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if let d = n.detail, !d.isEmpty { NoteText(text: d).onTapGesture { editing = n } }
            }.padding(.vertical, 10)
            Menu {
                if isTask(n) {
                    Button("Open", systemImage: "circle") { store.setNode(n.id, status: "open") }
                    Button("In progress", systemImage: "circle.lefthalf.filled") { store.setNode(n.id, status: "doing") }
                    Button("Done", systemImage: "checkmark.circle") { store.setNode(n.id, status: "done") }
                } else { Button("Turn into a task", systemImage: "checklist") { store.setNode(n.id, kind: "task") } }
                Divider()
                if n.area == "marketing" { Button("Move to Tasks and notes", systemImage: "arrow.uturn.left") { store.setNode(n.id, area: "product") } }
                else { Button("Send to Marketing", systemImage: "megaphone") { store.setNode(n.id, area: "marketing") } }
                Button("Delete", systemImage: "trash", role: .destructive) { store.deleteNode(n.id) }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Brand.mute).frame(width: 44, height: 44) }.accessibilityLabel("More")
        }
    }
}

extension NodeSnapshot: Identifiable {}

/// Edit one task or note: its text, kind, status and the context notes.
struct NodeEditor: View {
    @ObservedObject var store: PhoneStore
    let node: NodeSnapshot
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var detail = ""
    @State private var kind = "task"
    @State private var status = "open"
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Task") { TextField("What needs doing", text: $text, axis: .vertical).lineLimit(1...5) }.listRowBackground(Brand.panel)
                Section("Notes on this item") {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $detail).scrollContentBackground(.hidden).frame(minHeight: 160)
                        if detail.isEmpty { Text("Add context: what is this about, links, what done looks like").foregroundStyle(Brand.mute).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                    }
                }.listRowBackground(Brand.panel)
                Section {
                    Picker("Kind", selection: $kind) { ForEach(phoneKinds, id: \.self) { Text($0.capitalized).tag($0) } }
                    if kind != "note" && kind != "idea" {
                        Picker("Status", selection: $status) { Text("Open").tag("open"); Text("In progress").tag("doing"); Text("Done").tag("done") }
                    }
                }.listRowBackground(Brand.panel)
                Section { Button("Delete", role: .destructive) { confirmDelete = true } }.listRowBackground(Brand.panel)
            }
            .scrollContentBackground(.hidden).background(Brand.bg)
            .navigationTitle("Edit").navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
            .confirmationDialog("Delete this item?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { store.deleteNode(node.id); dismiss() }
            }
        }
        .onAppear { text = node.text; detail = node.detail ?? ""; kind = node.kind; status = node.status }
        .presentationDetents([.large])
    }

    private func save() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let changed = t != node.text || detail != (node.detail ?? "") || kind != node.kind || status != node.status
        if changed {
            store.setNode(node.id, status: status != node.status ? status : nil, kind: kind != node.kind ? kind : nil,
                          text: t != node.text ? t : nil, detail: detail != (node.detail ?? "") ? detail : nil)
        }
        dismiss()
    }
}

private extension View {
    func navigationBarTitleDisplayModeInline() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

/// A note under a task: short ones sit inline, long ones get a fixed window you can scroll to read the whole thing.
struct NoteText: View {
    let text: String
    private var long: Bool { text.split(separator: "\n", omittingEmptySubsequences: false).count > 3 || text.count > 140 }
    var body: some View {
        let t = Text(text).font(.footnote).foregroundStyle(Brand.mute).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        if long { ScrollView { t }.frame(height: 76) } else { t }
    }
}
