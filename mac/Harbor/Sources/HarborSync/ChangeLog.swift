import Foundation

/// One entry in an app's change log. Agents write these as `worklog/<id>.json` under the agent folder; Harbor only reads them.
/// `type` and `version` are optional extras on top of the work-log schema, so older events (category only) still load.
public struct ChangeEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var when: String
    public var actor: String
    public var app: String
    public var type: String?
    public var category: String?
    public var version: String?
    public var status: String?
    public var event: String
    public var details: String?
    public var link: String?

    public init(id: String, when: String, actor: String, app: String, type: String? = nil, category: String? = nil, version: String? = nil,
                status: String? = nil, event: String, details: String? = nil, link: String? = nil) {
        self.id = id; self.when = when; self.actor = actor; self.app = app; self.type = type; self.category = category
        self.version = version; self.status = status; self.event = event; self.details = details; self.link = link
    }

    public var date: Date? { ChangeLog.parse(when) }
    /// The change type to show: the explicit `type`, else a best guess from the older `category`.
    public var kind: ChangeKind { ChangeKind.resolve(type: type, category: category) }
}

/// What kind of change an entry is. The raw value is what agents write in `type`.
public enum ChangeKind: String, CaseIterable, Sendable {
    case feature, fix, improvement, design, release, legal, website, docs, infra, marketing, decision, other

    public var title: String {
        switch self {
        case .feature: "Feature"; case .fix: "Fix"; case .improvement: "Improvement"; case .design: "UI / UX"; case .release: "Release"
        case .legal: "Legal"; case .website: "Website"; case .docs: "Docs"; case .infra: "Infrastructure"; case .marketing: "Marketing"
        case .decision: "Decision"; case .other: "Other"
        }
    }
    public var symbol: String {
        switch self {
        case .feature: "sparkles"; case .fix: "ant"; case .improvement: "arrow.up.right.circle"; case .design: "paintbrush"; case .release: "shippingbox"
        case .legal: "doc.text"; case .website: "globe"; case .docs: "book"; case .infra: "gearshape.2"; case .marketing: "megaphone"
        case .decision: "signpost.right"; case .other: "circle.dashed"
        }
    }
    public static func resolve(type: String?, category: String?) -> ChangeKind {
        if let t = type?.lowercased().trimmingCharacters(in: .whitespaces) {
            if let k = ChangeKind(rawValue: t) { return k }
            switch t { case "ui", "ux", "ui/ux", "ui-ux", "design": return .design; case "bug", "bugfix", "patch", "hotfix": return .fix
            case "new", "added", "add": return .feature; case "change", "changed", "refactor", "update", "perf": return .improvement
            default: break }
        }
        switch category?.lowercased() {
        case "release": return .release; case "design": return .design; case "docs": return .docs; case "marketing": return .marketing
        case "operations": return .infra; case "coding": return .improvement; default: return .other
        }
    }
}

public enum ChangeLog {
    public static let maxEventBytes = 64 * 1024
    public static let maxEvents = 2000

    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    /// Lowercase letters and digits only: "Sprout - Voice to Text" and "sprout" compare alike.
    public static func normalize(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") }.map(Character.init)) }

    /// Every name an agent might use for a project: the full name, the part before " - ", and the project id.
    public static func aliases(name: String, id: String) -> Set<String> {
        var out: Set<String> = [normalize(name), normalize(id)]
        for sep in [" - ", " – ", " — "] { if let r = name.range(of: sep) { out.insert(normalize(String(name[..<r.lowerBound]))) } }
        out.remove("")
        return out
    }

    /// Whether `label` (an event's `app`, or a docs folder name) refers to this project. "Studio" means cross-app work and never matches one app.
    public static func matches(_ label: String, name: String, id: String) -> Bool {
        let n = normalize(label)
        return !n.isEmpty && n != "studio" && aliases(name: name, id: id).contains(n)
    }

    /// All readable events in `<root>/worklog/`, newest first. Unreadable, oversized, non-regular or malformed files are skipped.
    public static func load(root: URL, fm: FileManager = .default) -> [ChangeEvent] {
        let dir = root.appendingPathComponent("worklog", isDirectory: true)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        var out: [ChangeEvent] = []
        for n in names where n.hasSuffix(".json") && !n.hasPrefix(".") {
            let u = dir.appendingPathComponent(n)
            guard let a = try? fm.attributesOfItem(atPath: u.path), a[.type] as? FileAttributeType == .typeRegular,
                  (a[.size] as? Int ?? 0) <= maxEventBytes, let d = try? Data(contentsOf: u),
                  let e = try? JSONDecoder().decode(ChangeEvent.self, from: d), !e.id.isEmpty, !e.event.isEmpty else { continue }
            out.append(e)
        }
        out.sort { ($0.date ?? .distantPast, $0.id) > ($1.date ?? .distantPast, $1.id) }
        return Array(out.prefix(maxEvents))
    }

    public static func events(for name: String, id: String, in all: [ChangeEvent]) -> [ChangeEvent] { all.filter { matches($0.app, name: name, id: id) } }
}

/// Per-app reference documents: `<root>/apps/<folder>/product.md` (the product doc) and `pitch.html` (the founder's pitch).
/// The folder name is whatever an agent calls the app; it is matched with the same aliases as events.
public enum AppDocs {
    public static let productFile = "product.md", pitchFile = "pitch.html", maxBytes = 4 * 1024 * 1024

    public static func folder(root: URL, name: String, id: String, fm: FileManager = .default) -> URL? {
        let apps = root.appendingPathComponent("apps", isDirectory: true)
        guard let names = try? fm.contentsOfDirectory(atPath: apps.path) else { return nil }
        for n in names.sorted() where !n.hasPrefix(".") && ChangeLog.matches(n, name: name, id: id) {
            let u = apps.appendingPathComponent(n, isDirectory: true)
            if (try? fm.attributesOfItem(atPath: u.path))?[.type] as? FileAttributeType == .typeDirectory { return u }
        }
        return nil
    }

    /// The file's URL if it exists as a regular, reasonably sized file inside the folder.
    public static func file(_ file: String, in folder: URL?, fm: FileManager = .default) -> URL? {
        guard let folder else { return nil }
        let u = folder.appendingPathComponent(file)
        guard let a = try? fm.attributesOfItem(atPath: u.path), a[.type] as? FileAttributeType == .typeRegular, (a[.size] as? Int ?? 0) <= maxBytes else { return nil }
        return u
    }
}

public extension ChangeLog {
    /// "Sprout - Voice to Text" -> "Sprout". Used for the docs folder name and in prompts.
    static func shortName(_ name: String) -> String {
        for sep in [" - ", " – ", " — "] { if let r = name.range(of: sep) { return String(name[..<r.lowerBound]) } }
        return name
    }
    /// Folder name agents use under `apps/`: lowercase, hyphenated short name.
    static func folderName(_ name: String) -> String {
        var out = "", dash = true
        for u in shortName(name).lowercased().unicodeScalars {
            if u.isASCII, (u >= "a" && u <= "z") || (u >= "0" && u <= "9") { out.unicodeScalars.append(u); dash = false } else if !dash { out += "-"; dash = true }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "app" : out
    }

    /// A fresh event id: actor, UTC time to the second, and a random suffix so two agents in the same second never collide.
    static func newID(actor: String, now: Date = Date()) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]
        let stamp = f.string(from: now).replacingOccurrences(of: ":", with: "-")
        let who = normalize(actor).isEmpty ? "agent" : normalize(actor)
        return "\(who)-\(stamp)-\(String(UUID().uuidString.prefix(4)).lowercased())"
    }

    /// Writes one event as `<root>/worklog/<id>.json`, atomically and without following links. Existing events are never replaced.
    static func write(_ e: ChangeEvent, root: URL, fm: FileManager = .default) throws {
        guard !e.id.isEmpty, e.id.count <= 128, e.id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }), !e.id.hasPrefix("."),
              !e.event.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try AgentExporter.ensureRealDir(root.appendingPathComponent("worklog", isDirectory: true), under: root, fm: fm)
        guard !fm.fileExists(atPath: root.appendingPathComponent("worklog/\(e.id).json").path) else { throw CocoaError(.fileWriteFileExists) }
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let data = try enc.encode(e)
        guard data.count <= maxEventBytes else { throw CocoaError(.fileWriteInvalidFileName) }
        try AgentExporter.secureWrite(data, root: root, rel: "worklog/\(e.id).json")
    }
}

/// Text the app hands to people and agents: the snippet for an app's CLAUDE.md and the prompts that build the two reference documents.
public enum ChangeLogText {
    public static func agentSnippet(app: String, root: String = "~/Harbor Agent") -> String {
        let folder = ChangeLog.folderName(app)
        return """
        ## Harbor: change log (required)

        This app is tracked in Harbor as "\(ChangeLog.shortName(app))". Its change log is the shared memory for every agent that works on it.

        **Before you start any task:** read the current state.
        - Latest changes: `tools/hblog list --app "\(ChangeLog.shortName(app))" --limit 25` (or read the newest files in `\(root)/worklog/`).
        - What the app is: `\(root)/apps/\(folder)/product.md`.

        **After every change that affects the app, log it** (code, bug fix, new feature, UI/UX, new version or release, legal text, website, docs, infrastructure, decisions):
        `tools/hblog log --app "\(ChangeLog.shortName(app))" --type feature|fix|improvement|design|release|legal|website|docs|infra|marketing|decision --event "One-line summary" --details "What changed and why" --version X.Y.Z --link <PR or commit>`

        Rules: one entry per meaningful change, written when it is done. Never edit or delete an old entry; log a new one that supersedes it. Never put secrets, tokens, customer data or personal file paths in an entry. If the change makes `product.md` wrong, update `product.md` too and log a `docs` entry.
        """
    }

    public static func productPrompt(app: String, root: String = "~/Harbor Agent") -> String {
        let folder = ChangeLog.folderName(app)
        return """
        Write the product document for "\(ChangeLog.shortName(app))" and save it to `\(root)/apps/\(folder)/product.md` (Markdown; create the folder if needed).

        Read the app's code, README, docs, App Store or website copy and any existing notes first. Only state what you can verify; write "Not found in repo" instead of guessing prices, dates, metrics or release status.

        Use exactly these sections:
        1. **At a glance**: one-paragraph summary, platforms, current version, stage, links (repo, site, store).
        2. **What it is and why it exists**: the problem, who has it, why existing tools fall short.
        3. **Target customer**: primary and secondary users, jobs to be done, who it is NOT for.
        4. **Features**: a table of feature, what it does, status (shipped / in progress / planned).
        5. **How it works**: the user flow end to end, then the architecture in plain language.
        6. **Tech stack and build**: languages, frameworks, services, how to build, test and release.
        7. **Business model**: pricing, trials, distribution, licensing. Mark unknowns.
        8. **Data, privacy and legal**: what data is collected or stored, permissions, policies, compliance notes.
        9. **Status and roadmap**: what is done, what is next, known limitations and risks.
        10. **FAQ**: ten questions a new teammate would ask.

        When done, log it: `tools/hblog log --app "\(ChangeLog.shortName(app))" --type docs --event "Wrote product document"`.
        """
    }

    public static func pitchPrompt(app: String, root: String = "~/Harbor Agent") -> String {
        let folder = ChangeLog.folderName(app)
        return """
        Write the founder's pitch for "\(ChangeLog.shortName(app))" and save it as ONE self-contained HTML file at `\(root)/apps/\(folder)/pitch.html` (inline CSS and JS, no network requests, works in light and dark mode).

        Use the Sprout Founder Briefing as the structural and visual template: `\(root)/apps/sprout/pitch.html` (or the original in the Sprout project folder, "Founder Briefing"). Keep its navigation, cheat sheet, Q&A search and print styles.

        Purpose: everything the founder must know to explain every feature of the app, how it works, which pain point it solves, and why it should exist instead of the alternatives. Cover: 60-second cheat sheet; say this / never say this; founder story (mark gaps instead of inventing); pitches at several lengths; plain-English explainer; how it works; technical deep dive; the numbers; pricing and guarantees; traction (honest); competition and market; audience and go-to-market; brand and voice; a long interview Q&A; risks and unverified items; glossary; sources.

        Rules: verify every claim against the code, docs or live product. Mark anything unverified as "Unverified" in plain sight. Never invent customers, metrics, prices or quotes.

        When done, log it: `tools/hblog log --app "\(ChangeLog.shortName(app))" --type docs --event "Wrote founder's pitch"`.
        """
    }
}
