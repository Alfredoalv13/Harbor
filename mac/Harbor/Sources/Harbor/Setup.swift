import SwiftUI
import AppKit
import HarborConnectors

enum AppPaths {
    static var support: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Harbor", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    static var projectsJSON: URL { support.appendingPathComponent("projects.json") }
    static var config: URL { support.appendingPathComponent("config.json") }
    static var names: URL { support.appendingPathComponent("name-fixes.json") }   // optional {"folder name": "display name"}
    static var display: URL { support.appendingPathComponent("display-names.json") }   // {"project id": "name typed in the app"}
    static var icons: URL { let u = support.appendingPathComponent("icons"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    static var overrides: URL { support.appendingPathComponent("overrides.json") }
    static var mapping: URL { support.appendingPathComponent("mapping.json") }
}

struct SetupConfig: Codable {
    var root = ""        // folder that holds one sub-folder per project
    var owners = ""      // GitHub accounts/orgs whose clones count as yours, comma separated
    var scannedAt: Date?
    var wizardDone: Bool?
    static func load() -> SetupConfig {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return (try? d.decode(SetupConfig.self, from: Data(contentsOf: AppPaths.config))) ?? SetupConfig()
    }
    func save() { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; if let d = try? e.encode(self) { try? d.write(to: AppPaths.config, options: .atomic) } }
}

extension AppModel {
    private func jsLit(_ v: Any) -> String { (try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed])).flatMap { String(data: $0, encoding: .utf8) } ?? "null" }
    private static let testable: Set<String> = ["github", "claude", "folders", "lemonsqueezy", "stripe", "plausible", "ga"]

    func pushConfig(scanError: String? = nil) {
        var c: [String: Any] = ["root": config.root, "owners": config.owners, "scanning": scanning, "platform": "mac"]
        c["scannedAt"] = config.scannedAt.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull()
        c["scanError"] = scanError ?? NSNull()
        c["wizardDone"] = true   // the web page must never open its own wizard
        send("hb.setConfig(\(jsLit(c)))")
    }

    /// Reports what is connected right now. Keys are never sent, only whether one is stored.
    func pushSources() {
        let stored = Set(Keychain.stored())
        func status(_ id: String, _ ok: Bool, _ okText: String, _ missText: String) -> SourceInfo {
            if let t = testResults[id], !t.ok, ok || stored.contains(id) { return SourceInfo(status: "error", detail: t.message) }
            return SourceInfo(status: ok ? "connected" : "missing", detail: ok ? okText : missText)
        }
        var info: [String: SourceInfo] = [:]
        let scanned = FileManager.default.fileExists(atPath: AppPaths.projectsJSON.path)
        info["folders"] = status("folders", !config.root.isEmpty && scanned, "Scanning \(config.root)", config.root.isEmpty ? "No project folder chosen." : "Folder chosen but not scanned yet.")
        info["claude"] = status("claude", ConnectionTester().claude().ok, "Reading ~/.claude/projects on this Mac.", "No Claude Code history found yet.")
        info["github"] = status("github", ghAuthed || stored.contains("github"), stored.contains("github") ? "Token saved in the Keychain." : "Signed in with the gh command line.", "Not signed in to GitHub.")
        for id in ["lemonsqueezy", "stripe", "plausible", "ga"] { info[id] = status(id, stored.contains(id), "Key saved in the Keychain.", "No key saved.") }
        sourceInfo = info
        let out: [String: Any] = info.mapValues { ["status": $0.status, "detail": $0.detail] }
        send("hb.setSources(\(jsLit(out)))")
    }

    func detectGitHub() {
        Task.detached { [weak self] in
            let ok = ShellRunner().run("gh", ["auth", "status"]).status == 0
            await MainActor.run { self?.ghAuthed = ok; self?.pushSources() }
        }
    }

    func testSource(_ id: String) {
        guard Self.testable.contains(id) else { return }
        // plausible and ga need a site or property to check against: use the first project mapped to that source
        let ref = mapping.values.first { ($0.traffic == id) && !($0.trafficRef ?? "").isEmpty }?.trafficRef
        let root = config.root
        Task { @MainActor in
            testing.insert(id); defer { testing.remove(id) }
            let r = await ConnectionTester().test(id, ref: ref, root: root)
            testResults[id] = r
            if id == "github" { ghAuthed = r.ok && !Keychain.stored().contains("github") ? true : ghAuthed }
            send("hb.testResult(\(jsLit(id)), \(r.ok), \(jsLit(r.message)))")
            pushSources()
        }
    }

    func chooseRoot() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.message = "Choose the folder that contains one sub-folder per project"; p.prompt = "Choose"
        if p.runModal() == .OK, let u = p.url { config.root = u.path; config.save(); pushConfig(); pushSources() }
    }
    func setRoot(root: String, owners: String) {
        let r = (root as NSString).expandingTildeInPath
        config.root = r; config.owners = owners.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "," || $0 == "_" }
        config.save(); pushConfig(); pushSources()
    }
    func ghLogin() {
        let script = "tell application \"Terminal\"\nactivate\ndo script \"gh auth login\"\nend tell"
        var err: NSDictionary?; NSAppleScript(source: script)?.executeAndReturnError(&err)
    }
    func revealProject(folder: String) {
        guard !config.root.isEmpty, !folder.contains("/"), !folder.contains("..") else { return }
        let u = URL(fileURLWithPath: config.root).appendingPathComponent(folder)
        if FileManager.default.fileExists(atPath: u.path) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
    }

    func applyPendingReload() {
        guard reloadPending, !wizardOpen, !screenOpen else { return }
        reloadPending = false; webView?.reloadProjects()
    }

    // ---- scanning: runs the bundled Python scanner (read-only) into Application Support ---------------------------
    func scannerScript() -> URL? {
        let fm = FileManager.default
        var c: [URL] = []
        if let e = ProcessInfo.processInfo.environment["HB_SCANNER"] { c.append(URL(fileURLWithPath: e)) }
        if let r = Bundle.main.resourceURL { c.append(r.appendingPathComponent("scanner/scan_projects.py")) }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        c += [cwd.appendingPathComponent("../../tools/scan_projects.py"), cwd.appendingPathComponent("tools/scan_projects.py")]
        return c.map { $0.standardizedFileURL }.first { fm.fileExists(atPath: $0.path) }
    }
    func overridesJSON() -> String {
        let o = mapping.compactMapValues { m in (m.repo ?? "").isEmpty ? nil : ["repo": m.repo!] }
        return (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    /// `quiet` = background refresh at launch: the scene only reloads if the result differs.
    func rescan(quiet: Bool = false, reload: Bool = true) {
        // A rename or mapping change during a scan must not be lost: run once more when this one finishes.
        if scanning { rescanQueued = (quiet, reload); return }
        if quiet, config.root.isEmpty { return }
        guard !config.root.isEmpty, let script = scannerScript() else { let m = config.root.isEmpty ? "Choose a projects folder first." : "The scanner was not found inside the app."; scanError = m; pushConfig(scanError: m); return }
        scanning = true; scanError = nil; pushConfig()
        let overrides = overridesJSON(); lastOverrides = overrides
        try? overrides.write(to: AppPaths.overrides, atomically: true, encoding: .utf8)
        let root = config.root, owners = config.owners, out = AppPaths.projectsJSON, before = try? Data(contentsOf: out)
        let token = Keychain.secret("github"), names = FileManager.default.fileExists(atPath: AppPaths.names.path) ? AppPaths.names.path : nil
        let ghOK = ghAuthed || token != nil
        Task.detached { [weak self] in
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            var args = ["python3", "-B", "-I", script.path, "--root", root, "--out", out.path, "--owners", owners, "--overrides", AppPaths.overrides.path, "--display", AppPaths.display.path]
            if ghOK { args.append("--gh") }
            if let n = names { args += ["--names", n] }
            p.arguments = args
            var env = ProcessInfo.processInfo.environment; env["PYTHONDONTWRITEBYTECODE"] = "1"; env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
            if let t = token { env["GH_TOKEN"] = t }   // handed to the child process only, never logged
            p.environment = env; p.standardOutput = pipe; p.standardError = pipe
            var failure: String?
            do { try p.run(); _ = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); if p.terminationStatus != 0 { failure = "The scan failed (exit \(p.terminationStatus)). Check that python3 works and the folder is readable." } }
            catch { failure = "Could not start python3. Install the Xcode Command Line Tools (xcode-select --install)." }
            let after = try? Data(contentsOf: out), result = failure
            await MainActor.run {
                guard let self else { return }
                self.scanning = false
                if let q = self.rescanQueued { self.rescanQueued = nil; self.rescan(quiet: q.quiet, reload: q.reload); return } // this result is already stale
                if result == nil { self.config.scannedAt = Date(); self.config.save() }
                self.scanError = result; self.pushConfig(scanError: result); self.pushSources()
                if result == nil, after != before {
                    // Update the page's data in place so an open wizard or dashboard keeps its place; the scene reloads once nothing is on top of it.
                    if let raw = String(data: after ?? Data(), encoding: .utf8), raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") { self.send("hb.setProjects(\(raw))") }
                    if reload { self.reloadPending = true; self.applyPendingReload() }
                }
                _ = quiet
            }
        }
    }
}
