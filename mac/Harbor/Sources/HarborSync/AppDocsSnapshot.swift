import Foundation

/// One app's change log, product doc and founder's pitch as the companion sees them. Foundation only, like the rest of the snapshot contract.
/// Stored as a `Portfolio`-type record named `docs.<projectId>` (no new CloudKit schema), payload encrypted like every other record.
public struct AppDocsSnapshot: Codable, Equatable, Sendable {
    public var projectId: String
    public var changes: [ChangeEvent]      // newest first, at most `AppDocsBuilder.maxChanges`
    public var changeTotal: Int?           // how many entries the Mac has, when more than `changes`
    public var product: String?            // Markdown
    public var productAt: String?          // ISO 8601, file modification time
    public var pitch: String?              // one self-contained HTML file
    public var pitchAt: String?
    public var pitchTooLarge: Bool?        // the pitch exists on the Mac but is too big to sync
    public init(projectId: String, changes: [ChangeEvent] = [], changeTotal: Int? = nil, product: String? = nil, productAt: String? = nil,
                pitch: String? = nil, pitchAt: String? = nil, pitchTooLarge: Bool? = nil) {
        self.projectId = projectId; self.changes = changes; self.changeTotal = changeTotal; self.product = product; self.productAt = productAt
        self.pitch = pitch; self.pitchAt = pitchAt; self.pitchTooLarge = pitchTooLarge }
    public var isEmpty: Bool { changes.isEmpty && product == nil && pitch == nil && pitchTooLarge != true }
}

public extension SnapshotRecord {
    static let marketingName = "marketing"
    static let docsPrefix = "docs."
    static func docsName(_ projectId: String) -> String { docsPrefix + projectId }
}

/// Reads `<root>/worklog` and `<root>/apps/<app>/` and builds one `AppDocsSnapshot` per project that has anything.
public enum AppDocsBuilder {
    public static let maxChanges = 200
    /// CloudKit allows 1 MB per record; leave room for the change log and JSON escaping.
    public static let maxPitchBytes = 600 * 1024
    public static let maxProductBytes = 200 * 1024

    public static func build(projects: [(id: String, name: String)], root: URL, fm: FileManager = .default) -> [AppDocsSnapshot] {
        let all = ChangeLog.load(root: root, fm: fm)
        let iso = ISO8601DateFormatter()
        func read(_ file: String, _ folder: URL?, limit: Int) -> (text: String?, at: String?, tooLarge: Bool) {
            guard let u = AppDocs.file(file, in: folder, fm: fm) else { return (nil, nil, false) }
            let at = ((try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date).map(iso.string)
            guard ((try? fm.attributesOfItem(atPath: u.path))?[.size] as? Int ?? 0) <= limit, let t = try? String(contentsOf: u, encoding: .utf8) else { return (nil, at, true) }
            return (t, at, false)
        }
        return projects.compactMap { p in
            let mine = ChangeLog.events(for: p.name, id: p.id, in: all)
            let folder = AppDocs.folder(root: root, name: p.name, id: p.id, fm: fm)
            let prod = read(AppDocs.productFile, folder, limit: maxProductBytes), pitch = read(AppDocs.pitchFile, folder, limit: maxPitchBytes)
            let s = AppDocsSnapshot(projectId: p.id, changes: Array(mine.prefix(maxChanges)), changeTotal: mine.count > maxChanges ? mine.count : nil,
                                    product: prod.text, productAt: prod.at, pitch: pitch.text, pitchAt: pitch.at, pitchTooLarge: pitch.tooLarge ? true : nil)
            return s.isEmpty ? nil : s
        }
    }
}
