import Foundation
import HarborSync

/// Turns the phone's snapshot into the scan format the 3D scene reads (landscape/src/data.ts `Scanned`).
/// Fields the snapshot does not carry (repo, branch, folder) are left empty; the scene does not draw them.
enum SceneData {
    static func json(_ projects: [ProjectSnapshot]) -> String {
        let list: [[String: Any]] = projects.map { p in
            [
                "id": p.id, "name": p.name, "folder": p.id, "moved": false, "stage": p.stage, "kind": p.kind,
                "repo": NSNull(), "branch": NSNull(),
                "commits": p.commits30d, "commits30d": p.commits30d, "merged30d": p.merged30d,
                "sessions": p.sessions30d, "sessions30d": p.sessions30d,
                "claude": p.claudeQuestions, "tasks": p.tasks, "dirty": p.dirty, "unpushed": 0, "staleDays": p.staleDays,
                "last": p.last, "lastSession": p.now, "questions": [Any](), "conversations": [Any](),
                "prs": p.prs.map { $0 as Any } ?? NSNull(), "ci": p.ci,
                "weeklyCommits": p.weeklyCommits ?? Array(repeating: 0, count: 12), "weeklyConvos": p.weeklyConvos ?? Array(repeating: 0, count: 12),
                "hasRepo": p.hasRepo ?? true, "lastCommitTs": NSNull(), "lastSessionTs": NSNull(), "lastActivityTs": p.lastActivityAt.map { $0 as Any } ?? NSNull(),
            ]
        }
        guard let d = try? JSONSerialization.data(withJSONObject: list, options: [.sortedKeys]), var s = String(data: d, encoding: .utf8) else { return "[]" }
        s = s.replacingOccurrences(of: "</", with: "<\\/")   // never let a name close the script tag
        return s
    }
}
