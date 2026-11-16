import SwiftUI
import HarborSync

struct SettingsView: View {
    @ObservedObject var store: PhoneStore
    @State private var confirmForget = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Your Mac") {
                    if let p = store.portfolio {
                        row("Name", p.macName)
                        if let s = p.scannedAt { row("Last scan", relative(s)) }
                        row("Last change", relative(p.generatedAt))
                        row("Mac app", p.appVersion)
                    }
                    if let t = store.lastSync { row("Checked", relative(t)) }
                    if case .failed(let m) = store.syncState { Text(m).foregroundStyle(Brand.waiting).font(.footnote) }
                    if store.sample { Text("You are looking at sample data.").font(.footnote).foregroundStyle(Brand.mute) }
                }.listRowBackground(Brand.panel)
                Section("Hidden on your Mac") {
                    let hidden = store.projects.filter { store.hiddenIDs.contains($0.id) }
                    if hidden.isEmpty { Text("None").foregroundStyle(Brand.mute) }
                    ForEach(hidden, id: \.id) { Text($0.name).foregroundStyle(Brand.fg) }
                }.listRowBackground(Brand.panel)
                Section("Privacy") {
                    Text("This app only reads what your Mac publishes to your private iCloud: counts, titles, short excerpts and totals, encrypted. Keys, code and customer data stay on your Mac.")
                        .font(.footnote).foregroundStyle(Brand.mute)
                }.listRowBackground(Brand.panel)
                Section {
                    Button(store.sample ? "Leave sample data" : "Forget this Mac", role: .destructive) { confirmForget = true }
                }.listRowBackground(Brand.panel)
            }
            .scrollContentBackground(.hidden).background(Brand.bg)
            .navigationTitle("Settings")
            .confirmationDialog(store.sample ? "Leave sample data?" : "Forget this Mac?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button(store.sample ? "Leave sample data" : "Forget this Mac", role: .destructive) { store.forgetMac() }
            } message: { Text("Saved data is removed from this phone. Nothing changes on your Mac.") }
        }
    }
    private func row(_ k: String, _ v: String) -> some View { LabeledContent { Text(v).foregroundStyle(Brand.mute) } label: { Text(k).foregroundStyle(Brand.fg) } }
}
