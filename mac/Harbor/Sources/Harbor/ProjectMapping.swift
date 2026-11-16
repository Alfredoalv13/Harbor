import Foundation
import HarborDesign

extension Project {
    /// Feeds the shared card logic. Question text is cleaned of markup and trimmed so a card never shows raw HTML.
    var boxInput: HarborProjectInput {
        HarborProjectInput(id: id, name: name, kind: kind, stage: stage, claude: claude, tasks: tasks, prs: prs, ci: ci, dirty: dirty, hasRepo: hasRepo ?? true,
                        staleDays: staleDays, commits30d: commits30d, sessions30d: sessions30d, merged30d: merged30d,
                        weeklyCommits: weeklyCommits ?? [], weeklyConvos: weeklyConvos ?? [], last: Self.clean(last),
                        activeHoursAgo: Self.hoursAgo(lastActivityTs), mrr: mrr.map(Double.init), visitorsPerDay: visitors.map(Double.init),
                        questionPreview: questions.first.map { Self.clean($0.text, limit: 140) })
    }
    var card: HarborCardModel { HarborCard.make(boxInput) }

    static func clean(_ s: String, limit: Int = 200) -> String {
        var t = s.replacingOccurrences(of: #"<[^>]*>?"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > limit ? String(t.prefix(limit - 1)) + "…" : t
    }
    static func hoursAgo(_ ts: String?) -> Double? {
        guard let ts else { return nil }
        let f = ISO8601DateFormatter()
        let d = f.date(from: ts) ?? { f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.date(from: ts) }()
        return d.map { max(0, Date().timeIntervalSince($0) / 3600) }
    }
}
