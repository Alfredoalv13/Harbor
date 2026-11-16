import SwiftUI

extension AppModel {
    var visibleProjects: [Project] { projects.filter { !hidden.contains($0.id) && !removed.contains($0.id) } }
    /// Things only the user can unblock: Claude questions and failing CI. Shown as the menu bar badge.
    var urgentCount: Int { visibleProjects.reduce(0) { $0 + $1.claude + ($1.ci == "fail" ? 1 : 0) } }
    var needsYou: [Project] { visibleProjects.filter { $0.attention > 0 }.sorted { $0.attention > $1.attention } }
}

struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "shippingbox.fill")
            if model.urgentCount > 0 { Text("\(model.urgentCount)").monospacedDigit() }
        }
    }
}

struct MenuBarContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    private func show() { if !WindowHider.showMain() { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) } }

    var body: some View {
        let top = Array(model.needsYou.prefix(5))
        if top.isEmpty {
            Text(model.projects.isEmpty ? "No projects yet" : "All clear")
        } else {
            Text("Needs you")
            ForEach(top) { p in
                Button("\(p.name)  ·  \(p.summaryLine)") { show(); model.selectedID = p.id; model.openProject(p.id) }
            }
        }
        Divider()
        Button("Open Harbor") { show() }.keyboardShortcut("o")
        Button(model.scanning ? "Scanning…" : "Refresh now") { model.rescan(); model.refreshMetrics() }.disabled(model.scanning)
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Quit Harbor") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
