import SwiftUI
import ServiceManagement
import UserNotifications

struct SettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        TabView {
            GeneralSettings(model: model).tabItem { Label("General", systemImage: "gearshape") }
            NotificationSettings(model: model).tabItem { Label("Notifications", systemImage: "bell") }
            PhoneSettings(model: model, sync: model.sync).tabItem { Label("iPhone", systemImage: "iphone") }
            AgentSettings(model: model, agent: model.agent).tabItem { Label("Agents", systemImage: "cpu") }
            DataSettings(model: model).tabItem { Label("Data", systemImage: "externaldrive") }
        }
        .frame(width: 500, height: 480)
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: AppModel
    @AppStorage(Prefs.scanMinutes) private var scanMinutes = 15
    @State private var root = ""
    @State private var scanned: Date?
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var tourChip = true
    @State private var tourSample = true

    var body: some View {
        Form {
            if !model.hidden.isEmpty || !model.removed.isEmpty {
                Section("Hidden and removed projects") {
                    ForEach(model.hidden, id: \.self) { id in
                        HStack { Text(model.projects.first { $0.id == id }?.name ?? id); Text("hidden").foregroundStyle(.secondary); Spacer(); Button("Show") { model.unhide(id) } }
                    }
                    ForEach(model.removed, id: \.self) { id in
                        HStack { Text(model.projects.first { $0.id == id }?.name ?? id); Text("removed").foregroundStyle(.secondary); Spacer(); Button("Restore") { model.restore(id) } }
                    }
                }
            }
            Section("Onboarding") {
                Toggle("Show the Take the tour chip on Home", isOn: $tourChip).onChange(of: tourChip) { model.onboarding.setChipEnabled(tourChip) }
                Toggle("Show sample data until a folder is connected", isOn: $tourSample).onChange(of: tourSample) { model.onboarding.setSampleData(tourSample) }
                HStack { Button("Replay onboarding") { WindowHider.showMain(); model.onboarding.replay() }; Text("Also in Help, Harbor tour.").font(.caption).foregroundStyle(.secondary) }
            }
            Section("Projects") {
                LabeledContent("Folder") {
                    HStack {
                        Text(root.isEmpty ? "Not chosen" : root).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        Button("Choose…") { model.chooseRoot(); root = model.config.root }
                    }
                }
                Picker("Rescan every", selection: $scanMinutes) {
                    Text("5 minutes").tag(5); Text("15 minutes").tag(15); Text("30 minutes").tag(30); Text("1 hour").tag(60)
                }
                .onChange(of: scanMinutes) { model.startRefreshLoop() }
                LabeledContent("Last scan") { Text(scanned.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Never").foregroundStyle(.secondary) }
            }
            Section("Startup") {
                Toggle("Open Harbor at login", isOn: Binding(get: { login }, set: setLogin))
                if let e = loginError { Text(e).font(.caption).foregroundStyle(.secondary) }
                Text("Closing the window keeps Harbor running in the menu bar so scans and alerts continue. Quit from the menu bar item or with ⌘Q.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { root = model.config.root; scanned = model.config.scannedAt; tourChip = model.onboarding.progress.chipEnabled; tourSample = model.onboarding.progress.sampleData }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            login = on; loginError = nil
        } catch {
            login = SMAppService.mainApp.status == .enabled
            loginError = "Could not change this. Open Harbor from the Applications folder and try again."
        }
    }
}

private struct NotificationSettings: View {
    @ObservedObject var model: AppModel
    @AppStorage(Prefs.notifyClaude) private var claude = true
    @AppStorage(Prefs.notifyCI) private var ci = true
    @AppStorage(Prefs.notifyPR) private var pr = true
    @AppStorage(Prefs.quietOn) private var quiet = false
    @AppStorage(Prefs.quietStart) private var start = 22
    @AppStorage(Prefs.quietEnd) private var end = 7
    @State private var status: UNAuthorizationStatus?
    @State private var available = true

    var body: some View {
        Form {
            Section("Alert me when") {
                Toggle("Claude asks a new question", isOn: $claude)
                Toggle("CI starts failing", isOn: $ci)
                Toggle("A new pull request opens", isOn: $pr)
            }
            Section("Quiet hours") {
                Toggle("Pause alerts", isOn: $quiet)
                if quiet {
                    Picker("From", selection: $start) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) } }
                    Picker("Until", selection: $end) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) } }
                    Text("Alerts during quiet hours are skipped. The items still appear in the app.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("macOS permission") {
                if !available {
                    Text("Alerts work in the installed app. Run tools/make_app.sh --install to try them.").font(.caption).foregroundStyle(.secondary)
                } else {
                    switch status {
                    case .authorized, .provisional: Label("Allowed", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                    case .denied:
                        HStack { Text("Blocked in System Settings."); Spacer(); Button("Open System Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) } }
                    default:
                        HStack { Text("Not asked yet."); Spacer(); Button("Allow notifications") { Task { await model.notifier.requestAccess(); await refresh() } } }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await refresh() }
    }

    private func refresh() async {
        let s = await model.notifier.authorizationStatus()
        available = s != nil; status = s
    }
}

private struct DataSettings: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Section("What Harbor reads") {
                Text("Your project folders and their git history, the Claude Code conversation files in ~/.claude/projects, GitHub through the gh command line, and revenue and traffic totals from the accounts you connect. Titles, counts and short excerpts are kept. Nothing is uploaded.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Keys") {
                Text("API keys live in your Mac's Keychain, are never shown again after saving, and are sent only to the service they belong to.").font(.callout).foregroundStyle(.secondary)
                Button("Manage connections…") { WindowHider.showMain(); model.openScreen("connections") }
            }
            Section("Files") {
                Button("Show data folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.support]) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct PhoneSettings: View {
    @ObservedObject var model: AppModel
    @ObservedObject var sync: SyncCoordinator
    @AppStorage(Prefs.syncOn) private var on = false
    @AppStorage(Prefs.syncQuestionText) private var questionText = true
    @AppStorage(Prefs.syncDocs) private var docs = true
    @AppStorage(Prefs.syncMarketing) private var marketingSync = true

    var body: some View {
        Form {
            Section("Show Harbor on your iPhone") {
                Toggle("Sync through iCloud", isOn: $on).disabled(!SyncCoordinator.available)
                    .onChange(of: on) { sync.settingsChanged() }
                if !SyncCoordinator.available {
                    Text("This build has no iCloud access. Sync needs the app signed with the iCloud entitlement (tools/Entitlements.cloudkit.plist).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Include the text of Claude's questions", isOn: $questionText).disabled(!on)
                    .onChange(of: questionText) { sync.requestPublish(after: 0.5) }
                Toggle("Include change logs, product docs and pitches", isOn: $docs).disabled(!on)
                    .onChange(of: docs) { sync.requestPublish(after: 0.5) }
                Toggle("Include Marketing (ideas, calendar, posts, comments, funnel)", isOn: $marketingSync).disabled(!on)
                    .onChange(of: marketingSync) { sync.requestPublish(after: 0.5) }
                Text("Only counts, titles, short excerpts and revenue and traffic totals are sent, encrypted, to your private iCloud. API keys, code and customer data never leave this Mac. With question text off, the phone shows that a question exists but not what it says.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Status") {
                Button("Send everything to the phone again") { sync.republishAll() }.disabled(!on)
                LabeledContent("State") { Text(sync.status).foregroundStyle(sync.failed ? Color.red : Color.secondary) }
                if let t = sync.lastPublished { LabeledContent("Last update") { Text(t.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary) } }
                if let c = sync.lastCounts { LabeledContent("Last change") { Text("\(c.saved) sent, \(c.deleted) removed, \(c.unchanged) unchanged").foregroundStyle(.secondary) } }
                Button("Update now") { Task { await sync.publishNow() } }.disabled(!sync.enabled)
            }
        }
        .formStyle(.grouped)
    }
}

private struct AgentSettings: View {
    @ObservedObject var model: AppModel
    @ObservedObject var agent: AgentBridge
    @AppStorage(Prefs.agentShareEnabled) private var share = false
    @AppStorage(Prefs.agentWriteEnabled) private var write = false
    @AppStorage(Prefs.agentApproveFirst) private var approveFirst = true
    @AppStorage(Prefs.agentShareFinancials) private var financials = false
    @State private var excluded = Set(Prefs.agentExcludedIDs)

    var body: some View {
        Form {
            Section("Share with an agent") {
                Toggle("Share a live copy of my projects", isOn: $share).onChange(of: share) { agent.settingsChanged() }
                Text("Writes plain files to a folder on this Mac for an outside agent to read. API keys, file paths and conversation transcripts are never included.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Let the agent add and edit tasks, notes and ideas", isOn: $write).disabled(!share).onChange(of: write) { agent.settingsChanged() }
                Toggle("Ask me before applying its changes", isOn: $approveFirst).disabled(!share || !write).onChange(of: approveFirst) { agent.settingsChanged() }
                Toggle("Include revenue and traffic numbers", isOn: $financials).disabled(!share).onChange(of: financials) { agent.settingsChanged() }
                Text("The agent can only change items it created itself. Harbor has to be running for it to see updates.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Folder") {
                LabeledContent("Location") {
                    HStack {
                        Text("~/Harbor Agent").foregroundStyle(.secondary)
                        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([agent.folderURL]) }.disabled(!share)
                    }
                }
                if let t = agent.lastWritten { LabeledContent("Last written") { Text(t.formatted(date: .omitted, time: .standard)).foregroundStyle(.secondary) } }
                if !agent.status.isEmpty { LabeledContent("State") { Text(agent.status).foregroundStyle(.secondary) } }
                Button("Update now") { agent.exportNow() }.disabled(!share)
            }
            if !agent.pending.isEmpty {
                Section("Waiting for approval") {
                    ForEach(agent.pending) { p in
                        HStack {
                            Text(p.summary).lineLimit(2)
                            Spacer()
                            Button("Approve") { agent.approve(p.id) }.disabled(!agent.canDecide)
                            Button("Reject") { agent.reject(p.id) }
                        }
                    }
                    HStack { Button("Approve all") { agent.approveAll() }.disabled(!agent.canDecide); Button("Reject all") { agent.rejectAll() } }
                }
            }
            Section("Recent activity") {
                if agent.activity.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
                ForEach(Array(agent.activity.suffix(8).enumerated()), id: \.offset) { _, a in
                    Text("\(a.at.formatted(date: .omitted, time: .shortened))  \(a.text)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Section("Hidden from the agent") {
                ForEach(model.projects) { p in
                    Toggle(p.name, isOn: Binding(get: { excluded.contains(p.id) }, set: { on in
                        if on { excluded.insert(p.id) } else { excluded.remove(p.id) }
                        UserDefaults.standard.set(excluded.sorted(), forKey: Prefs.agentExcluded)
                        agent.requestExport(after: 0.5)
                    }))
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { agent.refreshUI() }
    }
}
