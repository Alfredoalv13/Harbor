import SwiftUI
import HarborDesign
import HarborConnectors

/// What each source needs, in the words the wizard shows. Keys go straight to the Keychain and are never shown again.
struct SourceGuide {
    var url: String? = nil
    var urlLabel: String? = nil
    var steps: [String]
    var perms: [String] = []
    var note: String? = nil
    enum Field { case none, key, json }
    var field: Field = .none
    var fieldLabel = ""
}

enum WizardData {
    static let steps = ["welcome", "folders", "claude", "github", "lemonsqueezy", "stripe", "plausible", "ga", "projects", "done"]
    static let sources = ["folders", "claude", "github", "lemonsqueezy", "stripe", "plausible", "ga"]
    static let guides: [String: SourceGuide] = [
        "github": SourceGuide(url: "https://github.com/settings/personal-access-tokens/new", urlLabel: "Create a fine-grained token on GitHub",
            steps: ["Easiest: use the GitHub command line. Click “Open Terminal and sign in”, choose GitHub.com, HTTPS, and sign in with the browser. Come back and press Test connection.",
                    "Or paste a fine-grained personal access token below. Create it at the link: Resource owner = you, Repository access = “All repositories” (or only the ones you want), then set the permissions below. Set an expiry you are comfortable with."],
            perms: ["Metadata: Read-only (added automatically)", "Pull requests: Read-only", "Actions: Read-only", "Everything else: No access"],
            note: "Harbor only reads pull request counts and the latest CI result. It never writes to GitHub.", field: .key, fieldLabel: "Fine-grained token (optional if you signed in with gh)"),
        "claude": SourceGuide(steps: ["Nothing to paste. Harbor reads the Claude Code conversation files that already live in ~/.claude/projects on this Mac.", "Press Test connection. macOS may ask whether Harbor can access files; allow it.", "Conversations only open in the Claude desktop app if “entry points” is enabled in Claude's settings."],
            note: "Only titles, timestamps, task lists and the last question are read. Nothing is uploaded anywhere."),
        "folders": SourceGuide(steps: ["Choose the folder that contains one sub-folder per project (for example “Projects”).", "Enter the GitHub account or organisation names that own your repos, separated by commas. Clones of other people's repos you never worked on are skipped.", "Press Test connection, then Scan now. macOS asks permission the first time for Desktop or Documents folders."],
            note: "Scanning is read-only: git history, folder names and Claude Code conversations."),
        "lemonsqueezy": SourceGuide(url: "https://app.lemonsqueezy.com/settings/api", urlLabel: "Open Lemon Squeezy API settings",
            steps: ["Open the link and sign in.", "Click “+” to create an API key, name it “Harbor”, and copy it right away (it is shown once).", "Paste it below and press Save to Keychain, then Test connection."],
            perms: ["Lemon Squeezy API keys cannot be limited to read-only. Harbor sends only GET requests, and you can revoke the key at the same page at any time."], field: .key, fieldLabel: "Lemon Squeezy API key"),
        "stripe": SourceGuide(url: "https://dashboard.stripe.com/apikeys", urlLabel: "Open Stripe API keys",
            steps: ["Open the link and choose “Create restricted key”.", "Name it “Harbor” and set only the permissions below. Leave everything else as None.", "Create the key, copy it (it starts with rk_live_), paste it below, then Save to Keychain and Test connection."],
            perms: ["Subscriptions: Read", "Charges: Read", "Refunds: Read", "Products: Read", "Prices: Read"], note: "Never use your full secret key (sk_live_…).", field: .key, fieldLabel: "Stripe restricted key (rk_…)"),
        "plausible": SourceGuide(url: "https://plausible.io/settings#api-keys", urlLabel: "Open Plausible API keys",
            steps: ["Open the link and sign in.", "Under API Keys choose “New API key”, pick the Stats API type, and name it “Harbor”.", "Paste it below, Save to Keychain, then set each project's site domain in the Projects step and Test connection."],
            perms: ["Stats API (read-only by design)"], field: .key, fieldLabel: "Plausible Stats API key"),
        "ga": SourceGuide(url: "https://console.cloud.google.com/iam-admin/serviceaccounts", urlLabel: "Open Google Cloud service accounts",
            steps: ["In Google Cloud pick or create a project, then enable the “Google Analytics Data API” (https://console.cloud.google.com/apis/library/analyticsdata.googleapis.com).",
                    "Create a service account named “Harbor”, open it, then Keys → Add key → JSON. A .json file downloads.",
                    "In Google Analytics (https://analytics.google.com/analytics/web/#/admin) open Property access management and add the service account's email as a Viewer.",
                    "Paste the whole contents of the .json file below, Save to Keychain, add each project's GA4 property id in the Projects step, then Test connection."],
            perms: ["Viewer role on the GA4 property (read-only)", "Scope: analytics.readonly"], field: .json, fieldLabel: "Service account JSON key"),
    ]
    static let unlocks: [String: [String]] = [
        "folders": ["The project list", "Commits and weekly activity", "Uncommitted work", "Last activity times"],
        "claude": ["Questions Claude is waiting on", "Unfinished tasks", "Conversation counts and links"],
        "github": ["Open pull requests", "CI status", "Links to the repo, Actions and PRs"],
        "lemonsqueezy": ["MRR, subscribers and churn", "Revenue by plan", "Revenue chart"],
        "stripe": ["MRR, subscribers and churn", "Revenue by plan", "Revenue chart"],
        "plausible": ["Visitors per day", "Traffic sources", "Bounce rate and visit length"],
        "ga": ["Visitors per day", "Traffic sources", "Bounce rate and visit length"],
    ]
    static func title(_ id: String) -> String { id == "welcome" ? "Overview" : id == "projects" ? "Projects" : id == "done" ? "Summary" : (sourceNames[id] ?? id) }
    static func linkified(_ s: String) -> AttributedString {
        let md = s.replacingOccurrences(of: #"https?://[^\s)]+"#, with: "[$0]($0)", options: .regularExpression)
        return (try? AttributedString(markdown: md)) ?? AttributedString(s)
    }
}

struct WizardView: View {
    @ObservedObject var model: AppModel
    let step: String
    private var connected: Int { WizardData.sources.filter { model.sourceInfo[$0]?.status == "connected" }.count }

    var body: some View {
        HStack(spacing: 0) {
            rail
            ScrollView {
                Group {
                    switch step {
                    case "welcome": WelcomeStep(model: model)
                    case "projects": ProjectsStep(model: model)
                    case "done": DoneStep(model: model)
                    default: SourceStep(model: model, id: step).id(step)
                    }
                }.padding(.horizontal, 34).padding(.top, 62).padding(.bottom, 34).frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(HarborColor.canvas.ignoresSafeArea())
        .onExitCommand { model.closeWizard() }
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(connected) of \(WizardData.sources.count) connected").font(.system(size: 12.5, weight: .bold)).foregroundStyle(HarborColor.text)
                GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(HarborColor.surfaceRaised); Capsule().fill(HarborColor.accent).frame(width: g.size.width * CGFloat(connected) / CGFloat(WizardData.sources.count)) } }.frame(height: 6)
            }.padding(.bottom, 12)
            ForEach(WizardData.steps, id: \.self) { id in
                let isSource = WizardData.sources.contains(id), ok = model.sourceInfo[id]?.status == "connected"
                Button { model.openWizard(id) } label: {
                    HStack(spacing: 10) {
                        Circle().fill(!isSource ? Color.clear : ok ? HarborColor.dirty : HarborColor.quiet.opacity(0.5)).overlay(Circle().stroke(isSource ? .clear : HarborColor.quiet, lineWidth: 1.5)).frame(width: 9, height: 9)
                        Text(WizardData.title(id)).font(.system(size: 13.5, weight: step == id ? .bold : .regular)).foregroundStyle(step == id ? HarborColor.text : HarborColor.textSecondary)
                        Spacer()
                    }.padding(.horizontal, 10).padding(.vertical, 8).background(step == id ? HarborColor.surface : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(alignment: .leading) { if step == id { Capsule().fill(HarborColor.accent).frame(width: 3, height: 18).offset(x: -4) } }
                }.buttonStyle(.plain)
            }
            Spacer()
            Button("Close wizard") { model.closeWizard() }.buttonStyle(HarborButtonStyle(primary: false))
        }
        .padding(.horizontal, 16).padding(.top, 60).padding(.bottom, 20).frame(width: 240)
        .background(HarborColor.surfaceRaised.ignoresSafeArea())
        .overlay(alignment: .trailing) { Rectangle().fill(HarborColor.line).frame(width: 1).ignoresSafeArea() }
    }
}

private func stepTitle(_ t: String) -> some View { Text(t).font(HarborFont.display(28)).foregroundStyle(HarborColor.text) }
private func footnote(_ t: String) -> some View { Text(t).font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary).fixedSize(horizontal: false, vertical: true) }
private func good(_ t: String) -> some View { Text(t).font(.system(size: 13)).foregroundStyle(HarborColor.dirty).fixedSize(horizontal: false, vertical: true) }
private func bad(_ t: String) -> some View { Text(t).font(.system(size: 13)).foregroundStyle(HarborColor.ci).fixedSize(horizontal: false, vertical: true) }

struct WelcomeStep: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Set up Harbor")
            Text("Harbor only shows real data. Each source below unlocks specific cards; anything you skip shows a “Connect …” message instead of a made-up number. Keys are stored in your Mac's Keychain, never in files, logs or chat.").foregroundStyle(HarborColor.text).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(WizardData.sources, id: \.self) { id in
                    VStack(alignment: .leading, spacing: 4) { Text(sourceNames[id] ?? id).font(.system(size: 14, weight: .bold)).foregroundStyle(HarborColor.text); Text((WizardData.unlocks[id] ?? []).joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary) }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HarborColor.line))
                }
            }
            footnote("\(WizardData.sources.filter { model.sourceInfo[$0]?.status == "connected" }.count) of \(WizardData.sources.count) connected. You can reopen this wizard from Connections at any time.")
            HStack { Button("Skip setup") { model.closeWizard() }.buttonStyle(HarborButtonStyle(primary: false)); Spacer(); Button("Start") { model.openWizard("folders") }.buttonStyle(HarborButtonStyle()) }
        }
    }
}

struct SourceStep: View {
    @ObservedObject var model: AppModel
    let id: String
    @State private var secret = ""
    @State private var saveFailed = false
    @State private var saved = false
    @State private var root = ""
    @State private var owners = ""
    private var g: SourceGuide { WizardData.guides[id] ?? SourceGuide(steps: []) }
    private var info: SourceInfo? { model.sourceInfo[id] }
    private var next: String { let i = WizardData.sources.firstIndex(of: id).map { $0 + 1 } ?? 0; return i < WizardData.sources.count ? WizardData.sources[i] : "projects" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepTitle(sourceNames[id] ?? id)
            (Text("Unlocks: ").bold() + Text((WizardData.unlocks[id] ?? []).joined(separator: " · "))).font(.system(size: 13)).foregroundStyle(HarborColor.textSecondary)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(g.steps.enumerated()), id: \.offset) { i, t in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)").font(HarborFont.mono(11, weight: .bold)).foregroundStyle(HarborColor.onAccent).frame(width: 20, height: 20).background(HarborColor.accent, in: Circle())
                        Text(WizardData.linkified(t)).font(.system(size: 13.5)).foregroundStyle(HarborColor.text).tint(HarborColor.accentText).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let u = g.url, let url = URL(string: u) { Button(g.urlLabel ?? "Open") { NSWorkspace.shared.open(url) }.buttonStyle(HarborButtonStyle()) }
            if !g.perms.isEmpty {
                VStack(alignment: .leading, spacing: 4) { Text("Minimum permissions").font(.system(size: 12.5, weight: .bold)).foregroundStyle(HarborColor.text); ForEach(g.perms, id: \.self) { Text("• \($0)").font(.system(size: 12.5)).foregroundStyle(HarborColor.textSecondary) } }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HarborColor.line))
            }
            if let n = g.note { footnote(n) }
            if id == "github" { Button("Open Terminal and sign in with gh") { model.ghLogin() }.buttonStyle(HarborButtonStyle(primary: false)) }
            if id == "folders" { foldersForm }
            if g.field != .none { keyForm }
            testRow
            if ["lemonsqueezy", "stripe", "plausible", "ga"].contains(id) { assignRow }
            HStack { Button("Skip this one") { model.openWizard(next) }.buttonStyle(HarborButtonStyle(primary: false)); Spacer(); Button(info?.status == "connected" ? "Next" : "Next without connecting") { model.openWizard(next) }.buttonStyle(HarborButtonStyle()) }.padding(.top, 6)
        }
        .onAppear { root = model.config.root; owners = model.config.owners }
        .onChange(of: model.config.root) { root = model.config.root }
    }

    private var foldersForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            field("Projects folder") { HStack { TextField("/Users/you/Projects", text: $root).textFieldStyle(.roundedBorder); Button("Choose…") { model.chooseRoot() }.buttonStyle(HarborButtonStyle(primary: false)) } }
            field("GitHub owners") { TextField("your-github-name, your-org", text: $owners).textFieldStyle(.roundedBorder) }
            HStack(spacing: 10) {
                Button("Save") { model.setRoot(root: root, owners: owners) }.buttonStyle(HarborButtonStyle(primary: false))
                Button(model.scanning ? "Scanning…" : "Scan now") { model.setRoot(root: root, owners: owners); model.rescan() }.buttonStyle(HarborButtonStyle()).disabled(root.isEmpty || model.scanning)
            }
            if let e = model.scanError { bad(e) }
            if model.config.scannedAt != nil && model.scanError == nil { good("Last scan finished. \(model.projects.count) projects loaded.") }
        }
    }

    private var keyForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            field(g.fieldLabel) {
                if g.field == .json { TextEditor(text: $secret).font(.system(size: 12, design: .monospaced)).frame(height: 90).scrollContentBackground(.hidden).padding(6).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(HarborColor.line)) }
                else { SecureField("Paste here. It goes straight to your Keychain.", text: $secret).textFieldStyle(.roundedBorder).onSubmit(saveSecret) }
            }
            HStack(spacing: 10) {
                Button("Save to Keychain", action: saveSecret).buttonStyle(HarborButtonStyle()).disabled(secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if info?.status == "connected" && id != "github" { Button("Remove key") { model.deleteKey(id); saved = false }.buttonStyle(HarborButtonStyle(primary: false)) }
            }
            if saved { good("Saved to the Keychain and checking it now. The field was cleared; the key is not shown again.") }
            if saveFailed { bad("The Keychain did not accept the key. Try again, or unlock your login keychain.") }
        }.onChange(of: secret) { if !secret.isEmpty { saved = false; saveFailed = false } }
    }
    private func saveSecret() {
        let s = secret.trimmingCharacters(in: .whitespacesAndNewlines); guard !s.isEmpty else { return }
        let ok = model.saveKey(id, secret: s)
        secret = ""; saved = ok; saveFailed = !ok
    }

    /// A connected key only fetches numbers for projects mapped to it, so assign it here instead of hunting for the Projects step.
    private var assignRow: some View {
        let revenue = id == "lemonsqueezy" || id == "stripe"
        let used = model.projects.filter { (revenue ? model.mapping[$0.id]?.revenue : model.mapping[$0.id]?.traffic) == id }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Which project is this for?").font(.system(size: 12.5, weight: .bold)).foregroundStyle(HarborColor.text)
            if info?.status != "connected" { footnote("Save and test the key first, then pick the project here.") }
            else {
                HStack(spacing: 8) {
                    Menu("Use for a project…") {
                        ForEach(model.projects, id: \.id) { p in
                            Button(p.name) { model.setMapping(p.id) { m in if revenue { m.revenue = id; m.revenueRef = nil } else { m.traffic = id; m.trafficRef = nil } } }
                        }
                    }.fixedSize()
                    ForEach(used, id: \.id) { p in SignalPill(p.name.uppercased(), color: HarborColor.tasks) }
                }
                if used.isEmpty { footnote("Not used by any project yet, so no numbers show on the dashboard.") }
                else if let p = used.first(where: { model.metrics[$0.id] == nil }), model.refreshing { footnote("Fetching numbers for \(p.name)…") }
                else { footnote("Revenue appears on that project's card after the first fetch, even if it is $0.") }
            }
        }
    }

    private var testRow: some View {
        HStack(spacing: 12) {
            Button(model.testing.contains(id) ? "Testing…" : "Test connection") { model.testSource(id) }.buttonStyle(HarborButtonStyle(primary: false)).disabled(model.testing.contains(id))
            if let t = model.testResults[id], !model.testing.contains(id) { Text((t.ok ? "✓ " : "✗ ") + t.message).font(.system(size: 13)).foregroundStyle(t.ok ? HarborColor.dirty : HarborColor.ci).fixedSize(horizontal: false, vertical: true) }
            else if let d = info?.detail { footnote(d) }
        }
    }
    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(HarborColor.textSecondary); content() }
    }
}

/// A text field that saves when you press Return or leave it, so typing a repo name does not trigger a scan per keystroke.
struct CommitField: View {
    let placeholder: String; let initial: String; let commit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField(placeholder, text: $text).textFieldStyle(.roundedBorder).focused($focused)
            .onAppear { text = initial }
            .onSubmit { commit(text.trimmingCharacters(in: .whitespaces)) }
            .onChange(of: focused) { if !focused { commit(text.trimmingCharacters(in: .whitespaces)) } }
            .onChange(of: initial) { if !focused { text = initial } }
    }
}

struct ProjectsStep: View {
    @ObservedObject var model: AppModel
    static let refHint = ["lemonsqueezy": "Store id, or product:ID for one app (optional)", "stripe": "Product id, prod_… (optional)", "plausible": "Site domain, e.g. example.com", "ga": "GA4 property id (digits)"]
    private var rows: [Project] { model.projects.filter { !model.hidden.contains($0.id) && !model.removed.contains($0.id) } }
    private func connected(_ ids: [String]) -> [String] { ids.filter { model.sourceInfo[$0]?.status == "connected" } }
    private func host(_ u: String?) -> String { guard let u, let h = URL(string: u)?.host else { return "" }; return h.replacingOccurrences(of: "www.", with: "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepTitle("Projects")
            footnote("Confirm which repo, website and billing product belong to each project so the numbers land on the right card. Only connected sources can be picked. Changes save when you press Return or leave a field.")
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, p in row(p); if i < rows.count - 1 { Divider().overlay(HarborColor.line) } }
                if rows.isEmpty { footnote("No projects yet. Finish the Project folders step and scan first.").padding(14) }
            }.background(HarborColor.surface, in: RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous)).overlay(RoundedRectangle(cornerRadius: HarborRadius.card, style: .continuous).stroke(HarborColor.line))
            HStack(spacing: 12) {
                Button(model.refreshing ? "Refreshing…" : "Fetch numbers now") { model.refreshMetrics() }.buttonStyle(HarborButtonStyle()).disabled(model.refreshing)
                footnote("Revenue and traffic refresh every hour on their own.")
            }
            HStack { Button("Back") { model.openWizard("folders") }.buttonStyle(HarborButtonStyle(primary: false)); Spacer(); Button("Finish") { model.openWizard("done") }.buttonStyle(HarborButtonStyle()) }
        }
    }

    private func row(_ p: Project) -> some View {
        let m = model.mapping[p.id] ?? ProjectMapping(), live = model.metrics[p.id]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) { AppIconTile(id: p.id, symbol: p.card.symbol, size: 28); Text(p.name).font(.system(size: 14, weight: .bold)).foregroundStyle(HarborColor.text); Spacer() }
            HStack(alignment: .top, spacing: 10) {
                CommitField(placeholder: "owner/name", initial: m.repo ?? p.repo ?? "") { v in if v != (m.repo ?? p.repo ?? "") { model.setMapping(p.id) { $0.repo = v.isEmpty ? nil : v } } }.frame(maxWidth: .infinity)
                CommitField(placeholder: "https://example.com", initial: m.deployUrl ?? "") { v in model.setMapping(p.id) { $0.deployUrl = v.isEmpty ? nil : v } }.frame(maxWidth: .infinity)
            }
            HStack(alignment: .top, spacing: 10) {
                sourcePicker(p, m, live, revenue: true).frame(maxWidth: .infinity)
                sourcePicker(p, m, live, revenue: false).frame(maxWidth: .infinity)
            }
        }.padding(14)
    }

    private func sourcePicker(_ p: Project, _ m: ProjectMapping, _ live: ProjectMetrics?, revenue: Bool) -> some View {
        let options = connected(revenue ? ["lemonsqueezy", "stripe"] : ["plausible", "ga"])
        let cur = (revenue ? m.revenue : m.traffic) ?? "", ref = (revenue ? m.revenueRef : m.trafficRef) ?? ""
        return VStack(alignment: .leading, spacing: 4) {
            Text(revenue ? "Revenue" : "Traffic").font(HarborFont.mono(10)).foregroundStyle(HarborColor.textSecondary)
            Picker("", selection: Binding(get: { cur }, set: { v in
                model.setMapping(p.id) { mm in
                    if revenue { mm.revenue = v.isEmpty ? nil : v; mm.revenueRef = nil } else { mm.traffic = v.isEmpty ? nil : v; mm.trafficRef = nil; if v == "plausible", !host(mm.deployUrl).isEmpty { mm.trafficRef = host(mm.deployUrl) } }
                } })) {
                Text(options.isEmpty ? "Connect a source first" : "Not set up").tag("")
                ForEach(options, id: \.self) { Text(sourceNames[$0] ?? $0).tag($0) }
            }.labelsHidden()
            if !cur.isEmpty {
                CommitField(placeholder: Self.refHint[cur] ?? "", initial: ref.isEmpty && cur == "plausible" ? host(m.deployUrl) : ref) { v in model.setMapping(p.id) { mm in if revenue { mm.revenueRef = v.isEmpty ? nil : v } else { mm.trafficRef = v.isEmpty ? nil : v } } }
                if cur == "lemonsqueezy" {
                    Menu("Pick a product…") {
                        if model.lemonProducts.isEmpty { Text(model.lemonProductsError ?? "Loading products…") }
                        ForEach(model.lemonProducts, id: \.id) { pr in Button("\(pr.name)  (\(pr.id))") { model.setMapping(p.id) { $0.revenueRef = "product:\(pr.id)" } } }
                        Divider(); Button("All products in the account") { model.setMapping(p.id) { $0.revenueRef = nil } }
                    }.fixedSize().onAppear { if model.lemonProducts.isEmpty { model.loadLemonProducts() } }
                    footnote("Same account for several apps? Pick the product that belongs to this project so its income stays separate.")
                }
                if let e = live?.errors.first(where: { $0.lowercased().hasPrefix(cur) }) { bad(e).font(.system(size: 11.5)) }
                else if (revenue ? live?.revenue != nil : live?.traffic != nil) { good("Live").font(.system(size: 11.5)) }
            }
        }
    }
}

struct DoneStep: View {
    @ObservedObject var model: AppModel
    var body: some View {
        let missing = WizardData.sources.filter { model.sourceInfo[$0]?.status != "connected" }, n = WizardData.sources.count - missing.count
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("\(n) of \(WizardData.sources.count) connected")
            if missing.isEmpty { good("Everything is connected. Every card now shows live data.") } else {
                Text("Still missing, and what each would unlock:").foregroundStyle(HarborColor.text)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(missing, id: \.self) { id in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(sourceNames[id] ?? id).font(.system(size: 14, weight: .bold)).foregroundStyle(HarborColor.text)
                            Text((WizardData.unlocks[id] ?? []).joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(HarborColor.textSecondary)
                            Button("Set up") { model.openWizard(id) }.buttonStyle(HarborButtonStyle(primary: false))
                        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(HarborColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HarborColor.line))
                    }
                }
            }
            HStack { Spacer(); Button("Close") { model.closeWizard() }.buttonStyle(HarborButtonStyle()) }
        }
    }
}
