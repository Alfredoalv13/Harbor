import SwiftUI

@main
struct HarborApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    init() { Prefs.register() }

    var body: some Scene {
        WindowGroup(id: "main") { ContentView(model: model).tint(BC.orange).background(WindowAccessor()) }
            .windowStyle(.hiddenTitleBar)
            .windowToolbarStyle(.unified)
            .commands {
                CommandGroup(replacing: .newItem) {}
                CommandGroup(after: .sidebar) {
                    Button("Cycle Sidebar") { model.cycleSidebar() }.keyboardShortcut("s", modifiers: [.control, .command])
                    Divider()
                    ForEach(Array(AppSection.allCases.enumerated()), id: \.element.id) { i, s in Button("Go to \(s.title)") { WindowHider.showMain(); model.go(s) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command) }
                }
                CommandGroup(replacing: .help) {
                    Menu("Harbor Tour") {
                        Button("Replay from the start") { WindowHider.showMain(); model.onboarding.replay() }
                        Divider()
                        ForEach(Tour.chapters, id: \.firstStep) { ch in
                            Button("\(ch.title) (step \(ch.range))") { WindowHider.showMain(); model.onboarding.replayChapter(from: ch.firstStep) }
                        }
                    }
                    Button("Set Up Connections…") { WindowHider.showMain(); model.openWizard("welcome") }
                    Divider()
                    Button("Reset Onboarding Progress") { model.onboarding.resetProgress() }
                }
                CommandGroup(replacing: .saveItem) { Button("Hide Window") { WindowHider.hideMain() }.keyboardShortcut("w") }
            }
        MenuBarExtra { MenuBarContent(model: model) } label: { MenuBarLabel(model: model) }
        Settings { SettingsView(model: model).tint(BC.orange) }
    }
}
